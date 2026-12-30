"""Read the two local safetensors files without unpickling or writing model files."""
from pathlib import Path
import json
import math
import mmap
import struct
import torch


def load(base, name='main'):
    path = Path(base) / ('speech_tokenizer' if name == 'codec' else '') / 'model.safetensors'
    if not path.is_file():
        raise FileNotFoundError('缺少语音模型文件 ' + path.parent.name + '/' + path.name)
    with path.open('rb') as f:
        size = f.seek(0, 2)
        if not 8 < size < 4 * 1024**3:
            raise ValueError('本地声音模型大小不符。')
        f.seek(0)
        n, = struct.unpack('<Q', f.read(8))
        if n > min(size - 8, 10_000_000):
            raise ValueError('语音模型文件头损坏。')
        header = json.loads(f.read(n))
        m = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_COPY)
    tensors = {}
    end_offset = 0
    for key, entry in header.items():
        if key == '__metadata__':
            continue
        dtype = {'F32':torch.float32, 'F16':torch.float16, 'BF16':torch.bfloat16,
                 'I64':torch.int64, 'I32':torch.int32, 'BOOL':torch.bool}[entry['dtype']]
        shape = entry['shape']
        a, b = entry['data_offsets']
        if (not 0 <= a < b <= size - 8 - n or len(shape) > 8 or
                any(type(d) is not int or d < 1 or d > 10_000_000 for d in shape) or
                b - a != math.prod(shape) * dtype.itemsize):
            raise ValueError('语音模型的权重位置或形状错误。')
        end_offset = max(end_offset, b)
        x = torch.frombuffer(m, dtype=dtype, count=math.prod(shape), offset=8+n+a).view(shape)
        tensors[key] = x.float() if name == 'codec' else x
    if not tensors or n + 8 + end_offset != size:
        raise ValueError('请检查语音模型是否完整。')
    return tensors
