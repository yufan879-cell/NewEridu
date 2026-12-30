"""Local Qwen3 12 Hz audio codec inference for single utterances, PyTorch only.
Architecture references: QwenLM/Qwen3-TTS (tokenizer_12hz) and
huggingface/transformers (Mimi, v4.57.3), both Apache-2.0.
Input and output samples are mono float tensors at 24 kHz.
"""
import torch
import torch.nn.functional as F

class StreamState:
    """One causal decoder history. No weights, user text or full audio stored.

    Each cache entry is replaced, never modified in-place. A shallow fork
    can therefore start another line from the same immutable reference.
    """
    def __init__(self):
        self.conv={}
        self.up={}
        self.kv={}
        self.position=0

    def fork(self):
        result=StreamState()
        result.conv=self.conv.copy()
        result.up=self.up.copy()
        result.kv=self.kv.copy()
        result.position=self.position
        return result

def _lin(w, name, x):
    return F.linear(x, w[name+'.weight'], w.get(name+'.bias'))

def _conv(w, name, x, stride=1, dilation=1, mode='constant', state=None):
    p = name + '.conv.'
    k = w[p+'weight']
    pads = (dilation*(k.shape[2]-1) + 1 - stride, -x.shape[-1] % stride)
    if state is not None and pads[0]:
        if stride!=1 or mode!='constant':raise ValueError("Non-causal codec convolution")
        prev=state.conv.get(p)
        x=F.pad(x,pads) if prev is None else torch.cat((prev,x),-1)
        state.conv[p]=x[..., -pads[0]:].clone()
    elif pads != (0, 0):
        x = F.pad(x, pads, mode=mode)
    return F.conv1d(x, k, w.get(p+'bias'), stride, dilation=dilation, groups=x.shape[1]//k.shape[1])

def _up(w, name, x, stride, state=None):
    p = name + '.conv.'
    k,bias=w[p+'weight'],w.get(p+'bias')
    end=x.shape[-1]*stride
    if state is None or k.size(-1)==stride:
        return F.conv_transpose1d(x,k,bias,stride=stride)[...,:end].contiguous()
    # Carry the not-yet-final overlap into the next block. Bias is added
    # once per output sample, never included in the pending tail.
    y=F.conv_transpose1d(x,k,None,stride=stride)
    tail=state.up.get(p)
    if tail is not None:y[...,:tail.size(-1)]+=tail
    state.up[p]=y[...,end:].clone()
    y=y[...,:end].contiguous()
    if bias is not None:y+=bias.view(1,-1,1)
    return y

def _norm(w, name, x, rms=False, eps=1e-5):
    weight = w[name+'.weight']
    if rms:
        return weight * x * torch.rsqrt(x.square().mean(-1, keepdim=True) + eps)
    return F.layer_norm(x, (x.shape[-1],), weight, w.get(name+'.bias'), eps)

def _transformer(w, name, x, enc=False, state=None):
    # Channels first outside the transformer, time first inside.
    x = x.transpose(1, 2)
    if not enc:
        x = _lin(w, name+'.input_proj', x)
    n = x.shape[1]
    start = state.position if state is not None else 0
    positions = torch.arange(start,start+n)
    arg = torch.outer(positions.float(), 10000.0**(-torch.arange(32)/32)).repeat(1,2)
    cos, sin = arg.cos(), arg.sin()
    window=250 if enc else 72
    times=torch.arange(max(0,start-window+1),start+n) if start else positions
    dist = positions[:,None] - times[None,:]
    attn_mask = (dist >= 0) & (dist < window)
    def rotary(t):
        left, right = t.chunk(2, dim=-1)
        return t * cos + torch.cat((-right,left),-1) * sin

    for i in range(8):
        p = f'{name}.layers.{i}.'
        h = _norm(w, p+'input_layernorm', x, not enc)
        q,k,v = [_lin(w, p+'self_attn.'+key+'_proj', h).view(1,n,-1,64).transpose(1,2) for key in 'qkv']
        q,k=rotary(q),rotary(k)
        if state is not None:
            if start:
                pk,pv=state.kv[i]
                k=torch.cat((pk,k),2)
                v=torch.cat((pv,v),2)
            state.kv[i]=(k[:,:,1-window:].clone(),v[:,:,1-window:].clone())
        y = F.scaled_dot_product_attention(q, k, v, attn_mask=attn_mask)
        y = _lin(w, p+'self_attn.o_proj', y.transpose(1,2).reshape(1,n,-1))
        x = x + y * w[p+'self_attn_layer_scale.scale']
        h = _norm(w, p+'post_attention_layernorm', x, not enc)
        if enc:
            y = _lin(w, p+'mlp.fc2', F.gelu(_lin(w, p+'mlp.fc1', h)))
        else:
            gate = F.silu(_lin(w, p+'mlp.gate_proj',h))
            y = _lin(w, p+'mlp.down_proj', gate * _lin(w, p+'mlp.up_proj',h))
        x = x + y * w[p+'mlp_layer_scale.scale']
    if not enc:
        x = _lin(w, name+'.output_proj', _norm(w, name+'.norm', x, True))
    if state is not None:state.position+=n
    return x.transpose(1,2).contiguous()

def _snake(w, name, x):
    alpha = w[name+'.alpha'].exp().view(1,-1,1)
    beta = w[name+'.beta'].exp().view(1,-1,1)
    return x + torch.sin(alpha*x).square() / (beta + 1e-9)

def _dequant(w, codes):
    result = 0
    for group, c in [('first',codes[:,:1]), ('rest',codes[:,1:])]:
        prefix = 'decoder.quantizer.rvq_'+group+'.'
        vector = 0
        for i,t in enumerate(c.T):
            p = f'{prefix}vq.layers.{i}._codebook.'
            total = w[p+'embedding_sum'].index_select(0,t)
            usage = w[p+'cluster_usage'].index_select(0,t).clamp_min(1e-5)
            vector = vector + total / usage[:,None]
        result = result + F.conv1d(vector.T.unsqueeze(0), w[prefix+'output_proj.weight'])
    return result

@torch.inference_mode()
def decode(state_dict, codes, state=None):
    """[frames,16] integer codes to 24k mono float32 audio. Short utterances."""
    w = state_dict
    codes = torch.as_tensor(codes, dtype=torch.long)
    if codes.ndim != 2 or codes.shape[1] != 16 or codes.shape[0] == 0:
        raise ValueError('Expected nonempty [frames,16] codes')
    x = _conv(w, 'decoder.pre_conv', _dequant(w, codes),state=state)
    x = _transformer(w, 'decoder.pre_transformer', x,state=state)
    for i in range(2):
        p = f'decoder.upsample.{i}.'
        x = _up(w,p+'0',x,2,state=state)
        h = _conv(w,p+'1.dwconv',x,state=state).transpose(1,2)
        h = _norm(w,p+'1.norm',h,eps=1e-6)
        h = _lin(w,p+'1.pwconv2',F.gelu(_lin(w,p+'1.pwconv1',h)))
        x = x + (h*w[p+'1.gamma']).transpose(1,2)
    x = _conv(w,'decoder.decoder.0',x,state=state)
    for idx,stride in enumerate((8,5,4,3),start=1):
        p = f'decoder.decoder.{idx}.block.'
        x = _up(w,p+'1',_snake(w,p+'0',x),stride,state=state)
        for i,dilation in enumerate((1,3,9),start=2):
            q = p+str(i)+'.'
            y = _conv(w,q+'conv1',_snake(w,q+'act1',x),dilation=dilation,state=state)
            x = x + _conv(w,q+'conv2',_snake(w,q+'act2',y),state=state)
    x = _conv(w,'decoder.decoder.6',_snake(w,'decoder.decoder.5',x),state=state)
    return x.flatten().clamp(-1,1)

def _quant(w,x):
    tokens = []
    for label,count in [('semantic',1),('acoustic',15)]:
        p = 'encoder.quantizer.'+label+'_residual_vector_quantizer.'
        h = F.conv1d(x,w[p+'input_proj.weight']).transpose(1,2)
        for i in range(count):
            q = f'{p}layers.{i}.codebook.'
            table = w[q+'embed_sum']/w[q+'cluster_usage'].clamp_min(1e-5)[:,None]
            chosen = torch.cdist(h, table.unsqueeze(0))[0].argmin(-1)
            tokens.append(chosen)
            h = h-table[chosen]
    return torch.stack(tokens, dim=1)

@torch.inference_mode()
def encode(state_dict, audio24k):
    """Mono normalized 24 kHz wave samples -> [frames,16] long tensor."""
    w = state_dict
    x = torch.as_tensor(audio24k,dtype=torch.float32).reshape(1,1,-1)
    p = 'encoder.encoder.layers.'
    x = _conv(w,p+'0',x)
    for idx,stride in enumerate((4,5,6,8)):
        q = p+str(idx*3+1)+'.block.'
        h = _conv(w,q+'1',F.elu(x))
        x = x + _conv(w,q+'3',F.elu(h))
        x = _conv(w,p+str(idx*3+3),F.elu(x),stride)
    x = _conv(w,p+'14',F.elu(x))
    x = _transformer(w,'encoder.encoder_transformer',x,enc=True)
    x = _conv(w,'encoder.downsample',x,stride=2,mode='replicate')
    return _quant(w,x)
