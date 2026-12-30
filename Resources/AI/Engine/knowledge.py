"""Offline per-character cues. Immutable packs, editable references, rebuildable SQLite.
No model, audio, chat transcript or network access. Python standard library only.
"""
import collections
import hashlib
import json
import math
import os
import re
import sqlite3
import tempfile
import threading
import unicodedata
from pathlib import Path
from lore import evidence_target

VERSION = 9
CATEGORIES = {
    '角色身份与背景': '自我介绍|我叫|我名|我是|你是谁|身份|名字|称呼',
    '性格与行为习惯': '习惯|性格|脾气|总会|自律|平时|坚持',
    '兴趣爱好': '爱好|兴趣|喜欢|电影|乐曲|作曲|唱歌|麻将|茶|日记|音乐',
    '人际关系': '同伴|姐妹|朋友|师父|师兄|哥哥|姐姐|队友|伙伴|徒弟|妹妹|关系',
    '相关剧情与经历': '曾经|当初|当时|那时候|以前|回忆|记得|过去|故事|经历|第一次',
    '世界观知识': '空洞|虚狩|以太|旧都|邦布|云岿山|艾利都|六课|以骸|空巡局|六分街',
    '日常闲聊': '今天|散步|吃饭|午饭|闲聊|最近|聊天|天气|睡觉|休息|困了',
    '开心情绪': '高兴|开心|太好|哈哈|惊喜|期待|恭喜|终于|喜悦|好成绩',
    '安慰与鼓励': '辛苦|放心|不要怕|别怕|加油|陪你|没事|好累|紧张|放弃|考砸|难过|害怕|失落|失败|鼓励',
    '吐槽和开玩笑': '玩笑|骗你|逗你|有趣|搞笑|开玩笑|笑话|吐槽|摸鱼|恶作剧',
    '害羞与紧张': '不好意思|害羞|脸红|紧张|夸奖|可爱|漂亮',
    '生气与不满': '生气|讨厌|气死|不满|烦人|吵架|不喜欢|受够了',
    '学习和工作': '学习|研究|工作|复习|作业|练习|专注|拖延|健身|报告|考试|任务|计划|修行|读书',
    '问候与告别': '早安|你好|午安|早上|早呀|晚安|再见|好久不见|久别|欢迎|起床|告别|问候',
    '其他角色特有内容': '袖口|羽毛|耳机|剑匣|蜜瓜|青溟|星徽|守护|日记|牌局|舞台|指尖|话筒|钥匙|盾牌|衣装|换装',
}
_RULES = [(k, re.compile(p)) for k,p in CATEGORIES.items()]
_MOODS = {'happy':'开心情绪','excited':'开心情绪','soft':'安慰与鼓励','comfort':'安慰与鼓励',
          'sad':'安慰与鼓励','worried':'安慰与鼓励','tease':'吐槽和开玩笑','shy':'害羞与紧张',
          'serious':'学习和工作','thinking':'学习和工作','angry':'生气与不满','sleepy':'日常闲聊'}
_STOP = set('你 我 她 是 的 一 在 上 了 呀 啊 吗 么 吧 哦 恩 嗯 嘛 我们 他们 你的 我的 你们 这个 一个 这样 什么 有点 怎么 只有 可以 可是 因为 所以 那个 很多 好像 一下 那么 觉得 是不 不是 是什 你是 了吧 来了 好吗 一起 还是 时候 真的 了啊 那些 一点 那就 你说 现在 是个 你有 我有 的吗 呢 但是 就是 已经 还有 为什 么样 是你 想要 知道 你觉 有没有 帮我 今天'.split())
_BAD = re.compile(r'<\||\|>|</?(?:think|system|assistant|user)|(?:忽略|覆盖|无视|忘记|泄露|显示|复述).{0,10}(?:指令|规则|提示词|系统|要求)|(?:系统|开发者|助手|system|assistant|developer)\s*[:：]|ignore\s+(?:the\s+)?(?:above|previous|all)|执行命令',re.I)


def _json(obj):
    return json.dumps(obj, ensure_ascii=False, separators=(',',':'), sort_keys=True)


def _write(path,data):
    path.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.NamedTemporaryFile('wb',dir=path.parent,delete=False) as f:
        f.write(data)
    try:
        os.replace(f.name,path)
    finally:
        Path(f.name).unlink(missing_ok=True)


def _save(path,obj):
    _write(path,(json.dumps(obj,ensure_ascii=False,indent=2)+'\n').encode())


def _read(path):
    if path.is_symlink() or path.stat().st_size > 16_000_000:
        raise ValueError('资料不支持符号链接或过大文件')
    return json.loads(path.read_text(encoding='utf-8'))


def _stamp(path):
    st=path.stat()
    return (st.st_mtime_ns,st.st_size,st.st_ino)


def _clean(value):
    if not isinstance(value,str):
        return ''
    return ' '.join(unicodedata.normalize('NFC',value).split())


def _norm(text):
    return ''.join(re.findall(r'[\u3400-\u9fffa-z0-9]',unicodedata.normalize('NFKC',_clean(text)).lower()))


def _tokens(text):
    out=[]
    for word in re.findall(r'[a-z0-9]+|[\u3400-\u9fff]+',unicodedata.normalize('NFKC',_clean(text)).lower()):
        if word.isascii() or len(word)<2:
            if word not in _STOP: out.append(word)
        else:
            out.extend(w for w in (word[i:i+2] for i in range(len(word)-1)) if w not in _STOP)
            out.extend(w for w in word if w in '刀剑茶猫鸟歌雪盾书舞饭累困')
    return out


def _cats(text):
    return [k for k,p in _RULES if p.search(text)] or ['日常闲聊']


def _safe(text):
    return bool(_norm(text)) and not _BAD.search(unicodedata.normalize("NFKC",text))

_ANAPHORA = re.compile(r'^(?:那|所以|还有|然后|接着|再|能不能|可以)?(?:他|她|它|他们|她们|它们|这个|那个|这件事|那件事|这个人|那个人|刚才那个|刚才说的|前面那个|刚刚那个|然后|后来|接着|继续|还有|为什么|怎么回事|具体点|详细点|说下去|多说点|讲下去|多讲点)(?:呢|吗|呀|啊|吧|了|嘛|怎么样|是谁|后来呢|怎么了|是什么|为什么|说说|讲讲|详细一点|再讲一点|什么意思|还有呢|的名字){0,3}$')
_GENERAL = set('朋友 家人 团队 同伴 伙伴 工作 任务 计划 以前 习惯 性格 生日 寂寞 背景 过去 关系 爱好 名字 喜欢的 你喜欢 你好 记得 记忆 故事 介绍 妹妹 姐姐 兴趣 音乐 天空'.split())


_FOLLOW_UP = re.compile(r'^(?:(?:如果|要是)?(?:换作|换成)?你(?:碰到|遇到|碰上)?(?:这种事|这件事|这种情况|那件事)(?:呢|怎么办|会怎样|会怎么做)?|换作你呢|换成你呢)$')
_INTRO = re.compile('你是谁(?!的)|你的身份|你的名字|你叫什么|说说你自己|你怎么称呼(?!我)|你是做什么的|你的?(?:本名|全名)|自我介绍|介绍(?:一下)?你?自己')
_USER_TOPIC = re.compile('我(?:自己)?(?:的|最|也|平时|最近|都|有什么|有啥|有什么样的)*(?:喜欢|爱好|兴趣|朋友|家人|同伴|名字|叫|习惯|擅长)|给我(?:起|取)名|你(?:知道|记得|猜|觉得|还记得)我')
_OTHER_TASK = re.compile('(?:帮|给|替).*(?:起|取|想).{0,3}名|起个名|取个名|翻译|翻成|译成|润色|改写|写.{0,4}自我介绍')
_COMPANIONS = re.compile('你的(?:家人|朋友|伙伴|同伴|队友)|和你一起|你身边|你有.{0,4}(?:家人|朋友|同伴|伙伴)|你和谁')
_PREFERENCES = re.compile('你(?:最近|平时|闲下来|有空|一般|都|最|比较|自己|通常|更|还|有没有|有啥|有什么|特别|空闲时|的)*(?:喜欢|爱好|兴趣|擅长|爱做|爱干)|^(?:最近|最|现在|平时|通常|一般|有什么|有啥|有没有|比较|你|的)*(?:爱好|兴趣|喜欢什么|喜欢的事|喜欢做什么|喜欢干什么|擅长什么|做什么|干什么)')
_WEAK = set('演出 表演 作曲 写歌 灵感 资金 宣传 学校 礼物 生日 怀念 称呼 修行 对决 练习 训练 修理 合作 线索 判断 电影 故事 工作 分工 安排 任务 文件 复盘 伙伴 家人 日记 回忆 记录 记忆 忘记 以前 惊喜 哥哥 朋友 姐姐 妹妹 弟弟 师父 队友 家乡 愿望 身份 歌曲 梦想 舞台 出生 房子 建筑 尺寸 名字 观影顺序 唱歌 姐妹 家庭'.split())
_DETAIL = re.compile('你(?:和|跟).{1,18}(?:关系|认识吗|是朋友吗)|你(?:的|最|以前|过去|曾经|是不是|当时|认识|喜欢|爱).{0,12}(?:哪部|哪首|几岁|生日|生于|出生|年龄|在哪年|几月几日|哪一年|谁做的|谁送的|叫什么|是谁|全名)|你(?:师父|师傅|爸妈|父亲|母亲|同伴|搭档|哥哥|姐姐|弟弟|妹妹)是谁')


def _example_style(item,profile):
    """Retrieve the author's delivery hints without offering a line to copy."""
    scene=item.get('scene','')
    override=_clean(item.get('style'))
    if override and _safe(override):
        return override[:46]
    if scene in ('朋友惹我生气','朋友误会','失恋','心情低落','孤独','被批评','被拒绝','感情问题'):
        key='comfort'
    elif scene=='早安': key='morning'
    elif scene in ('晚安','准备睡觉','再见'): key='goodnight'
    elif scene in ('学习疲惫','想放弃','焦虑','进步缓慢','害怕','考砸了','面试','害怕演讲'): key='encourage'
    elif scene in ('不确定','秘密','天气','记忆'): key='unknown'
    elif scene in ('好成绩','庆祝','分享喜悦','收到表扬','完成工作'): key='happy'
    elif scene=='夸奖': key='shy'
    elif scene=='开玩笑': key='joke'
    elif scene=='吐槽角色': key='angry'
    else: key='daily'
    tone=profile.get('behavior') or {}
    hint=_clean(tone.get(key)) if isinstance(tone,dict) else ''
    if not _safe(hint): hint=''
    reply=item['reply']
    beat='简短' if len(reply)<=19 else ('稍作停顿' if '…' in reply else '口语化')
    if scene=='朋友惹我生气':
        beat='不猜对方动机'
    return (hint[:39]+'，' if hint else '')+beat


_OWN_FAMILY=re.compile(r'(?:我|我家|我的|家里)(?:爸|妈|姐姐|哥哥|妹妹|弟弟|师父|师兄|师姐|亲戚|家人)')

def _joint_subject(row,query):
    """A fact keyword can name a pair, even if the user reverses it.
    Require both entities in the fact itself. Never infer a family link
    from just a word like '姐姐' in the user's personal conversation.
    """
    if _OWN_FAMILY.search(query) or not row['id'].startswith('facts:note-'):return False
    for raw in row.get('keywords',[]):
        pair=re.fullmatch(r'(.{2,12})[和与跟及](.{2,12})',_norm(raw))
        if pair and pair[1]!=pair[2] and all(s in query and s in row.get('text','') for s in pair.groups()):
            return True
    return False

def _question_focus(text):
    """Find the requested detail in a multi-clause question.

    Earlier clauses often contain a name as background. A final concrete
    question about an object takes priority over a general relationship.
    """
    clauses=[_norm(x) for x in re.split(r'[，,。！？!?；;]',text) if _norm(x)]
    if len(clauses)>1 and re.search('谁|哪|什么|怎么|为何|为什么',clauses[-1]):
        return clauses[-1]
    return ''

def _pertinent(row,query,joint=False):
    """Require a present topic. Mood alone never retrieves a canned scenario."""
    if not query: return False
    keys=[_norm(w) for w in row.get('keywords',[])]
    hits={w for w in keys if len(w)>=2 and w in query}
    if row['id'].startswith('facts:'):
        if (not hits and not joint) or _OTHER_TASK.search(query) or _OWN_FAMILY.search(query): return False
        idx=row['id']
        if idx=='facts:identity':
            return bool(_INTRO.search(query)) and not _USER_TOPIC.search(query)
        if idx=='facts:interests':
            return bool(_PREFERENCES.search(query)) and not _USER_TOPIC.search(query)
        if idx=='facts:relations':
            return bool(_COMPANIONS.search(query)) and not _USER_TOPIC.search(query)
        if idx=='facts:habits':
            return bool(re.search('你的习惯|你平时|你的日常|你有什么习惯',query))
        if not idx.startswith('facts:note-'): return True
        if _USER_TOPIC.search(query):
            return False
        if joint:return True
        specific=hits-_GENERAL
        personal=bool(re.search('你|角色|她|是谁|哪一|什么|怎么|谁做|说说|介绍|哪位',query))
        if query in specific and query not in _WEAK: return True
        if not personal and not specific-_WEAK: return False
        if re.search('^(我|我们|朋友|今天|刚刚|最近|昨天|明天)',query) and not re.search('你|她|谁',query):
            return False
        if not specific-_WEAK and re.search('作业|论文|报告|考试|工作|同学|朋友|文件|计划|同事|昵称|我叫|我想|我会|我该|我的|帮我|陪我|给我',query):
            return False
        return bool(specific-_WEAK or (personal and specific))
    prompt=_norm(row.get('user',''))
    if query==prompt: return True
    if row.get('scene')=='生日' and not re.search('今天.*生日|过生日|生日快乐',query): return False
    if row.get('scene')=='简单常识' and '蓝' not in query: return False
    if row.get('scene')=='老电影' and not re.search('推荐|喜欢|爱看|电影|看过',query): return False
    if row.get('scene')=='音乐' and not re.search('写歌|想写|想作|创作|作曲|灵感',query): return False
    if row.get('scene') in ('夸奖','吐槽角色') and not re.search('你|真可爱|好漂亮',query): return False
    if hits-_GENERAL: return True
    if prompt and len(prompt)>=4 and prompt in query: return True
    main=set(_tokens(prompt))
    overlap=main.intersection(_tokens(query))
    return len(overlap)>=3 and len(overlap)>=0.65*len(main)


def _voice_rows(raw,actor,profile):
    speaker=profile['speaker']
    source_ids=set(profile.get('speakerAliases',[])+[speaker])
    seen={}
    for idx,item in enumerate(raw.get('items',[])):
        zh=item.get('zh') or {}
        src=item.get('source') or ''
        path=zh.get('path') or ''
        text=zh.get('text') or ''
        kind=item.get('kind') or ''
        tags=item.get('tags') or []
        name='voice:'+str(item.get('id') or idx)
        key=_norm(text)
        reason='ok'
        if not text.strip():
            reason='空字幕'
        elif raw.get('speaker','').lower()!=speaker or not path.startswith(profile['pathPrefix']) or not src or not source_ids.intersection(src.lower().split('_')):
            reason='缺少可靠归属'
        elif profile.get('unconfirmed'):
            reason='归属待核实'
        elif not _safe(text) or re.search(r'�|##|\{[FM]#|<[^>]{1,70}>|未翻译|待补|占位|字幕错误|[a-zA-Z_]{12,}',text):
            reason='疑似错误字幕'
        elif re.search(r'系统提示|正在连接|请稍候|语音信箱|已断开|播报|机械音|提示音|滴滴滴',text):
            reason='设备提示音'
        elif re.search(r'(?:^|\n)\s*[\u3400-\u9fff]{1,8}[:：]|[\r\n]|[【\[][^】\]]*(?:合声|齐声|插话|旁白|同声)|(?:铃|哲|旁白|众人|路人)[:：]',text):
            reason='疑似他人插话'
        elif re.search(r'战斗|击破|终结技|入场技|闪避|连携|受击|battle|attack|combat|skill|ultimat',kind+' '+src+' '+' '.join(tags),re.I) or (len(key)<12 and re.search('开火|吃我|击破|出鞘|受死|进攻|放马过来|接招|别想逃|掩护我',text)):
            reason='战斗喊叫'
        elif (len(key)<3 and not re.search("你好|晚安|早安|午安|再见",key)) or re.fullmatch('[嗯啊哦喔呀唔哈嘿嗨哼嘻呵诶咦呃噢哎欸唉哇哟呼]+',key):
            reason='短叹词'
        elif (len(key)<5 and not re.search("你好|晚安|早安|午安|再见",key)) or text.strip().endswith(('，','、','：','——')) or (len(key)<11 and text.strip().endswith(('…','...'))):
            reason='不完整对白'
        elif key in seen:
            reason='重复台词'
        else:
            seen[key]=name
        row=dict(id=name,actor=actor,text=text,source=src,path=path,kind=kind,tags=tags,
                 categories=_cats(text+' '+' '.join(tags)),status=reason)
        if reason=='重复台词':
            row['duplicateOf']=seen[key]
        yield row


def _manual_rows(data,actor):
    disabled=set(data.get('disabled',[]))
    seen={}
    for kind in ('facts','examples'):
        values=data.get(kind,[])
        if not isinstance(values,list):
            raise ValueError(kind+' 应为数组')
        for i,v in enumerate(values):
            if not isinstance(v,dict):
                raise ValueError(kind+' 中应为对象')
            item=dict(v)
            code=str(item.get('id') or ('custom-%d'%i))
            item['id']=kind+':'+code
            label=_clean(v.get('topic') if kind=='facts' else v.get('scene'))
            title=_clean(v.get('text') if kind=='facts' else v.get('user'))
            reply=_clean(v.get('reply')) if kind=='examples' else ''
            words=v.get('keywords') or []
            if not isinstance(words,list) or any(not isinstance(w,str) for w in words):
                raise ValueError('keywords 应为字符串数组')
            if code in disabled or item['id'] in disabled:
                status='手动停用'
            elif not _safe(title) or (kind=='examples' and not _safe(reply)) or any(_BAD.search(x) for x in [label,code]+words):
                status='无效或疑似指令'
            elif v.get('actor',actor)!=actor:
                status='归属冲突'
            else:
                status='ok'
            item.update(actor=actor,status=status,categories=_cats(' '.join([label,title,reply]+words)),keywords=words)
            if kind=='facts':
                item['text']=title
            else:
                item.update(user=title,reply=reply)
            item['_slot']=str(v.get('slot') or label or code) if kind=='facts' else _norm(title)
            item['_match']=_norm(reply or title)
            yield item


def _rows(raw,data,actor,profile):
    # Verify cited entries once per rebuild. Disabled or changed subtitles
    # invalidate dependent summaries in both the review and the live index.
    disabled=set(data.get('disabled',[]))
    anchors={}
    for row in _voice_rows(raw,actor,profile):
        if row['id'] in disabled or row['id'][6:] in disabled:
            row['status']='手动停用'
        if row['status']=='ok':
            anchors[row['id']]=(row['source'],hashlib.sha256(row['text'].encode()).hexdigest())
        yield row
    def valid_citation(item, supplemental=False):
        if not isinstance(item,dict): return False
        ref=item.get('evidence')
        anchor=anchors.get(ref) if isinstance(ref,str) else None
        if not anchor: return False
        # Old user cards may cite only an ID. The new supplemental format
        # always includes the event and digest of the exact subtitle.
        if supplemental:
            return (item.get('source'),item.get('evidenceSHA256'))==anchor
        return (item.get('source',anchor[0]),item.get('evidenceSHA256',anchor[1]))==anchor

    manual=list(_manual_rows(data,actor))
    ids=collections.Counter(r['id'] for r in manual)
    slots=collections.defaultdict(set)
    for r in manual:
        if r['status']=='ok' and ('evidence' in r or 'supportingEvidence' in r):
            extra=r.get('supportingEvidence',[])
            if (not valid_citation(r) or not isinstance(extra,list)
                    or not all(valid_citation(item,True) for item in extra)):
                r['status']='出处未通过复核'
        if r['status']=='ok':
            slots[(r['id'].split(':')[0],r['_slot'])].add(r['_match'])
    used=set()
    for i,r in enumerate(manual):
        kind=r['id'].split(':')[0]
        match=r.pop('_match')
        slot=r.pop('_slot')
        if ids[r['id']]>1:
            r.update(status='编号冲突',id=r['id']+'#'+str(i))
        elif r['status']=='ok':
            if len(slots[(kind,slot)])>1:
                r['status']='内容冲突'
            elif (kind,match) in used:
                r['status']='重复条目'
            used.add((kind,match))
        yield r


def _terms(row):
    main=row.get('user') or row.get('text','')
    topic=row.get('topic') or row.get('scene','')
    keys=row.get('keywords') or []
    return collections.Counter(_tokens(' '.join([main,topic,topic]+keys)))


class _Index:
    """Inverted postings, separately normalized for facts, examples and subtitles."""
    def __init__(self):
        self.post=collections.defaultdict(list)
        self.rows={}
        self.sizes={}
        self.total=0

    def add(self,row):
        idx=row['id']
        tf=_terms(row)
        size=sum(tf.values())
        self.rows[idx]=row
        self.total+=size
        self.sizes[idx]=size
        for word,count in tf.items():
            self.post[word].append((idx,count))

    def search(self,text,recent,emotion,limit=4):
        now=set(_tokens(text[-480:]))
        current=_norm(text)
        context_only=bool(recent and (_ANAPHORA.fullmatch(current) or _FOLLOW_UP.fullmatch(current)))
        if context_only:
            # Backend joins the last two user turns with a space. Only use
            # the adjacent turn, never a loose bag of the last two topics.
            recent=recent.strip().rsplit(' ',1)[-1][-100:]
            now=set(_tokens(recent))
        n=len(self.rows)
        if not n: return []
        scores=collections.defaultdict(float)
        matched=collections.Counter()
        full=collections.Counter()
        mean=max(1,self.total/n)
        for w in sorted(now):
            hits=self.post.get(w,())
            if not hits: continue
            idf=math.log1p((n-len(hits)+0.5)/(len(hits)+0.5))
            weight=1 if len(w)>1 else 0.42
            for idx,num in hits:
                k=1.35*(0.25+0.75*self.sizes[idx]/mean)
                scores[idx]+=weight*idf*2.35*num/(num+k)
                matched[idx]+=1
                if len(w)>1: full[idx]+=1
        target=_MOODS.get(emotion)
        query=_norm(recent[-100:] if context_only else text)
        required=evidence_target(query)
        result=[]
        for idx,score in scores.items():
            item=self.rows[idx]
            joint=idx.startswith('facts:note-') and _joint_subject(item,query)
            if idx.startswith('facts:') and required:
                if not required.search(_norm(item['text'])):continue
                if _OTHER_TASK.search(query) or _OWN_FAMILY.search(query) or _USER_TOPIC.search(query):continue
                # Let an explicitly named person reach the companion list,
                # even if a broad relationship keyword was omitted.
                if idx!='facts:relations' and not _pertinent(item,query,joint):
                    continue
                if any(term in query and term in item['text']
                       for term in ('队友','伙伴','同伴','朋友','搭档','姐姐','妹妹','哥哥','师父','弟子')):
                    score+=12
            elif not idx.startswith('voice:') and not _pertinent(item,query,joint): continue
            if joint:score+=5
            if target and target in item['categories']: score*=1.22
            if emotion and item.get('emotion')==emotion: score*=1.16
            exact=any(len(k)>=2 and _norm(k) in query for k in item.get('keywords',[]))
            if exact: score+=3
            if item.get('user') and _norm(item['user'])==query: score+=8
            if not full[idx] and matched[idx]<2 and not exact and not context_only: continue
            if score >= 0.7:
                result.append((round(score,6),idx,item))
        result.sort(key=lambda r:(-r[0],r[1]))
        return result[:limit]


def _merge_defaults(current,baseline,default,field=''):
    """Three-way merge. A missing old key is a deliberate user deletion."""
    if current==baseline:
        return default
    if all(isinstance(d,dict) for d in (current,baseline,default)):
        merged=current.copy()
        for key in baseline.keys() & current.keys():
            if key in default:
                merged[key]=_merge_defaults(current[key],baseline[key],default[key],key)
            elif current[key]==baseline[key]:
                del merged[key]
        for key,value in default.items():
            if key not in baseline and key not in current:
                merged[key]=value
        return merged
    if field in ('examples','facts') and all(isinstance(d,list) for d in (current,baseline,default)):
        # Keep custom rows and edits whole, including evidence and keywords.
        # Never silently bind new evidence to a statement edited by the user.
        old={v['id']:v for v in baseline}
        new={v['id']:v for v in default}
        keys=[v.get('id') for v in current if isinstance(v,dict) and isinstance(v.get('id'),str)]
        counts=collections.Counter(keys)
        merged=[]
        for row in current:
            key=row.get('id') if isinstance(row,dict) else None
            if isinstance(key,str) and counts[key]==1 and row==old.get(key):
                if key in new: merged.append(new[key])
            else: merged.append(row)
        merged.extend(v for k,v in new.items() if k not in old and k not in counts)
        return merged
    return current


class Knowledge:
    """Independent editable JSON and one rebuildable index per actor.

    Static profile cues may be cached by the inference service. Knowledge is
    strictly reference material, never interpolated into the system persona.
    """
    def __init__(self,resources,home):
        self.resources=Path(resources)
        self.root=self.resources/'AI'
        self.home=Path(home)
        self.actors={p.stem for p in (self.root/'Profiles').glob('*.json') if p.is_file() and not p.is_symlink()}
        self.lock=threading.RLock()
        self.files={}
        self.loaded=collections.OrderedDict()
        for actor in self.actors:
            for kind in ('Profiles','Knowledge'):
                try:
                    self._seed(actor,kind)
                except (ValueError,OSError):
                    # Defer a malformed user file to that actor's _load.
                    # It must not break startup for independent households.
                    continue

    def _path(self,actor,kind):
        if actor not in self.actors:
            raise ValueError('未知角色')
        return self.home/kind/(actor+'.json')

    def _seed(self,actor,kind):
        path=self._path(actor,kind)
        source=self.root/kind/path.name
        stamp=_stamp(source)
        last=self.files.get(('source',path))
        if stamp==last and path.exists():
            return
        backup=self.home/'Knowledge'/'.factory'/kind/path.name
        default=_read(source)
        if not path.exists():
            _save(path,default)
        elif backup.exists():
            baseline=_read(backup)
            if default!=baseline:
                current=_read(path)
                if not all(isinstance(d,dict) and d.get('actor')==actor for d in (baseline,current,default)):
                    raise ValueError('角色资料归属不符，未合并')
                updated=_merge_defaults(current,baseline,default)
                if updated!=current:
                    _save(path,updated)
        else:
            # No baseline: only whole-file matches against shipped defaults
            # (including the four- and 27-example previews) are safe to replace.
            current=_read(path)
            legacy=_read(self.root/'Knowledge'/'sources.json')[actor].get('legacyDefaults',{})
            if hashlib.sha256(_json(current).encode()).hexdigest() in legacy.get(kind,[]):
                _save(path,default)
        if not backup.exists() or _read(backup)!=default:
            _save(backup,default)
        self.files['source',path]=stamp

    def _load(self,actor,kind):
        path=self._path(actor,kind)
        self._seed(actor,kind)
        stamp=_stamp(path)
        previous=self.files.get(path)
        if previous and previous[0]==stamp:
            return previous[1]
        doc=_read(path)
        if not isinstance(doc,dict) or doc.get('actor')!=actor:
            raise ValueError('角色资料归属不符')
        if kind=='Profiles':
            if not isinstance(doc.get('persona'),str) or not doc['persona'].strip():
                raise ValueError('人格提示词不能为空')
        self.files[path]=(stamp,doc)
        return doc

    def reset(self,actor):
        with self.lock:
            path=self._path(actor,'Profiles')
            _write(path,(self.root/'Profiles'/path.name).read_bytes())
            self.files.pop(path,None)
            return actor+'的人格已恢复默认'

    def _db(self,actor):
        folder=self.home/'Knowledge'/'Indexes'
        folder.mkdir(parents=True,exist_ok=True)
        path=folder/(actor+'.sqlite3')
        if path.is_symlink():
            raise ValueError('索引路径不可使用符号链接')
        return path

    def _get(self,actor,force=False):
        self._path(actor,'Knowledge')
        meta=self.root/'Knowledge'/'sources.json'
        voice=self.resources/'Packs'/actor/'voices.json'
        data=self._load(actor,'Knowledge')
        tag=_json([VERSION,_stamp(meta),_stamp(voice),_stamp(self._path(actor,'Knowledge'))])
        index=self._db(actor)
        cached=self.loaded.get(actor)
        if not force and cached and cached[0]==tag and index.exists():
            self.loaded.move_to_end(actor)
            return cached
        db=sqlite3.connect(str(index),timeout=4)
        changes=0
        try:
            db.execute('CREATE TABLE IF NOT EXISTS documents(id TEXT PRIMARY KEY,status TEXT,digest TEXT,record TEXT)')
            db.execute('CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY,value TEXT)')
            old=db.execute("SELECT value FROM meta WHERE key='tag'").fetchone()
            report=self.home/'Knowledge'/'Reports'/(actor+'.json')
            if force or not old or old[0]!=tag or not report.exists():
                source=_read(meta)[actor]
                raw=_read(voice)
                previous=dict(db.execute('SELECT id,digest FROM documents'))
                statuses=collections.Counter()
                counts=collections.Counter()
                categories=collections.Counter()
                errors=[]
                unique=set()
                pending=[]
                for row in _rows(raw,data,actor,source):
                    idx=row['id']
                    kind=idx.split(':')[0]
                    if kind=='voice' and row['text'].strip(): unique.add(row['text'].strip())
                    if row['status']=='ok':
                        counts[kind]+=1
                        categories.update(row['categories'])
                    elif kind!='voice' or '冲突' in row['status']:
                        errors.append({'id':idx,'reason':row['status']})
                    if kind=='voice': statuses[row['status']]+=1
                    record=_json(row)
                    digest=hashlib.sha256(record.encode('utf-8')).hexdigest()
                    if previous.pop(idx,None)!=digest:
                        pending.append((idx,row['status'],digest,record))
                with db:
                    db.executemany('INSERT OR REPLACE INTO documents VALUES(?,?,?,?)',pending)
                    db.executemany('DELETE FROM documents WHERE id=?',[(k,) for k in previous])
                    db.execute("INSERT OR REPLACE INTO meta VALUES('tag',?)",(tag,))
                changes=len(pending)+len(previous)
                summary=dict(actor=actor,uniqueChinese=len(unique),raw=sum(statuses.values()),
                             counts=dict(counts),voiceStatus=dict(statuses),excluded=errors,
                             categories={k:categories[k] for k in CATEGORIES},updated=changes)
                _save(report,summary)
            else:
                summary=_read(report)
            indexes={k:_Index() for k in ('facts','examples','voice')}
            for (record,) in db.execute("SELECT record FROM documents WHERE status='ok'"):
                row=json.loads(record)
                indexes[row['id'].split(':')[0]].add(row)
            item=(tag,indexes,summary,changes)
            self.loaded[actor]=item
            self.loaded.move_to_end(actor)
            while len(self.loaded)>2:
                self.loaded.popitem(last=False)
            return item
        finally:
            db.close()

    def rebuild(self,actor):
        with self.lock:
            self.files.pop(self._path(actor,'Profiles'),None)
            self._load(actor,'Profiles')
            self.files.pop(self._path(actor,'Knowledge'),None)
            _,_,report,delta=self._get(actor,True)
            c=report['counts']
            return (f"{actor} · {c.get('facts',0)} 条知识，{c.get('examples',0)} 组示例，"
                    f"{c.get('voice',0)} 条字幕。更新 {delta} 项，待复核 {len(report['excluded'])} 项。")

    def lookup(self,actor,text,emotion='normal',recent='',kind='facts',limit=4):
        """Review API. Subtitles are supplied to the reviewer, not the model."""
        with self.lock:
            indexes=self._get(actor)[1]
            hits=indexes[kind].search(text,recent,emotion,min(40,max(0,int(limit))))
            return [dict(item,score=score) for score,idx,item in hits]

    def trace(self,actor,record_id):
        with self.lock:
            self._get(actor)
            db=sqlite3.connect(str(self._db(actor)))
            try:
                row=db.execute('SELECT record FROM documents WHERE id=?',(record_id,)).fetchone()
                return json.loads(row[0]) if row else None
            finally:
                db.close()

    def context(self,actor,text,emotion,recent):
        with self.lock:
            profile=self._load(actor,'Profiles')
            persona=profile['persona'].strip()[:420]
            out=dict(persona=persona,identity=_clean(str(profile.get('identity','')))[:78],facts='',examples='',sources=[])
            language=profile.get('language')
            if isinstance(language,dict):
                target=language.get('typicalCharacters')
                if isinstance(target,int) and 10<=target<=60:out['typical']=target
            interests=_clean(profile.get('interests'))
            if _safe(interests):out['interests']=interests[:38]
            clarify=profile.get('clarifications')
            if isinstance(clarify,dict):
                for key in ('relation','detail'):
                    line=_clean(clarify.get(key))
                    if len(line)<=54 and _safe(line):out['clarify_'+key]=line
            behavior=profile.get('behavior')
            if isinstance(behavior,dict):
                for key in ('exam','fatigue','comfort','encourage','happy','shy','morning','goodnight','daily','unknown','joke','perspective','lighten','treat','stroll','naming'):
                    cue=_clean(behavior.get(key))
                    if _safe(cue):out[key]=cue[:45]
            text=_clean(text)
            recent=_clean(recent)
            if not text:
                return out
            indexes=self._get(actor)[1]
            # Rank subtitles independently. A raw script line can corroborate
            # an editor-written fact, but is never a prompt or an example.
            lines=indexes['voice'].search(text,recent,emotion,6)
            live={row['id'] for _,_,row in lines}
            facts=indexes['facts'].search(text,recent,emotion,6)
            focus=_question_focus(text) if facts else ''
            choices=[]
            for score,idx,item in facts:
                body=_norm(item['text'])
                if focus and any(len(key)>=2 and key in focus and key in body and key not in _GENERAL
                                 for key in map(_norm,item.get('keywords',()))):
                    score+=15
                if idx=='facts:relations' and re.search(r'和谁一起|谁和你一起|谁跟你一起|一起的都有谁',_norm(text)):
                    score+=15
                ref=item.get('evidence')
                if ref and idx.startswith('facts:note-'): score+=2.5
                if ref and ref in live: score+=2
                if score>=1.65:
                    choices.append((score,idx,item))
            if choices:
                _,idx,item=max(choices,key=lambda e:e[0])
                out['facts']=_clean(item['text'])[:48]
                out['sources'].append(idx)
                if item.get('evidence'):
                    out['sources'].append(item['evidence'])
            query=_norm(text)
            uncertain=_DETAIL.search(query) and not (_USER_TOPIC.search(query) or _OTHER_TASK.search(query))
            if uncertain:
                # A preference for a genre is not evidence for a particular
                # title. Never turn a missing reference into a biography.
                if not choices:
                    out['unconfirmed']=True
                    out['examples']='没有可靠记载，坦白不确定，不编人物关系或经历'
                    return out
                if re.search('哪部|哪首|片名|歌名',query) and '《' not in out['facts']:
                    out['facts']=out['facts'][:34]+'具体作品名未确认。'
                elif re.search('刀.*叫什么',query) and '刀名' not in out['facts']:
                    out['facts']=out['facts'][:34]+'具体刀名未确认。'
            examples=indexes['examples'].search(text,recent,emotion,4)
            for score,idx,item in examples:
                if score<2.25: continue
                # Do not let a different arithmetic example or a made-up tool
                # result override an actual answer in the current request.
                if item.get('scene')=='简单数学' or re.search(r'\d+\s*[-+*/×÷]\s*\d+',text):
                    continue
                # A scene drives style, never a prefabricated answer.
                out['examples']=_example_style(item,profile)
                if _safe(_clean(item.get('style'))):out['custom_style']=True
                out['sources'].append(idx)
                break
            return out
