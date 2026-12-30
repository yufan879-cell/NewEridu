"""Single-utterance CPU speaker encoder for the Qwen3-TTS 12 Hz Base checkpoint."""
from functools import lru_cache

import numpy as np
import torch
import torch.nn.functional as F


@lru_cache(None)
def _filter_bank(n=128):
    # Area-normalized Slaney mel filters, 24 kHz with a 1024-point transform.
    log_step = np.log(6.4) / 27.0
    m = np.linspace(0, 15 + np.log(12) / log_step, n + 2)
    hz = np.where(m < 15, m * (200 / 3), 1000 * np.exp(log_step * (m - 15)))
    bins = np.fft.rfftfreq(1024, d=1.0 / 24000)
    slopes = (bins[None, :] - hz[:-1, None]) / np.diff(hz)[:, None]
    triangles = np.maximum(0, np.minimum(slopes[:-1], 1.0 - slopes[1:])).astype('f')
    triangles *= (2.0 / (hz[2:] - hz[:-2]))[:, None]
    return torch.from_numpy(triangles)


def log_mel(audio24k):
    x = torch.as_tensor(audio24k, device='cpu', dtype=torch.float32).flatten()
    if x.numel() < 2048:
        raise ValueError('The reference utterance is too short')
    frames = F.pad(x[None, :], (384, 384), mode='reflect')
    spectrum = torch.stft(frames, 1024, 256, 1024, torch.hann_window(1024),
                          center=False, return_complex=True)
    amplitude = (torch.view_as_real(spectrum).square().sum(-1) + 1e-9).sqrt()
    return (_filter_bank() @ amplitude).clamp_min_(1e-5).log_()


@torch.inference_mode()
def speaker_embedding(state_dict, audio24k):
    """Accept a 1-D waveform (-1..1) and the entire unmodified state dictionary."""
    name = 'blocks.0.conv.weight'
    root = next(k[:-len(name)] for k in state_dict if k.endswith(name)
                and ('speaker_encoder.' in k or k == name))

    def conv(key, x, d=1):
        w = state_dict[root + key + '.weight'].float()
        b = state_dict[root + key + '.bias'].float()
        span = (w.shape[2] - 1) * d // 2
        if span:
            x = F.pad(x, (span, span), mode='reflect')
        return F.conv1d(x, w, b, dilation=d)

    def tdnn(key, x, d=1):
        return conv(key + '.conv', x, d).relu_()

    features = tdnn('blocks.0', log_mel(audio24k))
    stages = []
    for i, dilation in enumerate((2, 3, 4), start=1):
        path = 'blocks.%d.' % i
        portions = tdnn(path + 'tdnn1', features).chunk(8, dim=1)
        results = [portions[0]]
        for j, p in enumerate(portions[1:]):
            branch = p if j == 0 else p + results[-1]
            results.append(tdnn(path + 'res2net_block.blocks.%d' % j, branch, dilation))
        out = tdnn(path + 'tdnn2', torch.cat(results, dim=1))
        squeezed = conv(path + 'se_block.conv1', out.mean(-1, keepdim=True)).relu_()
        gate = conv(path + 'se_block.conv2', squeezed).sigmoid_()
        features = features + out * gate
        stages.append(features)

    frames = tdnn('mfa', torch.cat(stages, dim=1))

    def moments(weight):
        avg = (frames * weight).sum(-1, keepdim=True)
        var = ((frames - avg).square() * weight).sum(-1, keepdim=True)
        return torch.cat([avg, var.clamp_min_(1e-12).sqrt_()], dim=1)

    context = moments(1. / frames.size(-1)).expand(-1, -1, frames.size(-1))
    hidden = tdnn('asp.tdnn', torch.cat((frames, context), dim=1)).tanh_()
    weights = conv('asp.conv', hidden).softmax(dim=-1)
    return conv('fc', moments(weights)).flatten()
