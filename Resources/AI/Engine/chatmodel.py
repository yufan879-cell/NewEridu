"""Stateful text-only CPU decoder for the Qwen3.5-4B GGUF in this experiment."""
import math
import torch
import torch.nn.functional as F


def _delta_steps(q, k, v, beta, decay, state):
    """Single-token delta rule, with state indexed by head, key, value."""
    outputs = []
    for i in range(len(q)):
        state.mul_(decay[i].exp()[:, None, None])
        pred = torch.bmm(k[i, :, None], state).squeeze(1)
        correction = (v[i] - pred) * beta[i, :, None]
        state.addcmul_(k[i, :, :, None], correction[:, None])
        outputs.append(torch.bmm(q[i, :, None], state).squeeze(1))
    return torch.stack(outputs), state


def _delta_chunks(q, k, v, beta, decay, state):
    """Parallel prefill using a unit lower-triangular solve per head."""
    outputs = []
    for i in range(0, len(q), 64):
        qi, ki, vi, bi, gi = [t[i:i+64].transpose(0, 1).contiguous()
                              for t in (q, k, v, beta, decay)]
        kt = ki.transpose(1, 2)
        bi = bi.unsqueeze(-1)
        prefix = gi.cumsum(1)
        factors = prefix.exp().unsqueeze(-1)
        # Causal pairwise decay exp(g[j+1] + ... + g[i]).
        pair = (prefix[:, :, None] - prefix[:, None, :]).tril_().exp_().tril_()
        a = torch.bmm(ki, kt) * pair * bi
        rhs = bi * (vi - torch.bmm(ki * factors, state))
        d = torch.linalg.solve_triangular(a, rhs, upper=False, unitriangular=True)
        out = torch.baddbmm(torch.bmm(qi * factors, state), torch.bmm(qi, kt) * pair, d)
        outputs.append(out.transpose(0, 1))
        remaining = (prefix[:, -1:] - prefix).exp().unsqueeze(-1)
        state = torch.baddbmm(state * factors[:, -1:], kt, d * remaining)
    return torch.cat(outputs), state


class ChatModel:
    def __init__(self, reader):
        self.reader = reader
        meta = reader.meta
        if (meta['general.architecture'] != 'qwen35'
                or meta['qwen35.embedding_length'] != 2560
                or meta['qwen35.block_count'] != 32):
            raise ValueError("Expected Qwen3.5-4B GGUF")
        self.recurrent = meta['qwen35.attention.recurrent_layers']
        self.eps = meta['qwen35.attention.layer_norm_rms_epsilon']
        half = meta['qwen35.rope.dimension_count'] // 2
        self.inv_freq = meta['qwen35.rope.freq_base'] ** (-torch.arange(half) / half)
        self.weights = {name: reader.get(name) for name, (_, kind, _) in reader.tensors.items()
                        if kind == 0}
        self.reset()

    def reset(self):
        self.position = 0
        self.cache = {}

    def snapshot(self):
        """Copy the context so a shared prefix can be reused after reset."""
        return self.position, {i: tuple(t.clone() for t in pair) for i, pair in self.cache.items()}

    def restore(self, snapshot):
        self.position, cache = snapshot
        self.cache = {i: tuple(t.clone() for t in pair) for i, pair in cache.items()}

    def _norm(self, x, name):
        return x * torch.rsqrt(x.square().mean(-1, keepdim=True) + self.eps) * self.weights[name]

    def _full(self, i, p, x, cos, sin, mask):
        def rope(x):
            # For text the three mRoPE axes all share the same position.
            n = cos.shape[-1]
            a, b = x[..., :n], x[..., n:2*n]
            return torch.cat((a*cos - b*sin, b*cos + a*sin, x[..., 2*n:]), -1)

        linear = self.reader.linear
        n = len(x)
        q, gate = linear(p+'attn_q.weight', x).reshape(n, 16, 512).chunk(2, -1)
        k = linear(p+'attn_k.weight', x).reshape(n, 4, 256)
        v = linear(p+'attn_v.weight', x).reshape(n, 4, 256)
        q = rope(self._norm(q, p+'attn_q_norm.weight'))
        k = rope(self._norm(k, p+'attn_k_norm.weight'))
        if i in self.cache:
            old_k, old_v = self.cache[i]
            k, v = torch.cat((old_k, k)), torch.cat((old_v, v))
        self.cache[i] = k, v
        # Group the queries sharing each KV head. Avoid repeating long KV caches.
        q = q.transpose(0, 1).reshape(4, 4, n, 256)
        k, v = k.transpose(0, 1)[:, None], v.transpose(0, 1)[:, None]
        out = F.scaled_dot_product_attention(q, k, v, attn_mask=mask,
                                              is_causal=(n > 1 and self.position == 0))
        out = out.reshape(16, n, 256).transpose(0, 1) * torch.sigmoid(gate)
        return linear(p+'attn_output.weight', out.reshape(n, -1).contiguous())

    def _linear(self, i, p, x):
        linear = self.reader.linear
        n = len(x)
        if i in self.cache:
            prev, state = self.cache[i]
        else:
            prev = x.new_zeros(3, 8192)
            state = x.new_zeros(32, 128, 128)
        raw = torch.cat((prev, linear(p+'attn_qkv.weight', x)))
        kernel = self.weights[p+'ssm_conv1d.weight']
        z = F.silu((raw.unfold(0, 4, 1) * kernel).sum(-1))
        qk = z[:, :4096].reshape(n, 32, 128)
        qk = qk * torch.rsqrt(qk.square().sum(-1, keepdim=True) + self.eps)
        # GGUF reorders V heads into two consecutive groups of 16.
        q, k = qk.chunk(2, dim=1)
        q = q.repeat(1, 2, 1) * (1 / math.sqrt(128))
        k = k.repeat(1, 2, 1)
        v = z[:, 4096:].reshape(n, 32, 128)
        beta = torch.sigmoid(linear(p+'ssm_beta.weight', x))
        alpha = linear(p+'ssm_alpha.weight', x) + self.weights[p+'ssm_dt.bias']
        decay = F.softplus(alpha) * self.weights[p+'ssm_a']
        rule = _delta_chunks if n >= 8 else _delta_steps
        out, state = rule(q, k, v, beta, decay, state)
        self.cache[i] = raw[-3:].clone(), state
        gate = F.silu(linear(p+'attn_gate.weight', x)).reshape(n, 32, 128)
        out = self._norm(out, p+'ssm_norm.weight') * gate
        return linear(p+'ssm_out.weight', out.reshape(n, -1).contiguous())

    def _block(self, ids, cancel=None, outputs=1):
        linear = self.reader.linear
        y = self.reader.embed('token_embd.weight', ids)
        end = self.position + len(ids)
        pos = torch.arange(self.position, end)
        angles = pos[:, None, None] * self.inv_freq
        cos, sin = angles.cos(), angles.sin()
        mask = None
        if self.position and len(ids) > 1:
            mask = (pos[:, None] >= torch.arange(end)[None, :])
        for i, recurrent in enumerate(self.recurrent):
            if cancel and cancel():
                # The caller restores a complete prefix before the next job.
                raise InterruptedError()
            p = f'blk.{i}.'
            x = self._norm(y, p+'attn_norm.weight')
            if recurrent:
                y = y + self._linear(i, p, x)
            else:
                y = y + self._full(i, p, x, cos, sin, mask)
            x = self._norm(y, p+'post_attention_norm.weight')
            gate = F.silu(linear(p+'ffn_gate.weight', x))
            y = y + linear(p+'ffn_down.weight', gate * linear(p+'ffn_up.weight', x))
        self.position = end
        return y[-outputs:]

    def project(self, last):
        """Return the next-token scores under the same output quantizer."""
        x = self._norm(last, 'output_norm.weight')
        name = 'token_embd.weight'
        if len(x) > 1 and self.reader.tensors[name][1] in (8, 12):
            # ggops.cpp's single-row dot product quantizes each group of
            # 32 activations using this scale and nearest-even rounding.
            # The multi-row BLAS route accepts floats. Match the one-row
            # inputs before GEMM so candidate verification does not skip
            # that quantizer. Do not change normal prompt prefill.
            groups = x.reshape(-1, 32)
            scale = (groups.abs().amax(1, keepdim=True) * (1.0/127)).clamp_min_(1e-20)
            x = ((groups * scale.reciprocal()).round_() * scale).reshape_as(x)
        return self.reader.linear(name, x)

    @torch.no_grad()
    def forward(self, ids):
        """Append a nonempty list of token IDs, returning one vector of logits."""
        if not ids:
            raise ValueError('Expected at least one token')
        for start in range(0, len(ids), 256):
            last = self._block(ids[start:start+256])
        return self.project(last)[0]
