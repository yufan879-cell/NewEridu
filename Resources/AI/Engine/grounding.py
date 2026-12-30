"""Narrow, local checks for elementary mathematics in Chinese conversation.

Only whole, unambiguous questions and explicit mathematical claims enter this
module. No evaluation of expressions, file access, external services or model.
"""
import re
import unicodedata
from dataclasses import dataclass, field
from fractions import Fraction
from math import isqrt
from typing import Callable, Optional


def _compact(text):
    return re.sub(r'\s+', '', unicodedata.normalize('NFKC', text))


@dataclass(frozen=True)
class Result:
    evidence: str
    _test: Callable[[str], bool] = field(repr=False)

    def accepts(self, answer: str) -> bool:
        if not isinstance(answer, str) or not answer.strip() or len(answer) > 4096:
            return False
        a = _compact(answer).replace('**', '').replace('`', '')
        return a == _compact(self.evidence) or self._test(a)


# Bounded elementary numerals. Do not silently read 一百二 as 102 or 120.
_DIGITS = '零一二三四五六七八九'
_CN = r'[零一二三四五六七八九十百千万两]{1,9}'
_DECIMAL = r'[0-9]{1,9}(?:\.[0-9]{1,6})?'
_NUM = rf'(?:{_DECIMAL}|{_CN})'


def _chinese(n):
    if n < 10:
        return _DIGITS[n]
    for power, name in ((10000, '万'), (1000, '千'), (100, '百'), (10, '十')):
        if n >= power:
            k, r = divmod(n, power)
            head = ('' if n < 20 else _DIGITS[k]) + name
            if not r:
                return head
            # e.g. 一百一十, not 一百十
            mid = '零' if r < power // 10 else ('一' if 10 <= r < 20 else '')
            return head + mid + _chinese(r)


def _number(s):
    if s.isascii():
        return Fraction(s)
    s = s.replace('两', '二')
    total = last = 0
    for char in s:
        if char in _DIGITS:
            last = _DIGITS.index(char)
        else:
            total += (last or 1) * 10 ** ('十百千万'.index(char) + 1)
            last = 0
    n = total + last
    return Fraction(n) if n <= 10000 and _chinese(n) == s else None


def _fmt(value):
    n, d = value.numerator, value.denominator
    # The conversion table uses only terminating ratios for returned answers.
    whole, rem = divmod(n, d)
    digits = ''
    while rem and len(digits) < 16:
        digit, rem = divmod(rem * 10, d)
        digits += str(digit)
    if rem:
        return None
    return str(whole) + ('.' + digits if digits else '')


def _verdict(s):
    # An explicit verdict, not 是 in 是偶数, or 对 in 对于.
    s = re.sub(r'^(?:嗯+|哎|唔|哈+|绳匠)[,。!~]+', '', s)
    s = re.sub(r'^(?:你(?:的|这个)?|这个|这种|这条|这道题的)?(?:说法|判断|结论|观点|答案|想法|猜想|理解|推理|断言|这句话|你说的|你说得|你想的)(?:是|完全|确实|基本|当然)?', '', s)
    if re.match(r'^(?:同意|没问题|没错|没毛病|完全正确|说得很对|当然对|说对了)(?!才怪)', s):
        return True
    if re.match(r'^(?:并非|不是所有|不一定|不完全|不全是|不都是|不对|不正确|错了|错误|不成立|不可能|没错才怪)', s):
        return False
    for truth, pattern in ((False, '不|错|不是|没有|不行|否'), (True, '是|对|正确|没错|成立|有|当然|完全正确|确实是|没有错|没有问题|确实如此|没错的')):
        if re.match(r'^(?:' + pattern + r')(?:的|啊|呀|哦|呢|啦|哟|吧|喔|哈|了)?(?:[,。!~…;:]|$)', s):
            return truth
    return None


# For positive integers these classes are exhaustive: 1, 2, odd primes,
# even composites, odd composites. Any even integer >2 is composite, so
# there is no missing sixth class. Witnesses are calculated, not sampled
# as a proof of a universal statement.
_POS, _ODD, _EVEN, _PRIME, _COMP = '正整数', '奇数', '偶数', '质数', '合数'
_ODDP, _EVENP, _ODDC, _EVENC = '奇质数', '偶质数', '奇合数', '偶合数'
_CATS = (_POS, _ODD, _EVEN, _PRIME, _COMP, _ODDP, _EVENP, _ODDC, _EVENC)
_CAT = '(?:' + '|'.join(_CATS) + ')'


def _classes(n):
    parity = _ODD if n % 2 else _EVEN
    labels = {parity}
    if n > 0:
        labels.add(_POS)
    if n > 1:
        prime = all(n % d for d in range(2, isqrt(n) + 1))
        kind = _PRIME if prime else _COMP
        labels.update((kind, parity[0] + kind))
    return labels


# Enough representatives to obtain at least two witnesses for every
# non-singleton class and for every non-singleton intersection.
_SMALL = tuple((n, _classes(n)) for n in range(1, 26))
_EVEN_PROOF = '大于2的偶数都能被2整除，所以都是合数。'


def _normal(s):
    s = s.replace('素数', _PRIME)
    return re.sub(r'([奇偶])数(?:的|型)?([质合]数)', r'\1\2', s)


def _describe(n):
    labels = _classes(n)
    parity = _ODD if _ODD in labels else _EVEN
    kind = '质数' if _PRIME in labels else '合数' if _COMP in labels else ''
    if not kind:
        return f'{n}是{parity}，既不是质数也不是合数。'
    return f'{n}是{parity}，也是{kind}。'


_ALL = re.compile(
    rf'(?:所有的?|全部的?|每一?个|任意一?个|任何一?个)?({_CAT})'
    rf'(?:是否)?(?:一定|必然|肯定|确实)?(?:全都|都|全|均|总)?(?:一定|必然)?(不是|是|为|属于)({_CAT})')
_SINGLE = re.compile(rf'({_NUM})(?:也|又|既|本身|就|其实|当然|确实)?(不是|并非|是|为|属于|不属于|算)(?:一?个|唯一的?|最小的?)?({_CAT})')
_ONLY = re.compile(rf'唯一(?:一?个)?的?({_CAT})')
_SCOPE = re.compile(
    rf'(?:(?P<first>{_NUM})就?是)?(?:在)?(?:所有的?)?(?P<kind>{_CAT})(?:当中|之中|里面|里|中)'
    rf'的?[,，]?(?:(?P<second>{_NUM})就?是)?$')
_ALSO = re.compile(rf',?(?:但|而且|而|并且|同时|却)?(?:也|还|又)?(是|不是|属于|不属于)(?:一?个)?({_CAT})')


def _witnesses(left, right, negative=False):
    return [n for n, labels in _SMALL if left in labels and ((right in labels) != negative)]


def _valid_claims(a):
    """Reject explicit false claims, including a dropped qualifier after 唯一."""
    a = re.sub(rf'只有({_NUM})才?是({_CAT})', r'\1是唯一的\2', a)
    for m in _ONLY.finditer(a):
        before = a[:m.start()]
        after = a[m.end():]
        if re.search(r'(?:不是|并非|不算|不是一个)$', before):
            continue
        kind = m[1]
        scope = _SCOPE.search(before)
        if scope:
            candidates = _witnesses(scope['kind'], kind)
        elif after.startswith(('的质数', '是质数的', '的合数')):
            continue
        else:
            candidates = _witnesses(kind, kind)
        if len(candidates) != 1:
            return False
        if scope:
            stated = scope['first'] or scope['second']
            if stated and _number(stated) != candidates[0]:
                return False
        value = re.match(rf'(?:就?是|为|:|=)({_NUM})', after)
        if value and _number(value[1]) != candidates[0]:
            return False
    for m in _SINGLE.finditer(a):
        if '不是唯一' in m[0] or '并非唯一' in m[0]:
            continue
        n = _number(m[1])
        if n is None or n.denominator != 1 or n > 9999:
            continue
        if re.search(r'(?:除|除了|并非|不是说|[0-9.])$', a[:m.start()]):
            continue
        positive = m[2] not in ('不是', '并非', '不属于')
        labels = _classes(int(n))
        if (m[3] in labels) != positive:
            return False
        also = _ALSO.match(a, m.end())
        if also and (also[2] in labels) != (also[1] in ('是', '属于')):
            return False
    clauses = re.split(r'[,。!;:]', a)
    for i, clause in enumerate(clauses):
        claim = _ALL.fullmatch(clause.rstrip('的哦呀呢啊啦'))
        if not claim:
            continue
        counter = _witnesses(claim[1], claim[3], claim[2] != '不是')
        if counter:
            # “除了 n，所有…” and “…，只有 n 例外” qualify the claim.
            nearby = clauses[max(0, i-1):i] + clauses[i+1:i+2]
            if len(counter) == 1 and any(
                re.search('除|以外|之外|例外', part) and
                any(_number(s) == counter[0] for s in re.findall(_NUM, part))
                for part in nearby
            ):
                continue
            return False
    return True


def _math_result(evidence, truth=None, value=None, subject=None, counterexample=None):
    def test(a):
        a = _normal(a)
        if re.search('你刚才|你(?:已经|也|之前)?提到|你举的|你给出|你的反例|你提供|我记得你|你昨天|上次|你前面|不确定|我猜|我忘了|我不知道|说不准|大概是|可能是',a):
            return False
        if subject is not None:
            a = re.sub(r'(?:它|这个数)(?=是|不是|属于|算)', str(subject), a)
        if not _valid_claims(a):
            return False
        verdict = _verdict(a)
        if truth is False and re.search(r'(?:你的?|这个|这种|该)(?:判断|说法|观点|结论|想法|答案|推理|猜想)(?:是|完全|确实|基本)?(?:没错|正确|没问题|没毛病|成立|对的)|你说(?:的|得)(?:很|完全)?对', a):
            return False
        if truth is not None and verdict is not None and truth != verdict:
            return False
        if verdict is None and value is None and not re.search(_CAT,a):
            return False
        if counterexample is not None and not (len(a)<=5 and verdict is False):
            # An extra condition such as "if greater than two" by itself
            # does not address the original false universal assertion.
            numbers=re.findall(rf'(?<![0-9.])({_NUM})(?![0-9.])',a.replace('唯一',''))
            if not any(_number(t)==counterexample for t in numbers):return False
            if not re.search(_CAT+'|反例|例外|除了',a):return False
        if value is not None:
            stated = re.search(rf'(?:最小|唯一)的?{_CAT}(?:是|为|=|:)({_NUM})', a)
            if stated and _number(stated[1]) != value:
                return False
            numbers = re.findall(rf'(?<![0-9.])({_NUM})(?![0-9.])', a.replace('唯一', ''))
            if not any(_number(t) == value for t in numbers):
                return False
        if subject is not None:
            standalone = re.fullmatch(rf'(?:它)?(不是|是|属于|算)?(?:一?个)?({_CAT})[。!~呀呢哦]*', a)
            if standalone and (standalone[2] in _classes(subject)) != (standalone[1] != '不是'):
                return False
        return True
    return Result(evidence, test)


def _integer_fact(q, asked, positive):
    q = _normal(q).replace('是不是', '是').replace('是否是', '是')
    q = re.sub(r'^是(?=所有|每|全部|任意|任何)', '', q)
    unique = re.fullmatch(rf'({_NUM})是唯一(?:一?个)?的?({_CAT})', q)
    reverse = re.fullmatch(rf'唯一(?:一?个)?的?({_CAT})是({_NUM})', q)
    if unique or reverse:
        n, kind = unique.groups() if unique else reverse.groups()[::-1]
        n = _number(n)
        if n is None or n.denominator != 1 or n > 9999 or (positive and not n):
            return None
        values = _witnesses(kind, kind)
        if len(values) > 1:
            return _math_result(f'{kind}不止一个。例如{values[0]}和{values[1]}都是{kind}。', False)
        return _math_result(f'唯一的{kind}是{values[0]}。' + _EVEN_PROOF, values[0] == n)
    m = re.fullmatch(rf'({_NUM})(?:是|属于|算|是不是|是否为|是否是|是否属于|算不算|算是|为|不是)(?:一?个)?({_CAT})', q)
    choice = re.fullmatch(rf'({_NUM})是?(奇数还是偶数|偶数还是奇数|质数还是合数|合数还是质数)', q)
    if m or choice:
        n = _number((m or choice)[1])
        if n is None or n.denominator != 1 or n > 9999 or (positive and not n):
            return None
        n = int(n)
        truth = None if choice else ((m[2] in _classes(n)) != ('不是' in q))
        if m and m[2] == _POS:
            return _math_result(f'{n}是正整数。' if n else '0不是正整数。', truth, subject=n)
        return _math_result(_describe(n), truth, subject=n)
    q = re.sub(r'^(?:是不是|是否)(?=所有|每|全部|任意|任何)', '', q)
    m = _ALL.fullmatch(q)
    if m:
        left, op, right = m.groups()
        # “质数是奇数” without a quantifier is too vague.
        if q == left + op + right and not asked:
            return None
        if not positive and left in (_ODD, _EVEN) and right == _POS:
            return None
        counter = _witnesses(left, right, op != '不是')
        if counter:
            n = counter[0]
            evidence = '该判断不成立。反例：' + _describe(n)
            if _PRIME in _classes(n) and _EVEN in _classes(n) and (_PRIME in q or _COMP in q):
                evidence += '它是唯一的偶质数。' + _EVEN_PROOF
            return _math_result(evidence, False, counterexample=n)
        proof = _EVEN_PROOF if left == _EVENP or right == _EVENP else ''
        return _math_result(f'在正整数中，{left}都{op}{right}。' + proof, True)
    q = re.sub(rf'^({_CAT})(?:中|里|里面|之中)(有没有|是否有|有|存在)({_CAT})$', r'\2\1是\3', q)
    q = re.sub(rf'^(有没有|是否有|有|存在)同时是({_CAT})和({_CAT})的数$', r'\1\2是\3', q)
    m = re.fullmatch(rf'(?:有没有|有|存在|是否有|是否存在)(?:一?个)?({_CAT})(?:也?是({_CAT})的?)?', q)
    if m and (asked or q.startswith(('有没有', '是否'))):
        a, b = m[1], m[2] or m[1]
        found = _witnesses(a, b)
        if found:
            proof = '它是唯一的偶质数。' + _EVEN_PROOF if len(found) == 1 else ''
            return _math_result(f'有，例如{found[0]}。' + _describe(found[0]) + proof, True)
        return _math_result(f'正整数中没有同时是{a}和{b}的数。', False)
    m = re.fullmatch(rf'(最小|唯一)(?:一?个)?的?({_CAT})(?:是|为)?(?:多少|几|什么|哪一?个数?)', q)
    if m:
        if not positive and m[1] == '最小' and m[2] in (_ODD, _EVEN):
            return None  # No minimum among all odd/even integers.
        values = _witnesses(m[2], m[2])
        if m[1] == '唯一' and len(values) > 1:
            return _math_result(f'{m[2]}不止一个。例如{values[0]}和{values[1]}都是{m[2]}。', False)
        proof = _EVEN_PROOF if m[2] == _EVENP else ''
        return _math_result(f'正整数中，{m[1]}的{m[2]}是{values[0]}。' + proof, value=values[0])
    return None


# Units in millimetres, grams, seconds, millilitres, square centimetres.
# No calendar months, regional weights, currencies or other variable scales.
_UNITS = {}
for _dim, _group in enumerate((
    ((1, '毫米 mm'), (10, '厘米 公分 cm'), (100, '分米 dm'), (1000, '米 m'), (1000000, '千米 公里 km')),
    ((Fraction(1, 1000), '毫克 mg'), (1, '克 g'), (1000, '千克 公斤 kg'), (1000000, '吨 t')),
    ((Fraction(1, 1000), '毫秒 ms'), (1, '秒 秒钟 s'), (60, '分钟 分 min'), (3600, '小时 h'),
     (86400, '天 日'), (604800, '周 星期')),
    ((1, '毫升 mL ml 立方厘米 cm3'), (1000, '升 L l 立方分米 dm3'), (1000000, '立方米 m3')),
    ((Fraction(1, 100), '平方毫米 mm2'), (1, '平方厘米 cm2'), (100, '平方分米 dm2'),
     (10000, '平方米 平方公尺 m2'), (100000000, '公顷'), (10000000000, '平方千米 平方公里 km2')),
)):
    for _scale, _aliases in _group:
        for _unit in _aliases.split():
            _UNITS[_unit] = (_dim, _scale, _aliases.split()[0])

_UNIT = '(?:' + '|'.join(sorted(_UNITS, key=len, reverse=True)) + ')'
_RETURN = rf'(?:[0-9]{{1,22}}(?:\.[0-9]{{1,16}})?|{_CN})'
_AMOUNT = rf'({_RETURN})({_UNIT})'
# Prefer a unit name (“千米”) to a textual multiplier (“十个百”).
_REPORTED = re.compile(rf'({_RETURN})(?:({_UNIT})|个?([十百千万亿])({_UNIT})?)?')
_SCALES = {'十': 10, '百': 100, '千': 1000, '万': 10000, '亿': 100000000}
_RATIO = re.compile(
    rf'(?:({_RETURN})|每)({_UNIT})(?:等于|相当于|就是|有|是|为|合|=){_AMOUNT}')
_PRODUCT = re.compile(
    rf'({_DECIMAL})(乘以|乘|×|\*|÷|除以|/)({_DECIMAL})(?:等于|就是|为|=)({_RETURN})'
    rf'(?:个?([十百千万亿])(?!米|克))?')
_HESITATE = re.compile(
    rf'不确定|不太确定|记不清|没把握|拿不准|算错了|可能是|也许是|或许是|大概是|好像是|'
    rf'(?:{_RETURN}(?:{_UNIT})?|对|是|没错|确定)(?:吧|吗|呢)?\?')
# Prefer 千米 over 米 in 一千米 to preserve the requested unit pair.
_CONVERT = re.compile(
    rf'(?:把|将)?({_DECIMAL}|{_CN}?)({_UNIT})(?:换算成|换算为|换成|折合|转成|转为|相当于|等于|是|有|=|合|换算到)?'
    rf'(多少|几)?({_UNIT})(?:是?多少|是?几)?')
_CMP = re.compile(
    rf'({_NUM})({_UNIT})?(不等于|等于|大于等于|小于等于|大于|小于|<=|>=|=|<|>|≤|≥|≠|是)({_NUM})({_UNIT})?')


def _relation(q):
    m = _CMP.fullmatch(q)
    if not m:
        return None
    x, u, op, y, v = m.groups()
    a, b = _number(x), _number(y)
    if a is None or b is None or bool(u) != bool(v):
        return None
    if u:
        if _UNITS[u][0] != _UNITS[v][0]:
            return None
        a *= _UNITS[u][1]
        b *= _UNITS[v][1]
    if op in ('不等于', '≠'):
        truth = a != b
    elif op in ('大于等于', '>=', '≥'):
        truth = a >= b
    elif op in ('小于等于', '<=', '≤'):
        truth = a <= b
    elif op in ('大于', '>'):
        truth = a > b
    elif op in ('小于', '<'):
        truth = a < b
    else:
        truth = a == b
    return truth, x, u, ('>' if a > b else '<' if a < b else '='), y, v


def _conversion(x, u, v, truth=None):
    raw = _number(x)
    dim, scale, name = _UNITS[u]
    other, factor, dest = _UNITS[v]
    if raw is None or dim != other or scale == factor:
        return None
    wanted = raw * scale / factor
    value = _fmt(wanted)
    if value is None:
        return None

    def test(a):
        verdict = _verdict(a)
        if truth is not None and verdict is not None and verdict != truth:
            return False
        if _HESITATE.search(a):
            return False
        a = re.sub(r'(?<=[0-9]),(?=[0-9]{3}(?:[^0-9]|$))', '', a)
        found = False
        # An explanation may cite a correct conversion factor distinct from
        # the requested result. Check it independently before ignoring it.
        ratios = set()
        for m in _RATIO.finditer(a):
            left = _number(m[1]) if m[1] else Fraction(1)
            right = _number(m[3])
            if left is None or right is None:
                return False
            lu, ru = _UNITS[m[2]], _UNITS[m[4]]
            if lu[0] != ru[0] or left * lu[1] != right * ru[1]:
                return False
            if left * lu[1] != raw * scale:
                ratios.update((m.start(), m.start(3)))
        # Verify simple one-step arithmetic in the explanation as well.
        for m in _PRODUCT.finditer(a):
            left, right, result = _number(m[1]), _number(m[3]), _number(m[4])
            if result is None:
                return False
            result *= _SCALES.get(m[5], 1)
            if m[2] in ('/', '除以', '÷'):
                if not right or left / right != result:
                    return False
            elif left * right != result:
                return False
        # Every asserted answer must agree, not just the first magnitude.
        for m in _REPORTED.finditer(a):
            if m.start() in ratios:
                continue
            amount = _number(m[1])
            if amount is None:
                continue
            amount *= _SCALES.get(m[3], 1)
            unit = m[2] or m[4]
            before, after = a[:m.start()], a[m.end():]
            if not unit and not m[3]:
                # Do not construe ordinary operands or prose as final values.
                if not re.search(r'(?:^|[,。!;:=]|等于|相当于|答案|折合|合计|即|为|是|或|得到|得出|算出|不对|并非)$', before):
                    continue
                if not re.match(r'^(?:[哦呀啦呢吧]?[。!,;~…)]|[哦呀啦呢吧]?$)', after):
                    continue
            family, multiple, _ = _UNITS[unit] if unit else (dim, factor, dest)
            same = family == dim and amount * multiple == raw * scale
            negative = before.endswith(('不是', '并非', '不等于', '而非'))
            if same == negative:
                return False
            found |= same and multiple == factor
        return found or (truth is not None and verdict == truth)

    return Result(f'{_fmt(raw)}{name} = {value}{dest}。', test)


def verify(text: str) -> Optional[Result]:
    """Recognize a single closed-form question, instruction or explicit claim."""
    if not isinstance(text, str) or not text.strip() or len(text) > 110:
        return None
    if re.search(r'[0-9０-９]\s+[0-9０-９]|[\r\n]|(?<![mｍ])[²³]|[⁰¹⁴⁵⁶⁷⁸⁹]', text):
        return None
    q = _compact(text)
    asked = q.endswith('?') or bool(re.search('请问|判断|是否|是不是|多少|还是|有没有|几|什么|哪一?个|吗|对不对|对吗', q))
    q = re.sub(r'[?。!]+$', '', q)
    q = re.sub(r'^(?:请问(?:一下)?|为什么|我想知道|我觉得|我认为|我以为|我想问(?:一下)?|我猜|我想确认(?:一下)?)[,:]?', '', q)
    q = re.sub(r'^(?:请你?|帮我|请你?帮我|能不能帮我|麻烦你?)?(?:判断(?:一下)?|算一?下|计算(?:一下)?|换算(?:一下)?)?[,:]?', '', q)
    q = re.sub(r'(?:[,。]?(?:这样说)?(?:对不对|对吗|对吧|是吗|是吧|是否正确|正确吗|成立吗|是不是|没错吧)|[吗呢吧])$', '', q)
    q, positive = re.subn(r'^(?:在)?正整数(?:中|里|范围内|当中),?', '', q)
    if not q or q[0] in ',.':
        return None
    fact = _integer_fact(q, asked, positive)
    if fact:
        return fact
    m = _CONVERT.fullmatch(q)
    if m and (re.search('多少|几', q) or re.search('换算|换成|折合|转成|转为', text)):
        return _conversion(m[1], m[2], m[4])
    rel = _relation(q)
    if not rel:
        return None
    truth, x, u, op, y, v = rel
    if u and _UNITS[u][1] != _UNITS[v][1] and re.search('等于|是|=', q) and not re.search('大于|小于|[<>≤≥]', q):
        return _conversion(x, u, v, truth)

    def check(a):
        verdict = _verdict(a)
        if verdict is not None and verdict != truth:
            return False
        for comp in _CMP.finditer(a):
            result = _relation(comp[0])
            if result and not result[0] and not a[:comp.start()].endswith(('不是', '并非')):
                return False
        return True

    return Result(f'{x}{u or ""} {op} {y}{v or ""}。', check)
