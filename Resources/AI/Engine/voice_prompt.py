"""Chinese Qwen3-TTS Base text and reference prompt preparation."""
from tokenizers import Tokenizer, Regex, pre_tokenizers, normalizers, models, decoders
import torch


def tokenizer(d):
    model = models.BPE.from_file(str(d / 'vocab.json'), str(d / 'merges.txt'))
    tok = Tokenizer(model)
    tok.normalizer = normalizers.NFC()
    # Qwen2's Unicode pre-tokenization (with single-digit number boundaries).
    pat = r"(?i:'s|'t|'re|'ve|'m|'ll|'d)|[^\r\n\p{L}\p{N}]?\p{L}+|\p{N}| ?[^\s\p{L}\p{N}]+[\r\n]*|\s*[\r\n]+|\s+(?!\S)|\s+"
    tok.pre_tokenizer = pre_tokenizers.Sequence([
        pre_tokenizers.Split(Regex(pat), 'isolated'),
        pre_tokenizers.ByteLevel(add_prefix_space=False, use_regex=False)
    ])
    tok.decoder = decoders.ByteLevel()
    return tok


@torch.inference_mode()
def build(talker, tok, speaker, refcodes, reftext, text, non_streaming=False):
    """Return (prefill, trailing_text, tts_pad) for Talker.generate.
    Pass None as refcodes for speaker-only mode.
    """
    role = talker.text([151644, 77091, 198])
    bos, eos, pad = talker.text([151672, 151673, 151671]).split(1)
    lang = talker.codec([2154, 2156, 2055, 2157])
    wavpad, wavbos = talker.codec([2148, 2149]).split(1)
    speaker = torch.as_tensor(speaker, dtype=role.dtype).reshape(1,-1)
    start = torch.cat((role, lang + pad, speaker + pad, wavpad + bos))

    ids = tok.encode(text, add_special_tokens=False).ids
    if refcodes is not None:
        ids = tok.encode(reftext, add_special_tokens=False).ids + ids
        wav = torch.cat((wavbos, talker.audio(refcodes)))
    else:
        wav = wavbos
    txt = torch.cat((talker.text(ids), eos))

    if non_streaming:
        return torch.cat((start, txt + wavpad, wav + pad)), pad, pad
    gap = len(wav) - len(txt)
    if gap >= 0:
        overlay = torch.cat((txt, pad.expand(gap, -1)))
        tail = pad
    else:
        overlay, tail = txt[:len(wav)], txt[len(wav):]
    return torch.cat((start, overlay + wav)), tail, pad
