"""Check short, directly retrieved profile statements before showing or reading them."""
from difflib import SequenceMatcher
from dataclasses import dataclass, field
from typing import Callable
from grounding import Result
import re
import unicodedata

@dataclass(frozen=True)
class Card(Result):
    # A sampled prefix may diverge from the proposed spelling but still
    # contain exactly the supported content once fillers are removed.
    possible: Callable[[str],bool] = field(repr=False)

@dataclass(frozen=True)
class Missing(Result):
    topic: str

def statement(prompt, info):
    # Do not convert an example, a memory or a coincidental match in a creative
    # writing request into a factual answer. Only the selected knowledge card.
    text=info.get('facts','').strip()
    if not text or not any(key.startswith('facts:') for key in info.get('sources',())):return None
    if len(prompt)>85 or re.search('翻译|译成|假设|假如|想象|写一|故事|帮我|模仿|写作|编个|续写|计划|如果|假装|假扮',prompt):return None
    if text[-1] not in '。？！…':text+='。'
    # A local profile can be edited. Do not hard-code actor answers or infer
    # relationship direction from keywords in the question.
    def norm(s):
        return re.sub('[嗯哦啊呀呢啦嘛吧噢哎哇诶哈哟喔嗨呀呐唔]|[^一-龥a-z0-9]','',s.lower())
    record=norm(unicodedata.normalize('NFKC',text))
    # Adding a first-person lead-in is common when a card is a fragment.
    # Other pronouns and preferences carry facts, not conversational padding.
    fillers=set('我是的了就这那和跟也都叫做还可真很挺要说来有个在会们对')
    def core(s):return ''.join(c for c in s if c not in fillers)
    constraint=core(record)
    def possible(s):
        # These wrappers may disappear during final cleaning. Defer judgment.
        if len(s)<5 or re.search(r'[（(【*<]|请问|^(?:感谢|作为|助手|回答|assistant)',s,re.I):return True
        return constraint.startswith(core(norm(unicodedata.normalize('NFKC',s))))
    def test(a):
        if re.search('[?？]|说不准|猜|听说|后来又|似乎|记不清',a):return False
        resp=norm(a)
        if not resp:return False
        if resp.count('我')>max(1,record.count('我')+int(not record.startswith('我'))):return False
        if re.search('^(?:我(?:是|叫)){1,2}我|^我我|^我是叫|^我叫是',resp):return False
        # Preserve numbers, script titles, uncertainty and negative polarity.
        for pattern in (r'[0-9]+|[a-z]+|《[^》]+》',r'不|没|未|无|待核实|并非|不是|只有|从来|一定|可能|也许|大概'):
            if re.findall(pattern,text)!=re.findall(pattern,a):return False
        if resp==record:return True
        # Calling the other person "my master" reverses who taught whom.
        if any(w in record for w in ('师父','弟子','姐姐','妹妹','哥哥','师姐','师兄')):
            if record not in resp:return False
        # Accept modest spoken paraphrases. Reject new details, locations,
        # characters, invented quotes and unrelated continuations.
        changed=SequenceMatcher(None,record,resp,autojunk=False)
        keep=sum(m.size for m in changed.get_matching_blocks())
        if keep<min(4,len(record)) or keep<.68*len(record):return False
        for op,i,j,x,y in changed.get_opcodes():
            if op=='equal':continue
            if any(c not in fillers for c in resp[x:y]+record[i:j]):return False
        return True
    return Card(text,test,possible)

_BIOGRAPHY=re.compile(r'你(?:本人|自己)?的?(?:生日|生辰|生于|出生日期|年龄|身高|体重|血型|星座|出生年份|老家|家乡|故乡)|你(?:今年|到底|现在|已经|究竟)?(?:几岁|多大了|多高|哪年出生|哪天出生|哪一年出生)')
_DATE=re.compile(
    r'(?:你|^|的)(?:过)?(?:生日|生辰)(?:日期|到底|又)?(?:在|是)?(?:哪(?:年|天|日|个|一天)|几(?:号|月|日)|什么时|什么时候|啥时候|多久)|'
    r'你(?:在)?(?:几月|哪天|什么时候|啥时候|哪一天|几号)(?:过)?生日|'
    r'^(?:身高|体重|年龄)(?:有|是)?(?:多少|几)|^(?:哪天|几号|什么时候)过生日')
_ROLE=r'姐姐|妹妹|弟弟|哥哥|师兄|师姐|师弟|师妹|师父|师傅|师徒|徒弟|弟子|同门|同学|同伴|朋友|同事|搭档|队友|亲人|家人|前辈|恋人|邻居|上司|队长'
_BIRTH_YEAR=re.compile(
    r'你(?:还|能|可|有|是否|知道|记得|自己|本人|到底|究竟|的|是|在|出生|生于){0,8}'
    r'(?:(?:哪一?|几几)年(?:生|出生)|(?:出生[于在]?|生于)(?:哪一?|几几)年|出生年份)')
_THIRD_PARTY=re.compile(
    r'你(?:和|跟|与)(.{2,12}?)(?:是什么关系|有何关系|什么关系|的关系|关系如何|是不是(?:'+_ROLE+r')|是(?:'+_ROLE+r'))|'
    r'^(?:请问|那|所以|听说)?([^，,。？?]{2,9}?)(?:是不是|是)你的?(?:'+_ROLE+r')|'
    r'你(?:是不是|是)(.{2,9}?)的(?:'+_ROLE+r')')

def evidence_target(question):
    """Required named participant or explicit date field, independent of ranking.

    A keyword match for a role is insufficient evidence about a named person.
    Birthplace, birthday and birth year are also separate attributes.
    """
    q=re.sub(r'[\s，,。！？!?]', '', question)
    if _BIRTH_YEAR.search(q):
        return re.compile(r'(?:[0-9零〇一二三四五六七八九十]{2,4}年|出生年份|生年不详)')
    pair=_THIRD_PARTY.search(q)
    if pair:
        name=next(v for v in pair.groups() if v)
        if not re.search(r'你|我|谁|什么|哪|大家|自己|绳匠|别人|朋友|对方',name):
            return re.compile(re.escape(name))
    return None

_RELATION=re.compile(
    r'你(?:和|跟|与)(.{1,15}?)(?:有何关系|是什么关系|的关系|什么关系|关系如何|认识吗|认识(?:多久|多少年|几年)|(?:是)?(?:怎么|如何|在哪|什么时候)认识|(?:是不是|是)(?:'+_ROLE+r')(?:吗|么|嘛|呀|啊|呢|$))|'
    r'你(?:是否|真的|还|以前)?认识(.{1,12}?)(?:吗|么|嘛|$)')
_KINSHIP=re.compile(
    r'(?:你(?:是|是不是)(.{2,10})的(?:'+_ROLE+r')|(.{2,10})(?:是|是不是)你的?(?:'+_ROLE+r'))(?:吗|么|嘛|呀|呢|啊)?$|'
    r'你(?:的)?(?:爸(?:爸)?|妈(?:妈)?|父母|家人|'+_ROLE+r')(?:的名字)?(?:叫(?:什么|啥)|是谁|是哪)')
_CAVEAT=re.compile('不清楚|不确定|没法确认|没确认|未确认|没法确定|不能确定|不能确认|不敢确定|不敢说|不知道|不太清楚|不太确定|不太记得|记不准|没把握|不记得|说不准|没印象|没什么印象|没听过|没听说过|不熟悉|没有印象|没有记载|没有记录|没找到|没查到|没有确切|没有明确|没提过|暂时没有|没有相关|无法确认|无法确定|没见过这|哪位|指的是谁|哪一位|是哪一个|哪个人|是谁[呀呢啊]?[?？]|说说看|提醒我一下|给我.{0,5}提示')

def unverified(prompt, info):
    """Abstain on missing biographical evidence, never on arbitrary roleplay."""
    if info.get('facts') or len(prompt)>70 or re.search(
            r'如果|假如|假设|编[一段个]|虚构|设想|假装|扮演|举例|故事|写(?:一|个|段|篇|首)|起名|翻译|翻成|译成|英文|引用|复述|模仿|帮我|你和我|你跟我|你认识我|我生日|我的|我(?:朋友|同学|同事|家人|爸爸|妈妈|哥哥|姐姐|弟弟|妹妹)的|生日快乐|给你过生日|祝你|我叫|你猜|猜猜',prompt):
        return None
    q=re.sub(r'[\s，,。！？!?]','',prompt)
    relation=_RELATION.search(q)
    if relation and (relation[1] or relation[2]) in ('我','自己','我们','大家','绳匠','我俩','你自己'):return None
    if not relation and '我' not in q:
        relative=_KINSHIP.search(q)
        if relative and (relative[1] or relative[2]) not in ('什么','哪个','谁','大家','绳匠','自己'):relation=relative
    personal=bool(_BIOGRAPHY.search(q) or _DATE.search(q) or _BIRTH_YEAR.search(q))
    if not (relation or personal or info.get('unconfirmed')):return None
    if not relation and not re.search('哪|什么|多大|多高|多少|多久|几|谁|啥|名字|吗|[?？]|说说|告诉|介绍',prompt):return None
    # Result.accepts runs before any draft, audio, or history is committed.
    def safe(a):
        if len(a)>54 or not _CAVEAT.search(a):return False
        if re.search('没查到|我查了|我搜了|检索|档案|数据库|资料库|证据表明|我问过|记载显示|我见过|是叫|叫做',a):return False
        if relation and re.search('生日|日期|数字|时间|几月|哪年|年龄|星座|血型',a):return False
        if personal and not relation:
            # The missing detail belongs to the character. Never cast it as a
            # forgotten user memory or imply the listener withheld the answer.
            bio=re.sub(r'\s+','',a)
            if re.search(r'你(?:的|自己的)?(?:生日|生辰|身高|年龄|血型|星座|体重|哪天出生)|你.{0,6}(?:没|未).{0,3}(?:告诉|提过|说过|说清|报过|讲过|给我)|(?:等你|你得|需要你|你能|你先).{0,4}告诉我',bio):return False
        if not relation and re.search('这段关系|人物关系|对方|哪位|那个人',a):return False
        if re.search(r'[\d零〇一二三四五六七八九十百]+(?:年|月|日|号|岁|厘米|米|公斤)|\d|座|血型为|春天|夏天|秋天|冬天|农历|《|之前|合作|我查过|网上|我看过|上次|昨[天晚]|在.{0,10}见过|肯定|大概是|听说是|也许是|应该是|可能是|好像是|印象里',a):
            return False
        if relation and re.search('朋友|同事|同伴|搭档|师父|师姐|兄弟|同门|姐姐|妹妹|家人|委托|同学|一起|战友|队友|恋人|前辈|同一个|不存在|项目|同僚|陌生人|亲戚|邻居|小时候|青梅竹马|不认识|我的|是我|是个',a):return False
        return True
    # Optional in-character clarifications are subject to the same check.
    line=info.get('clarify_relation' if relation else 'clarify_detail')
    if not isinstance(line,str) or not safe(line):
        line='这段关系我还不太确定。' if relation else '这个细节我还没法确认。'
    return Missing(line,safe,'relation' if relation else 'detail')
