"""Local speech preparation. Never send markup, code fences, tools or private thought to the talker."""
import re
import unicodedata

_DIGITS = '零一二三四五六七八九'
def _number(s):
    if '.' in s:
        a,b = s.split('.', 1)
        return _number(a)+'点'+''.join(_DIGITS[int(x)] for x in b)
    if len(s) > 8 or s.startswith('0'):
        return ''.join(_DIGITS[int(x)] for x in s)
    if len(s)>4:
        low = int(s[-4:])
        suffix = ('零' if low < 1000 else '') + ('一' if 10<=low<20 else '') + _number(str(low))
        return _number(s[:-4])+'万'+(suffix if low else '')
    out = ''
    zero = False
    for i, digit in enumerate(s):
        offset = len(s) - 1 - i
        if digit=='0':
            zero = True
            continue
        if zero:
            out+='零'
            zero=False
        if offset!=1 or digit!='1' or out:
            out+=_DIGITS[int(digit)]
        out+=('', '十', '百', '千')[offset]
    return out


def _plain(s):
    # A quoted brace in a tool payload must not expose the rest of that payload.
    plain, depth = [], 0
    string = escaped = False
    for ch in s:
        if string:
            if ch=='"' and not escaped:
                string=False
            escaped=(ch=='\\' and not escaped)
        elif depth and ch=='"':
            string=True
        elif ch in '[{':
            depth+=1
        elif ch in ']}':
            depth=max(0,depth-1)
        elif not depth:
            plain.append(ch)
    return ''.join(plain)


def clean(text):
    s = unicodedata.normalize('NFKC', text[:4000])
    s = re.sub(r'<(think(?:ing)?|analysis|tool_call|script)\b[^>]*>.*?(?:</\1>|\Z)', ' ', s, flags=re.S|re.I)
    s = re.sub(r'```.*?(?:```|\Z)|~~~.*?(?:~~~|\Z)|`[^`]*(?:`|\Z)', ' ', s, flags=re.S)
    s = re.sub(r'!?\[([^\]\n]+)\]\([^)]*\)', r'\1', s)
    s = re.sub(r'\\(?:d?frac)\s*\{([0-9]+)\}\s*\{([0-9]+)\}',r'\2分之\1',s)
    s = re.sub(r'\\sqrt\s*\{([0-9.]+)\}',r'根号\1',s)
    s = s.replace(r'\times','×').replace(r'\div','÷').replace(r'\cdot','乘以')
    s = _plain(s)
    s = re.sub(r'(?i)https?://[^\s，。！？]+|</?[a-zA-Z|][^>]*>|【[^】]*(?:】|\Z)', ' ', s)
    s = re.sub(r'(?m)^\s*(?:[-+*#>]+|[0-9]+[.)、])\s+', '', s)
    s = re.sub(r'\(([0-9. +\-*/×÷]+)\)',r'左括号\1右括号',s)
    s = re.sub(r'\([^)]*(?:\)|\Z)', ' ', s)
    s = re.sub(r'\*\*([^*]+)\*\*', r'\1', s)
    s = re.sub(r'(?<=\d)\s*\^([23])(?!\d)',lambda m:'的平方' if m[1]=='2' else '的立方',s)
    ops={'+':'加','-':'减','−':'减','*':'乘以','×':'乘以','/':'除以','÷':'除以','=':'等于',
         '>':'大于','<':'小于','≤':'小于等于','≥':'大于等于','≈':'约等于','≠':'不等于'}
    s = re.sub(r'(?<=[0-9方号])\s*([+*/÷=×−<>≤≥≈≠-])\s*(?=[0-9左负-])',lambda m:ops[m[1]],s)
    s = re.sub(r'\*[^*\n]+(?:\*|$)', ' ', s)
    s = re.sub(r'(?<![0-9])[-−](?=[0-9])','负',s)
    s = re.sub(r'(?<=[0-9]),(?=[0-9]{3}(?![0-9]))','',s)
    s = re.sub(r'([0-9]{1,2}):([0-9]{2})',lambda m:_number(str(int(m[1])))+'点'+(_number(m[2])+'分' if m[2]!='00' else ''),s)
    s = re.sub(r'[0-9]{4}(?=年)',lambda m:''.join(_DIGITS[int(ch)] for ch in m[0]),s)
    s = re.sub(r'([0-9]+(?:\.[0-9]+)?)(%?)',lambda m:('百分之' if m[2] else '')+_number(m[1]),s)
    s = s.replace('°C','摄氏度').replace('℃','摄氏度').replace('~','，')
    s = re.sub(r'\s*\n+\s*','。',s)
    s = re.sub(r'[^\u3400-\u9fffA-Za-z ，。？！、：；,;:.?!…—“”‘’]','',s)
    s = re.sub(r'[。！？!?，,；;….]{2,}',lambda m: m[0][0],s)
    return re.sub(' +',' ',s).strip(' ，,。')

def phrases(text):
    s=clean(text)
    while s:
        # The tail of a Mandarin utterance can overflow the preferred
        # length slightly. Leave English mixed sentences at their old bound.
        limit=40
        extra=6 if not re.search('[a-zA-Z]',s[:46]) else 0
        if len(s)<=limit+extra:
            n=len(s)
        else:
            upper=min(limit,len(s)-6)
            strong=[m.end() for m in re.finditer(r'[。！？!?；;.…]',s[:upper])]
            soft=[m.end() for m in re.finditer(r'[，,、：: ]',s[:upper])]
            # Prefer a whole sentence. Avoid an additional synthesis
            # pass if a later clause break fits the tail in one phrase.
            target=len(s)-limit-extra
            valid=[p for p in strong if p>=9]
            fine=[p for p in soft if p>=6]
            n=valid[-1] if valid else (fine[-1] if fine else upper)
            if 0<target<=upper and n<target and fine and fine[-1]>=target:n=fine[-1]
            if s[n-1].isascii() and s[n-1].isalpha() and s[n].isascii() and s[n].isalpha():
                m=re.search('[a-zA-Z]+$',s[:n])
                if m and m.start()>=6:n=m.start()
        line,s=s[:n].strip(),s[n:].strip()
        if re.search(r'[\u3400-\u9fffA-Za-z]',line):
            if line[-1] not in '。！？!?…；，,.':line+='。'
            yield line
