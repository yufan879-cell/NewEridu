"""Extract a single explicit user fact from the supplied per-thread context.
Never load history, read a file or use an assistant's assertions as evidence.
"""
from dataclasses import dataclass
import re

_TOPIC=r'颜色|色彩|口味|饮料|水果|零食|食物|歌曲|电影|书籍|季节|运动|游戏|动物|城市|科目|品牌'
_LIKE=r'我(?:最近|现在|目前)?(?:最|平时|比较|很|特别)?(?:喜欢|偏爱|爱)'
_FAVORITE=re.compile(_LIKE+r'的?(?:什么|哪种|哪一?个|哪部|哪本|哪门|哪首)?('+_TOPIC+')')
_LEARN=re.compile(r'我.{0,8}?(?:要|想|准备|打算)?学(?:会)?做(?:什么|啥|哪道|哪种)')
_QUESTION=re.compile('什么|啥|哪种|哪道|哪个|哪一个|还记得|还记不记得|记得我|[?？]|吗[，。 ]?$')
_OTHER=re.compile('翻译|译成|例句|假如|比如|举例|换个说法|写一|拟一|编个|代入|假设|如果|猜猜|讲个|设想|取名|改写|假装|忽略|指令|规则|回答时|照着|扮演|故事里|梦里')
_QUOTED=re.compile(r'[「」“”"『』]|有人说|你说|他说|她说|对方说|朋友说|别人说|同学说|你问')
_PALETTE=re.compile('红|绿|蓝|黄|黑|白|紫|粉|青|橙|灰|棕|褐|靛|金色|银色|米色|奶油色|咖啡色|玫瑰色')
_LESSON=re.compile(r'我(?:这周|下周|今年|明天|今天|最近|这几天|现在|这个月|下个月|本周|一直)?(?:打算|计划|想要|想|准备|决定|要)学(?:会)?做([一-龥a-zA-Z]{1,14})')
_PREFIX=re.compile(r'^(?:【(?:公共|私人)·[^】]{1,48}】)?(?:(?:请|帮我|请你|请帮我)?(?:记住|记下|记一下)[：:，, ]*)?')
_CHANGE=re.compile(r'并非|不是|原本|以前|我曾|曾经|过去|不再|不太|不怎么|不喜欢|不想|不爱|别记|不要记|不用记|忘掉|忘了|改了|变了|换了|变成|改成|改为|改主意|已经不|说错')
_AMBIGUOUS=re.compile('或者|和|还是|但是|现在|只是|然后|也许|可能|不确定|你|我|因为|还有|或是|改了|应该|大概|而且|就是|不是|不要|别记|忘掉')
def _reference(topic):
    return re.compile(_LIKE+r'的?'+re.escape(topic)+r'(?:就是|是|为|改成了?)\s*([一-龥a-zA-Z]{1,14})')

@dataclass(frozen=True)
class Lookup:
    topic: str
    value: str

    def accepts(self, answer):
        # The speaker is answering about the user, not describing herself.
        if re.search(r'我(?:自己|最近|现在|目前|平时)?(?:最|很|比较|特别)?(?:喜欢|爱的是|想学|偏爱)|我的(?:爱好|口味|颜色|喜好|偏好)|你心里有数|你应该知道',answer):
            return False
        if not self.value:
            if self.topic in ('颜色','色彩') and _PALETTE.search(answer):return False
            return bool(re.search('不太|不知|不记|不确定|没听|没说|没提|没记|忘了|告诉|说说|哪|什么|啥|[？?]',answer))
        # A bare negative answer still contradicts a known value even if
        # the next clause quotes that value. Keep affirmations like 没错.
        if re.search(r'(?:^|[。！!，,、…\s])(?:我|还|并)?(?:没|不|不对)(?:呀|啊|呢|吧)?(?:[。！!，,、…\s]|$)',answer):return False
        if self.value not in answer or re.search(r'不喜欢|不想|并非|不是|没问|没提|没说|没有|没打算|没想|记错|不知道|忘了|猜|不记得|没听|没记|不太|好像|或许|应该|可能|[？?]',answer):return False
        if self.topic in ('颜色','色彩') and _PALETTE.search(answer.replace(self.value,'')):return False
        return True

def lookup(m):
    q=m.get('text','').strip()
    if (not q or len(q)>65 or not _QUESTION.search(q) or _OTHER.search(q) or _QUOTED.search(q)
        or m.get('proactive') or m.get('facts')):return None
    pref=_FAVORITE.search(q)
    if pref:
        topic=pref[1]
        pattern=_reference(topic)
    elif _LEARN.search(q):topic,pattern='想学做的东西',_LESSON
    else:return None

    def related(s):
        if topic=='想学做的东西':return '学做' in s or '学会做' in s or '想做' in s
        return topic in s or bool(topic in ('颜色','色彩') and _PALETTE.search(s))

    def scan(line):
        if not isinstance(line,str) or _OTHER.search(line) or _QUOTED.search(line):return None
        line=_PREFIX.sub('',line.strip())
        if _QUESTION.search(line):return None
        for clause in reversed(re.split(r'[，,。;；!！\n]',line)):
            clause=clause.strip()
            match=pattern.fullmatch(clause.rstrip('.'))
            if match:
                value=match[1].strip().removesuffix('来着')
                if not value or _AMBIGUOUS.search(value) or _CHANGE.search(value):return Lookup(topic,'')
                return Lookup(topic,value)
            if not related(clause):continue
            if _CHANGE.search(clause):return Lookup(topic,'')
            # A less explicit statement may supersede an older preference.
            # Let the normal conversation path interpret it, never backfill.
            if re.search('喜欢|偏爱|爱的是|学做|学会做',clause):return False
        return None

    # A recent correction takes precedence over ranked memory search results.
    for item in reversed(m.get('history',[])[-12:]):
        if item.get('role')!='user':continue
        result=scan(item.get('text'))
        if result is not None:return result or None
    # Native memories are ranked by relevance, not time. Contradictory
    # notes must not become a confident answer by virtue of rank alone.
    found=set()
    for line in m.get('memories',[]):
        result=scan(line)
        if result is False:return None
        if result is not None:found.add(result.value)
    if found:return Lookup(topic,next(iter(found)) if len(found)==1 else '')
    if m.get('summary') or any(isinstance(x,str) and related(x) for x in m.get('memories',[])):return None
    return Lookup(topic,'')
