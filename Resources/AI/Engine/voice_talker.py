"""Small CPU-only inference backend for the Qwen3 TTS 0.6B Base talker.
No runtime package imports outside PyTorch. Tensors on the CPU.
"""
import torch
import torch.nn.functional as F
import ctypes as C
import os
from pathlib import Path


def _native():
    if os.environ.get("ERIDU_TTS_TORCH"):
        return None
    try:
        p, i = C.c_void_p, C.c_int
        lib = C.CDLL(str(Path(__file__).with_name("voiceops.dylib").resolve()))
        lib.voice_step.argtypes = [p, i, p, p, p, i, i, i, p, p, p]
        lib.voice_step.restype = i
        return lib
    except (OSError, AttributeError):
        return None


_cpu = _native()
_prefill = getattr(_cpu,'voice_prefill',None)
if os.getenv('ERIDU_ECO') or os.getenv('ERIDU_TTS_PREFILL','1')=='0':
    _prefill = None
if _prefill is not None:
    _prefill.argtypes = [C.c_void_p]*3 + [C.c_int]*4
    _prefill.restype = C.c_int


def _ok(x, shape, dtype=torch.float32):
    return (x.dtype == dtype and x.device.type == "cpu" and x.shape == shape
            and x.is_contiguous() and not x.is_conj() and not x.is_neg())


_packed_audio = (_cpu is not None and not os.getenv('ERIDU_ECO')
                 and os.getenv('ERIDU_TTS_COMPACT', '1') != '0'
                 and os.getenv('ERIDU_TTS_MAIN_Q8', '1') != '0'
                 and all(hasattr(_cpu, op) for op in ('voice_pack','voice_sub','voice_main_q8','voice_prompt_q8')))
if _packed_audio:
    _cpu.voice_pack.argtypes = [C.c_void_p,C.c_void_p,C.c_int]
    _cpu.voice_pack.restype = C.c_int
    _cpu.voice_prompt_q8.argtypes = [C.c_void_p]*3 + [C.c_int]*3
    _cpu.voice_prompt_q8.restype = C.c_int
    for op in (_cpu.voice_main_q8, _cpu.voice_sub):
        op.argtypes = _cpu.voice_step.argtypes
        op.restype = C.c_int


class _Packed:
    """One resident group-scaled matrix. No persistent half-precision twin."""
    def __init__(self, x):
        self.shape = x.shape
        rows, n = self.shape
        if (not _ok(x,self.shape,torch.float16) or n not in (1024,2048,3072)
                or not 0 < rows <= 6144 or rows%64):
            raise ValueError('Unsupported acoustic projection shape')
        self.values = torch.empty((x.numel()//128,132),dtype=torch.uint8)
        if _cpu.voice_pack(x.data_ptr(), self.values.data_ptr(), x.numel()):
            raise ValueError('Invalid projection layout')

    def linear(self, x):
        rows, n = self.shape
        batch = x.numel()//n
        if x.size(-1)==n and 0 < batch <= 512 and _ok(x,x.shape) and _prefill is not None:
            y = x.new_empty((*x.shape[:-1], rows))
            if not _cpu.voice_prompt_q8(self.values.data_ptr(), x.data_ptr(), y.data_ptr(), n, rows, batch):
                return y
        # Unusual batch geometry. Materialize just the current projection.
        q = self.values[:,:128].view(torch.int8)
        scales = self.values[:,128:].view(torch.float32)
        return F.linear(x, (q*scales).view(self.shape))


class _Decode:
    """Holds references for the entire lifetime of the immutable weight pointers."""
    spec = (
        ('inp',(1024,)), ('post',(1024,)), ('q_norm',(128,)), ('k_norm',(128,)),
        ('qkv',(4096,1024)), ('out',(1024,2048)), ('gate_up',(6144,1024)), ('down',(1024,3072)))

    def __init__(self, stack):
        self.count = len(stack.layers)
        refs = []
        resident = isinstance(stack.layers[0].qkv,_Packed)
        for layer in stack.layers:
            for k,(name,shape) in enumerate(self.spec):
                x = getattr(layer,name)
                if resident and k>=4:
                    if not isinstance(x,_Packed) or x.shape != shape:
                        raise ValueError("Inconsistent packed layout")
                    refs.append(x.values)
                    continue
                if not _ok(x,shape,torch.float32 if k<4 else torch.float16):
                    raise ValueError("Unsupported decoder layout")
                refs.append(x)
        self.impl = _cpu.voice_step
        self.compact = False
        if resident:
            self.compact = True
            self.impl = _cpu.voice_main_q8 if self.count == 28 else _cpu.voice_sub
        elif (self.count==5 and os.environ.get('ERIDU_TTS_COMPACT','1')!='0' and
                not os.environ.get('ERIDU_ECO') and hasattr(_cpu,'voice_sub') and hasattr(_cpu,'voice_pack')):
            _cpu.voice_pack.argtypes = [C.c_void_p,C.c_void_p,C.c_int]
            _cpu.voice_pack.restype = C.c_int
            _cpu.voice_sub.argtypes = _cpu.voice_step.argtypes
            _cpu.voice_sub.restype = C.c_int
            candidate = list(refs)
            for j,arr in enumerate(refs):
                if j%8<4:continue
                buf=torch.empty((arr.numel()//128,132),dtype=torch.uint8)
                if _cpu.voice_pack(arr.data_ptr(),buf.data_ptr(),arr.numel())!=0:
                    raise ValueError("Unsupported residual predictor layout")
                candidate[j]=buf
            refs=candidate
            self.compact=True
            self.impl=_cpu.voice_sub
        self.refs = tuple(refs)
        self.layers = (C.c_void_p*len(refs))(*(x.data_ptr() for x in refs))
        self.norm = stack.norm
        if not _ok(self.norm,(1024,)):
            raise ValueError("Unsupported decoder normalization")

    def step(self, x, start, cache, angles):
        t, width = x.size(1), cache.size(-2)
        if not (t in (1,2) and 0 <= start <= width-t and width <= 1024
                and _ok(x,(1,t,1024)) and _ok(cache,(self.count,2,1,8,width,128))):
            return None
        c,s = angles
        if not all(_ok(a,(a.size(0),1,64)) and a.size(0)>=start+t for a in (c,s)):
            return None
        y = x.new_empty((1,1024))
        rc = self.impl(self.layers,self.count,self.norm.data_ptr(),x.data_ptr(),
                 cache.data_ptr(),width,start,t,c.data_ptr()+start*256,s.data_ptr()+start*256,y.data_ptr())
        return y if rc == 0 else None


def _rms(x, gain):
    return (x * torch.rsqrt(x.square().mean(-1, keepdim=True) + 1e-6)) * gain


def _linear(x, w):
    if isinstance(w,_Packed):
        return w.linear(x)
    # Vector products are fast in fp16 on M4, long prefill is faster in fp32.
    if x.numel() > 12*x.size(-1):
        # Convert small, disjoint row tiles as each matmul consumes them.
        # Never materialize a second 32-bit copy of the full weight here.
        if _prefill is not None and w.ndim==2 and w.shape[1]==x.size(-1):
            rows,n=w.shape
            batch=x.numel()//n
            if (batch<=512 and n in (1024,2048,3072) and 0<rows<=6144
                    and _ok(w,(rows,n),torch.float16) and _ok(x,x.shape)):
                y=x.new_empty((*x.shape[:-1],rows))
                if _prefill(w.data_ptr(),x.data_ptr(),y.data_ptr(),n,rows,batch,64)==0:
                    return y
        return F.linear(x, w.float())
    # Keep residual predictions in the fp16 finite range.
    return F.linear((x/128.).to(w.dtype), w).float()*128.


def _rope(x, cos, sin):
    left, right = x.chunk(2, -1)
    return torch.cat((left*cos-right*sin, right*cos+left*sin), -1)


class _Block:
    def __init__(self, state, prefix, dtype):
        def get(key):
            return state[prefix+key+'.weight']
        self.inp = get('input_layernorm').float()
        self.post = get('post_attention_layernorm').float()
        self.q_norm = get('self_attn.q_norm').float()
        self.k_norm = get('self_attn.k_norm').float()
        self.qkv = torch.cat([get('self_attn.'+k+'_proj').to(dtype) for k in 'qkv'])
        self.out = get('self_attn.o_proj').to(dtype)
        self.gate_up = torch.cat([get('mlp.'+k+'_proj').to(dtype) for k in ('gate', 'up')])
        self.down = get('mlp.down_proj').to(dtype)

    def run(self, x, cache, start, stop, cos, sin, attention_mask, causal):
        b, t, _ = x.shape
        q, k, v = _linear(_rms(x, self.inp), self.qkv).view(b, t, 32, 128).split((16, 8, 8), 2)
        q = _rope(_rms(q, self.q_norm), cos, sin).transpose(1,2)
        k = _rope(_rms(k, self.k_norm), cos, sin)
        cache[0, :, :, start:stop].copy_(k.transpose(1,2))
        cache[1, :, :, start:stop].copy_(v.transpose(1,2))
        keys, vals = cache[:, :, :, :stop].repeat_interleave(2, dim=2).unbind(0)
        attn = F.scaled_dot_product_attention(q, keys, vals, attn_mask=attention_mask, is_causal=causal)
        x = x + _linear(attn.transpose(1,2).reshape(b,t,2048), self.out)
        gate, up = _linear(_rms(x, self.post), self.gate_up).chunk(2, -1)
        return x + _linear(F.silu(gate) * up, self.down)


class _Stack:
    def __init__(self, state, prefix, count, dtype):
        self.layers = []
        for i in range(count):
            layer = _Block(state, prefix + 'layers.%d.' % i, dtype)
            if _packed_audio and dtype == torch.float16:
                for attr in ('qkv','out','gate_up','down'):
                    setattr(layer, attr, _Packed(getattr(layer,attr)))
            self.layers.append(layer)
        self.norm = state[prefix+'norm.weight'].float()
        try:
            self.native = _Decode(self) if _cpu is not None and dtype == torch.float16 else None
        except (ValueError, RuntimeError, MemoryError):
            self.native = None

    def cache(self, batch, maxlen):
        return torch.empty(len(self.layers),2,batch,8,maxlen,128,dtype=torch.float32)

    def run(self, x, start, cache, angles, mask=None):
        if self.native is not None and mask is None and x.size(1) <= 2 and x.size(0)==1 and (start==0 or x.size(1)==1):
            result = self.native.step(x,start,cache,angles)
            if result is not None:
                return result
        stop = start + x.size(1)
        cos, sin = (f[start:stop] for f in angles)
        causal = mask is None and x.size(1)>1
        for block, buf in zip(self.layers, cache.unbind(0)):
            x = block.run(x, buf, start, stop, cos, sin, mask, causal)
        return _rms(x[:, -1], self.norm)


def _draw(logits, temp, top_k):
    if temp <= 0 or top_k == 1:
        return logits.argmax(-1)
    values, ids = logits.topk(top_k, dim=-1, sorted=False)
    # Gumbel-max sampling, independent across both items and candidate tokens.
    idx = (values / temp - torch.empty_like(values).exponential_().log_()).argmax(-1, keepdim=True)
    return ids.gather(1, idx).squeeze(1)


class Talker:
    def __init__(self, w, dtype=torch.float16):
        root = next(k[:-len('model.text_embedding.weight')] for k in w if k.endswith('model.text_embedding.weight'))
        small = root + 'code_predictor.'
        self.emb = w[root+'model.text_embedding.weight']
        self.embs = [w[root+'model.codec_embedding.weight']] + [
            w[small+'model.codec_embedding.%d.weight'%i] for i in range(15)]
        self.txt_fc = [(w[root+'text_projection.linear_fc%d.weight'%i].float(),
                        w[root+'text_projection.linear_fc%d.bias'%i].float()) for i in (1,2)]
        self.main = _Stack(w, root+'model.', 28, dtype)
        self.sub = _Stack(w, small+'model.', 5, dtype)
        self.head = w[root+'codec_head.weight'][:2151].to(dtype)
        self.res_heads = [w[small+'lm_head.%d.weight'%i].to(dtype) for i in range(15)]

    def text(self, ids):
        x = self.emb[torch.as_tensor(ids,dtype=torch.long)].float()
        return F.linear(F.silu(F.linear(x,*self.txt_fc[0])), *self.txt_fc[1])

    def codec(self, ids):
        return self.embs[0][torch.as_tensor(ids,dtype=torch.long)].float()

    def audio(self, codes):
        codes = torch.as_tensor(codes,dtype=torch.long)
        return torch.stack([emb[codes[...,i]].float() for i,emb in enumerate(self.embs)]).sum(0)

    def generate(self, prompt, trailing, pad, max_steps=150, temperature=.85, **kwargs):
        return self.generate_batch([prompt], [trailing], pad, max_steps, temperature, **kwargs)[0]

    @torch.inference_mode()
    def generate_batch(self, prompts, trailings, pad, max_steps=150, temperature=.85,
                       sub_temperature=.9, top_k=50, repetition_penalty=1.05,
                       min_steps=2, progress=None):
        """Lists of [time,1024] tensors, arbitrary unequal lengths. Returns list of codes."""
        b = len(prompts)
        assert b == len(trailings)
        pre = max(len(p) for p in prompts)
        width = pre + max_steps
        buf = self.main.cache(b, width)
        subbuf = self.sub.cache(b, 16)
        invfreq = 1. / (1e6 ** (torch.arange(64).float()/64))
        freq = torch.outer(torch.arange(max(width,16)).float(), invfreq).view(-1,1,64)
        angles = freq.cos(), freq.sin()
        prefix = torch.zeros(b,pre,1024)
        tail = pad.float().reshape(1,1,-1).expand(b,max_steps,-1).clone()
        offsets = torch.tensor([pre-len(p) for p in prompts])
        for row,(p,trail) in enumerate(zip(prompts,trailings)):
            prefix[row,-len(p):] = p
            if len(trail):
                tail[row,:len(trail)] = trail[:max_steps]
        # All three RoPE coordinates coincide for speech. Relative distances
        # are invariant to each row's left shift, so only keys need masking.
        valid = firstmask = None
        if offsets.max().item():
            valid = (torch.arange(width)[None,:] >= offsets[:,None])[:,None,None,:]
            firstmask = valid[:,:,:,:pre] & torch.ones(pre,pre,dtype=torch.bool).tril()
        h = self.main.run(prefix,0,buf,angles,firstmask)
        result = torch.empty(b,max_steps,16,dtype=torch.long)
        lengths = torch.full((b,), max_steps, dtype=torch.long)
        done = torch.zeros(b,dtype=torch.bool)
        for t in range(max_steps):
            logits = _linear(h,self.head)
            logits[:,2048:2150] = -torch.inf
            if t < min_steps:
                logits[:,2150] = -torch.inf
            if t and repetition_penalty != 1:
                used = result[:,:t,0]
                val = logits.gather(1, used)
                logits.scatter_(1, used, torch.where(val<0,val*repetition_penalty,val/repetition_penalty))
            ids = _draw(logits,temperature,top_k)
            eos = ids==2150
            lengths[eos & ~done] = t
            done |= eos
            if done.all().item():
                break
            ids[done] = 0
            result[:,t,0] = ids
            parts = [self.codec(ids)]
            z = torch.stack((h, parts[0]),dim=1)
            for j,head in enumerate(self.res_heads):
                last = self.sub.run(z,0 if j==0 else j+1,subbuf,angles)
                ids = _draw(_linear(last,head),sub_temperature,top_k)
                result[:,t,j+1] = ids
                embed = self.embs[j+1][ids].float()
                parts.append(embed)
                z = embed.unsqueeze(1)
            x = torch.stack(parts).sum(0) + tail[:,t]
            if progress is not None:
                progress(t+1, result[0,:t+1])
            m = valid[:,:,:,:pre+t+1] if valid is not None else None
            h = self.main.run(x.unsqueeze(1),pre+t,buf,angles,m)
        return [r[:int(n)].clone() for r,n in zip(result,lengths)]
