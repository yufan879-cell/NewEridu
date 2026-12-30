"""Bound unusually long generated silence, independently of PCM packet sizes.
The queue and the lip animation both consume the same adjusted samples.
"""
import numpy as np

_SAMPLES=240  # 10 ms at 24 kHz
_FADE=np.linspace(0,1,_SAMPLES,dtype='f')

class Pauses:
    def __init__(self,style,emit):
        self.emit=emit
        self.limit=50 if style in ('sleepy','comfort','soft','sad') else 42
        self.remainder=b''
        self.quiet=0
        self.first=self.last=None
        self.removed=0

    def _close(self,parts):
        if self.first is not None:
            if self.last is None:parts.append(self.first)
            else:
                # Both blocks passed the quiet test. A short overlap keeps
                # any remaining low-level noise continuous across the cut.
                merged=np.rint(self.first*(1-_FADE)+self.last*_FADE).astype('<i2')
                parts.append(merged)
        self.first=self.last=None
        self.quiet=0

    def feed(self,pcm):
        if len(pcm)%2:raise ValueError('invalid PCM buffer')
        data=self.remainder+pcm
        n=len(data)//(_SAMPLES*2)
        self.remainder=data[n*_SAMPLES*2:]
        if not n:return
        blocks=np.frombuffer(data,dtype='<i2',count=n*_SAMPLES).reshape(n,_SAMPLES)
        x=blocks.astype('f')
        # ~ -52 dBFS RMS and below -39 dBFS peak. A sharp consonant or
        # a breath above either threshold immediately ends a quiet run.
        silent=((x*x).mean(axis=1)<82**2)&(np.max(np.abs(x),axis=1)<365)
        parts=[]
        for block,quiet in zip(blocks,silent):
            if not quiet:
                self._close(parts)
                parts.append(block)
                continue
            self.quiet+=1
            if self.quiet<self.limit:parts.append(block)
            elif self.quiet==self.limit:self.first=block.copy()
            else:
                self.last=block.copy()
                self.removed+=_SAMPLES
        if parts:self.emit(np.concatenate(parts).tobytes())

    def finish(self,break_ms=0):
        # Keep a short natural separation after splitting a long sentence.
        # Audio already left at the end of a phrase counts towards it.
        if not break_ms and self.quiet >= 160:
            # A generated tail of silence can outlast the player's queue.
            # Do not restart the player just for the pending 10 ms of silence.
            # Retain a partial final block if it contains audible content.
            last = np.frombuffer(self.remainder,dtype='<i2').astype('f')
            if not len(last) or ((last*last).mean()<82**2 and np.max(np.abs(last))<365):
                self.first=self.last=None
                self.quiet=0
                self.remainder=b''
                return
        pad=max(0,break_ms//10-self.quiet)
        parts=[]
        self._close(parts)
        final=(np.concatenate(parts).tobytes() if parts else b'')+self.remainder
        self.remainder=b''
        if pad:final+=bytes(pad*2*_SAMPLES)
        if final:self.emit(final)
