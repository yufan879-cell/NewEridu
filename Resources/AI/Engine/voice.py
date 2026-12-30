"""One shared local Qwen3-TTS 0.6B Base instance. All audio is 24 kHz mono s16le."""
from collections import deque, OrderedDict
import os
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from threading import Lock
import gc
import time
import re
import wave

import numpy as np
import torch

import voice_codec as codec
from voice_speaker import speaker_embedding
from voice_prompt import build, tokenizer
from voice_reference import choices, reference
from voice_text import clean, phrases
from voice_pauses import Pauses
from voice_talker import Talker
from voice_weights import load

_RATE = 24000
# The first few codec frames may consist entirely of breath or silence.
# Start decoding early, then coalesce later packets for sustained throughput.
_FIRST = 6
_BLOCK = 10
_HISTORY = 20
_SAMPLES_PER_CODE = 1920

class _Aborted(Exception):
    pass


def takes(text, continuous=True):
    """Keep ordinary Mandarin stories in one pass, including their punctuation.

    Mixed-language text and long paragraphs keep the conservative clause
    packer. Do not join already packed fragments: its safety punctuation
    would insert stops into the original sentence.
    """
    if continuous:
        plain = clean(text)
        if (40 < len(plain) <= 76 and not re.search('[a-zA-Z]', plain)
                and len(re.findall('[。！？!?；;]', plain)) <= 5
                and re.search('[\u3400-\u9fff]', plain)):
            yield plain if plain[-1] in '。！？!?…；，,.' else plain + '。'
            return
    yield from phrases(text)


class Voice:
    """All calls share the talker, codec, and strictly actor-scoped reference embeddings."""
    @torch.inference_mode()
    def __init__(self, model_path, source_root, cache_dir):
        if torch.get_num_threads()>4:
            torch.set_num_threads(4)
        base=Path(model_path).expanduser().resolve()
        self._root=Path(source_root).expanduser().resolve()
        self._tok=tokenizer(base)
        self._lock=Lock()
        self._refs={}
        self.frame_rtf=0.
        self._streaming=os.environ.get('ERIDU_TTS_STREAM','1')!='0'
        self._continuous=self._streaming and not os.environ.get('ERIDU_ECO')
        self._seeds=OrderedDict()
        self._max_seeds=1 if os.environ.get('ERIDU_ECO') else 3
        self._pool=ThreadPoolExecutor(max_workers=1,thread_name_prefix='EriduSpeech')
        # Keep voice fingerprints in memory only. Drop them together with the model.
        w=load(base)
        self._speaker={k:v for k,v in w.items() if k.startswith('speaker_encoder.')}
        self._talker=Talker(w,dtype=torch.float16)
        del w
        wc=load(base,'codec')
        self._decoder={k:v for k,v in wc.items() if k.startswith('decoder.')}
        self._encoder={k:v for k,v in wc.items() if k.startswith('encoder.')}
        del wc
        gc.collect()

    def _get(self, actor, group, style, cancelled=lambda:False):
        for key, mood, item in choices(actor,group,style):
            if cancelled():raise InterruptedError()
            tag=(actor,key,mood,item['sha256'],item['text'])
            if tag not in self._refs:
                try:
                    a=reference(self._root,item)
                except (OSError, ValueError, EOFError, wave.Error):
                    continue
                if cancelled():raise InterruptedError()
                speaker=speaker_embedding(self._speaker,a)
                if cancelled():raise InterruptedError()
                self._refs[tag]=(speaker,codec.encode(self._encoder,a),item['text'])
            return self._refs[tag]
        raise FileNotFoundError('未找到'+actor+'的匹配中文参考录音，请检查素材位置和文件完整性。')

    @torch.inference_mode()
    def prepare(self, actor, group='', style='normal', cancelled=lambda:False, prime_codec=False):
        with self._lock:
            _,history,_=self._get(actor,group,style,cancelled)
            if self._streaming and prime_codec and not cancelled():
                # Use the same serial queue. A following speak() will reuse
                # this exact seed once ready. No wait on a character switch.
                self._pool.submit(self._warm_prefix,history,cancelled)

    def _warm_prefix(self,history,cancelled):
        if not cancelled():self._prefix(history)

    @torch.inference_mode()
    def _prefix(self, history):
        # Only the serial decoder thread accesses the cache. Each history
        # tensor is owned by an exact (actor, outfit, style, hash, text) key.
        # Never carry a user's utterance into the next line.
        if history not in self._seeds:
            state=codec.StreamState()
            codec.decode(self._decoder,history[-_HISTORY:],state)
            self._seeds[history]=state
            while len(self._seeds)>self._max_seeds:self._seeds.popitem(last=False)
        self._seeds.move_to_end(history)
        return self._seeds[history].fork()

    @torch.inference_mode()
    def _decode(self, codes, count, initial=None):
        if initial is None:
            samples=codec.decode(self._decoder,codes)[-count*_SAMPLES_PER_CODE:]
        else:
            samples=codec.decode(self._decoder,codes,initial.result())
            if samples.numel()!=count*_SAMPLES_PER_CODE:
                raise RuntimeError("语音分段样本数异常。")
        result=samples.numpy().copy()
        if not np.isfinite(result).all():
            raise FloatingPointError('合成语音出现数值溢出。')
        return result

    @torch.inference_mode()
    def speak(self, text, style, emit, cancelled, actor, group=''):
        """Call emit(bytes) on this thread and discard pending chunks upon cancellation."""
        if cancelled(): return
        with self._lock:
            if cancelled(): return
            lines=tuple(takes(text,self._continuous))
            if not lines: return
            self.boundaries=len(lines)-1
            self.phonetic_length=sum(len(line) for line in lines)
            ref=self._get(actor,group,style,cancelled)
            self.pause_trimmed=0
            self.opening_delay=0.
            def deliver(pcm):
                if not self.opening_delay:
                    self.opening_delay=time.perf_counter()-began
                emit(pcm)
            # Include prefill and clipped lead-in but exclude model loading
            # and voice reference extraction, which do not recur at a split.
            began=time.perf_counter()
            shaping=Pauses(style,deliver)
            for i,line in enumerate(lines):
                if cancelled():return
                try:
                    self._speak_line(line,ref,self._pool,shaping.feed,cancelled)
                    if cancelled():return
                    between=(140 if line[-1] in '。！？!?' else 80) if i+1<len(lines) else 0
                    shaping.finish(between)
                    self.pause_trimmed=shaping.removed
                except _Aborted:
                    return

    def _speak_line(self,line,reference,pool,emit,cancelled):
        speaker,history,transcript=reference
        initial=pool.submit(self._prefix,history) if self._streaming else None
        prompt,trail,pad=build(self._talker,self._tok,speaker,history,transcript,line)
        scheduled=deque()
        started=False
        emitted=0
        tail=np.empty(0,dtype='f')
        def check():
            if cancelled():raise _Aborted()
        def output(x,final=False):
            nonlocal started,emitted,tail
            check()
            x=np.concatenate([tail,x])
            if not started:
                active=np.flatnonzero(np.abs(x)>.006)
                if len(active)==0:
                    tail=x[-960:]
                    return
                x=x[max(0,active[0]-960):]
                k=min(96,len(x))
                if k:x[:k]*=np.linspace(0,1,k)
                started=True
            if final:
                active=np.flatnonzero(np.abs(x)>.003)
                x=x[:(active[-1]+2600 if len(active) else 1300)]
                k=min(180,len(x))
                if k:x[-k:]*=np.linspace(1,0,k)
                tail=np.empty(0,dtype='f')
            else:
                tail=x[-240:]
                x=x[:-240]
            if not len(x):return
            # Once speech has started, a quiet stretch can be a breath or
            # the tail before EOS. Let Pauses bound it, and keep decoding
            # to EOS / max_steps so a later syllable cannot be lost.
            # Same fixed 1.5 dB gain for the entire utterance. No level pumping.
            emit(np.rint(np.clip(x*1.1885,-.996,.996)*32767).astype('<i2').tobytes())
            emitted+=len(x)
        def submit(codes,k):
            if initial is not None:
                span=codes[-k:].clone()
            else:
                span=torch.cat((history,codes))[-(_HISTORY+k):].clone()
            scheduled.append(pool.submit(self._decode,span,k,initial))
        sent=0
        self.frame_rtf=0.
        frame_times=deque(maxlen=14)
        def progress(n,codes):
            nonlocal sent
            check()
            now=time.perf_counter()
            frame_times.append(now)
            # Exclude reference conditioning and prefill. The player uses this
            # measured cadence to budget for the remaining speech.
            if n>=5:self.frame_rtf=(now-frame_times[0])/(.08*(len(frame_times)-1))
            # A quiet first packet can disappear completely. Ramp toward
            # throughput packets only after *audible* samples were delivered.
            if not self._continuous:
                interval=8 if not sent else (5 if sent<18 else (7 if sent<30 else _BLOCK))
            elif not sent:interval=_FIRST
            elif emitted<_RATE*1.1:interval=5
            elif emitted<_RATE*2.4:interval=7
            else:interval=_BLOCK
            if n-sent>=interval:
                submit(codes,n-sent)
                sent=n
            while scheduled and (scheduled[0].done() or len(scheduled)>1):
                output(scheduled.popleft().result())
        # Cap runaways relative to the expected length of spoken Mandarin.
        characters=len(re.findall(r'[\u3400-\u9fffA-Za-z0-9]',line))
        # Up to 76 Mandarin characters can use one causal state. Bound
        # allocations to 368 codes, including a possible final pause.
        maximum=max(36,min(368 if len(line)>47 else 196,24+int(4.5*characters)))
        c=self._talker.generate(prompt,trail,pad,max_steps=maximum,temperature=.82,
                                sub_temperature=.90,min_steps=4,progress=progress)
        check()
        k=len(c)-sent
        if k:submit(c,k)
        while scheduled:
            check()
            output(scheduled.popleft().result(),not scheduled)
        if len(tail):output(np.empty(0,dtype='f'),True)
        if emitted==0:
            raise RuntimeError('未生成有效语音，请重试。')
