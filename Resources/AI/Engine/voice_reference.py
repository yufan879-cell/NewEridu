"""Resolve only packaged, auditioned Chinese references in an actor's own directory."""
from pathlib import Path
import hashlib
import io
import json
import re
import wave

FOLDERS = {
    '千夏': {'default': '千夏/中文语音-Sunna'},
    '叶瞬光': {'default': '叶瞬光/中文语音'},
    '大挽昼': {'default': '艾尔妲·挽星/中文语音-AdultSunbringer（角色待核实）'},
    '中挽昼': {'default': '林赛恩·挽星/中文语音'},
    '小挽昼': {'default': '德蕾琪娜·挽星/中文语音'},
    '蕾米埃尔': {key:'蕾米埃尔·丹/语音/' + key + '-中文'
               for key in ('remielle', 'RemielleBlack', 'SwimsuitRemielle')},
}
PROFILES = Path(__file__).resolve().parent.parent/'VoiceProfiles'
STYLES = ('normal', 'happy', 'soft', 'tease', 'shy', 'angry', 'sad', 'sleepy', 'comfort', 'excited')
CLOSE = {'shy':'soft', 'angry':'normal', 'sad':'soft', 'sleepy':'soft', 'comfort':'soft', 'excited':'happy'}


def choices(actor, group, style):
    if actor not in FOLDERS:
        raise ValueError('该角色仅支持文字聊天和原声。')
    groups = FOLDERS[actor]
    primary = next(iter(groups))
    group = group if group in groups else primary
    if style not in STYLES:
        style = 'normal'
    data = json.loads((PROFILES/(actor+'.json')).read_text('utf-8'))
    if data['actor'] != actor or data['version'] != 1:
        raise ValueError('声音配置不匹配。')
    options = [(group, style), (group, CLOSE.get(style,'normal')), (group, 'normal'), (primary, 'normal')]
    for key, mood in dict.fromkeys(options):
        ref = data['groups'].get(key, {}).get(mood)
        if ref and re.fullmatch(re.escape(groups[key])+r'/[^./:\\\x00][^/:\\\x00]{0,240}\.wav', ref['path']):
            yield key, mood, ref


def reference(source_root, ref):
    # Backend capability checks must not eagerly load either inference dependency.
    import numpy as np
    import torch
    path = source_root / ref['path']
    original = ref.get('originalName', '')
    if not path.exists() and re.fullmatch(r'[0-9a-f]{16}\.wav', original):
        path = path.with_name(original)
    if not path.is_file() or path.resolve() != path or not 50000 <= path.stat().st_size <= 960000:
        raise FileNotFoundError('未找到当前角色的中文参考录音。')
    blob = path.read_bytes()
    if hashlib.sha256(blob).hexdigest() != ref['sha256']:
        raise ValueError('参考录音与已核验的内容不一致。')
    with wave.open(io.BytesIO(blob), 'rb') as w:
        if (w.getnchannels(), w.getsampwidth(), w.getframerate()) != (1, 2, 48000):
            raise ValueError('参考录音需 48 kHz 单声道 16 位 WAV。')
        samples = np.frombuffer(w.readframes(w.getnframes()), '<i2').astype('f') / 32768.
    kernel = np.sinc(.475*np.arange(-48,49))*np.kaiser(97,8.)
    kernel = (kernel/kernel.sum()).astype('f')
    return torch.from_numpy(np.convolve(samples,kernel,mode='same')[::2].copy())
