"""One shared CPU decoder. Context ownership belongs to the native SQLite store."""
import re
from collections import OrderedDict
import torch
from tokenizers import Tokenizer, Regex, pre_tokenizers, normalizers, models, decoders
from ggreader import GGReader
from chatmodel import ChatModel
from support import (reaction, observation_rules, scene_rules, mixed_names,
                     requested_sentences, needs_detail, listener_names, new_topic, title_size)

START,END=248045,248046
def tokenizer(meta):
    tokens=meta['tokenizer.ggml.tokens']
    assert [tokens[i] for i in (START,END,248068,248069)]==['<|im_start|>','<|im_end|>','<think>','</think>']
    vocab={v:i for i,v in enumerate(tokens[:248044])}
    merges=[tuple(x.split(' ')) for x in meta['tokenizer.ggml.merges']]
    t=Tokenizer(models.BPE(vocab,merges))
    t.normalizer=normalizers.NFC()
    pat=r"(?i:'s|'t|'re|'ve|'m|'ll|'d)|[^\r\n\p{L}\p{N}]?\p{L}+|\p{N}| ?[^\s\p{L}\p{N}]+[\r\n]*|\s*[\r\n]+|\s+(?!\S)|\s+"
    t.pre_tokenizer=pre_tokenizers.Sequence([pre_tokenizers.Split(Regex(pat),'isolated'),pre_tokenizers.ByteLevel(add_prefix_space=False,use_regex=False)])
    t.decoder=decoders.ByteLevel()
    return t

def clean(s, actor=''):
    s = re.sub(r'(?is)<think>.*?(?:</think>|$)|</?think>?|<\|.*?(?:\|>|$)', '', s)
    s = re.sub(r'(?i)<(?:/?t(?:h(?:i(?:n(?:k)?)?)?)?)?$', '', s)
    s = re.sub(r'(?<!\w)[（(【*](?:轻轻|微微|微笑|脸红|小声|低头|抬头|眨眼|挥手|笑着|点头|叹气|摸摸|摇头|挠头|歪头)[^（）()\n】*]{0,28}(?:[）)】*]|$)', '', s)
    s = re.sub(r'^\s*(?:'+re.escape(actor)+r'|assistant|助手|回答)\s*[：:]\s*','',s,flags=re.I)
    s = re.sub(r'^(?:感谢您的提问[。！，！]?|作为一个?AI(?:语言)?模型[，,])','',s)
    s = re.sub(r'请问还有什么可以帮助您的吗[？?]?','',s)
    return re.sub('([!！?？])\\1+',r'\1',s).strip()

def safe(s, n):
    return str(s).replace('<','＜').replace('>','＞').replace('\x00','').strip()[:n]

def mood(text, answer='', old=''):
    for key,pat in [('comfort','鼓励|不动了|好生气|被放鸽子|没动力|好累|累了|不舒服|难过|不开心|伤心|想哭|哭了|害怕|焦虑|失眠|好烦|失败|没考好|考砸|沮丧|失恋|安慰|想放弃|抱抱|压力大'),
                    ('sleepy','睡觉|晚安|困了|好困'),('shy','你.{0,4}(真棒|可爱|好看|好漂亮|真好|好美)|夸你|喜欢你|脸红|害羞'),
                    ('tease','开玩笑|逗你|捉弄|摸鱼|恶作剧|再戳|调侃|吐槽|你.{0,6}(?:偷吃|偷偷吃|偷喝|偷偷喝)'),('angry','气死|讨厌你|惹我生气'),('sad','委屈|孤单|失望'),
                    ('excited','成功了|考过|通过了|通过.{0,5}(?:考试|面试|考核|答辩)|第一名|满分|太棒|录取'),('happy','开心|好消息|做完|拿到|完成了|好耶|早安|早呀|早上好|恭喜'),
                    ('worried','担心|明天.{0,15}(?:要考|考试)|紧张'),('serious','计算|解释|如何|计划|翻译|翻成|译成|为什么|等于|多少|题目|安排|求解|润色|复习'),
                    ('relaxed','休息|下午茶|散步|放松')]:
        if re.search(pat,text):return key
    if re.search('才没|哼|才不|别笑|打赌',answer):return 'tease'
    if re.search('开心|好呀|真好|哈哈|恭喜',answer):return 'happy'
    if old in ('happy','excited','shy','comfort'):return old
    return 'normal'

def style(emotion):
    return {'happy':'happy','excited':'excited','comfort':'comfort','soft':'soft','shy':'shy',
            'angry':'angry','worried':'soft','sad':'sad','tease':'tease','sleepy':'sleepy',
            'relaxed':'soft'}.get(emotion,'normal')

# Tokenize these two segments separately so every actor can share the
# exact same public prefix. Never include memories or examples in it.
COMMON = ("用中文和一位熟人发消息，直接说想对他说的话。日常简短，学习问题讲清楚。"
          "只聊眼前这个话题，回应他的感受，不写动作、旁白和场景。"
          "彼此不在一处，你只知道他发来的文字。别虚构刚才或昨晚的活动、对方的经历和共同回忆。不清楚就问他。\n")

def character(m, persona):
    levels=(m.get('levels',[])+[.5]*9)[:9]
    high=['活泼','偶尔延伸话题','偏好行动','会留意小事','情感鲜明','可打趣','亲近熟悉','容易犯困','适度主动']
    low=['少言','不追问','沉静','克制','含蓄','不捉弄人','保持距离','精神好','安静陪伴']
    habits='、'.join((high if x>.5 else low)[i] for i,x in enumerate(levels) if abs(x-.5)>.17)
    name=safe(m.get('salutation','绳匠'),20)
    return (f"你是{m['actor']}。{persona}\n"
            + (f"语气：{habits}。" if habits else "")
            + (f"「{name}」只是对方的昵称，偶尔用来称呼对方。" if name else ""))

class Chat:
    def __init__(self, path, mode='balanced'):
        self.mode=mode
        self.cache_limits(False)
        r=GGReader(path)
        self.model=ChatModel(r)
        self.t=tokenizer(r.meta)
        for k in list(r.meta):
            if k.startswith('tokenizer.'): del r.meta[k]
        self.close=[END]+self.enc('\n')
        self.assist=[START]+self.enc('assistant\n')+[248068]+self.enc('\n\n')+[248069]+self.enc('\n\n')
        self.forget()
    def cache_limits(self,limited):
        mode='eco' if limited else self.mode
        self.slots={'eco':1,'balanced':4,'fast':8}.get(mode,1)
        self.recent={'eco':0,'balanced':2,'fast':3}.get(mode,0)
    def forget(self):
        self.prefixes=OrderedDict()
        self.common=None
        self.prefix=None
        self.clear_dialogues()
        self.system=''
    def clear_dialogues(self):
        self.parked=OrderedDict()
        self.owner=self.last=None
        self.reuses=0
        self.model.reset()
        if getattr(self,'prefix',None) is not None:
            self.model.restore(self.prefix)

    def park(self):
        # Transfer ownership instead of copying a potentially long KV cache.
        # A slot is invalidated on any edit, cancellation, or history mismatch.
        if (self.recent and self.owner and self.last and self.model.position<=1600
                and self.reuses<7):
            actor=self.owner[0]
            self.parked[actor]=(self.system,self.owner,self.last,self.reuses,
                                self.model.position,self.model.cache)
            self.parked.move_to_end(actor)
            while len(self.parked)>self.recent:self.parked.popitem(last=False)
        self.model.reset()
        self.owner=self.last=None
        self.system=''
        self.prefix=None
        self.reuses=0

    def enc(self,t):
        return self.t.encode(t).ids

    def name_candidates(self,z,remaining):
        # A Chinese title is measured in characters. One vocabulary token can
        # span multiple characters, or only part of one UTF-8 sequence.
        for k in (64,512):
            vals,index=torch.topk(z,k)
            accept=[n for n,t in enumerate(index.tolist()) if t<248044 and
                    re.fullmatch(r'[一-鿿]{1,%d}'%remaining,self.t.decode([t]))]
            if accept:
                return vals[accept[:20]],index[accept[:20]]
        # After a near-certain punctuation token, even the 512 top tokens
        # might contain no complete Chinese characters. Select from real
        # single-character tokens without forcing a particular word.
        if not hasattr(self,'_han'):
            self._han=torch.tensor([t for t in range(248044) if re.fullmatch('[一-鿿]',self.t.decode([t]))])
        vals,ix=torch.topk(z[self._han],20)
        return vals,self._han[ix]

    def msg(self,role,s):
        return [START]+self.enc(role+'\n'+s)+self.close
    def feed(self,ids,cancel):
        for i in range(0,len(ids),192):
            if cancel():raise InterruptedError()
            result=self.model._block(ids[i:i+192],cancel=cancel)
        return result
    @torch.inference_mode()
    def prime(self,m,persona,cancel):
        prompt=character(m,persona)
        if prompt==self.system and self.prefix is not None:return
        actor=m['actor']
        waiting=self.parked.pop(actor,None)
        if self.owner and self.owner[0]==actor:self.owner=None
        self.park()
        if self.common is None:
            self.feed([START]+self.enc('system\n'+COMMON),cancel)
            self.common=self.model.snapshot()
        entry=self.prefixes.pop(actor,None)
        if entry and entry[0]==prompt:
            prefix=entry[1]
        else:
            self.model.restore(self.common)
            self.feed(self.enc(prompt)+self.close,cancel)
            if cancel():raise InterruptedError()
            prefix=self.model.snapshot()
        self.prefixes[actor]=(prompt,prefix)
        while len(self.prefixes)>self.slots:
            stale,_=self.prefixes.popitem(last=False)
            self.parked.pop(stale,None)
        self.prefix=prefix
        self.system=prompt
        if waiting and waiting[0]==prompt:
            _,self.owner,self.last,self.reuses,self.model.position,self.model.cache=waiting
        else:
            self.model.restore(prefix)

    @torch.inference_mode()
    def reply(self,m,info,partial,cancel):
        self.prime(m,info['persona'],cancel)
        actor=m['actor']
        hist=[(i['role'],safe(i['text'],1024)) for i in m.get('history',[])[-12:] if i['role'] in ('user','assistant')]
        text=safe(m['text'],1200)
        fresh=new_topic(text)
        if fresh:hist=[]
        translate=re.search(r'(?:翻译?[成到为]|译[成为]|用|翻译为?|说成)\s*(英语|英文|中文|汉语)|([英中])[译翻]([英中])|英文怎么说',text)
        target=('中文' if re.search('中文|汉语|英[译翻]中',text) else 'English') if translate else ''
        if target and not re.search('刚才|上句|上面|前面|这句话|刚说|那句',text):
            hist=[]
        detail=bool(target) or needs_detail(text,hist)
        personal=info.get('personal')
        recall=bool(personal or re.search('记得|刚才|上次|前面|我喜欢|我的爱好|我叫什么|我想学做什么',text))
        study=info.get('study')
        exam=bool(study or re.search('(?:明天|后天|下周|快要|马上|就要|准备|这周).{0,18}(?:要考|考试|考(?!虑|察|古|核)[一-龥a-zA-Z])',text))
        # Byte-pair tokens may merge 考 with the first character of a
        # course name. Separate the user's own subject before tokenization.
        course=re.search(r'(?:要考|补考|准备考|明天考|后天考|下周考)(?!试|研|虑|核|察)([一-龥a-zA-Z0-9+]{2,20}?)(?=(?:这门课|这科|[，,。.!！？?、 ]|$))',text) if exam else None
        if exam and not course:
            course=re.search(r'(?:明天|后天|下周|这周|马上|就要)(?:有|是|就有|要参加|参加)?(?:一场|一门|一科)?([一-龥a-zA-Z0-9+]{2,20}?)(?:的)?考试',text)
        casual=not (target or detail or m.get('facts') or m.get('proactive'))
        notes=[]
        if m.get('facts'):notes.append('只根据以下本机记录说明实际结果：'+safe(m['facts'],320))
        if m.get('memories'): notes.append('对方告诉过你：'+safe('；'.join(m['memories']),140))
        if m.get('proactive'):notes.append('这是内部事件，仅主动说一句，不要复述事件或要求回复')
        if m.get('relationship'):notes.append(safe(m['relationship'],38))
        if info['facts']:notes.append('角色资料：'+safe(info['facts'],78))
        if info['examples']:notes.append('表达偏好：'+safe(info['examples'],70))
        if detail:notes.append('按这次问题充分说明，可分点')
        chapter=bool(re.fullmatch(r'(?:重点是|就是|主要是|我想复习|要考|复习|只考)?\s*第?[一二三四五六七八九十百零两\d]{1,6}(?:章|节|单元)[。!！？， ]*',text))
        verified=info.get('verified','')
        card=info.get('card','')
        missing=bool(info.get('missing'))
        objective=bool(missing or card or verified or re.search('所有|都是|一定是|必然|恒等|反例|是否正确',text) and re.search('数|函数|方程|定理|三角|几何|物理|公式|定律',text))
        title=title_size(text) if casual and not (personal or objective) else 0
        intro=not (target or chapter or objective) and bool(re.search('你是谁|说说你自己|你叫什么|你的名字|自我介绍|介绍一下自己',text))
        if target:
            notes=['这是翻译任务。仅输出'+target+'译文，省略称呼、引号和解释。']
        elif chapter:
            # A bare chapter number conveys a scope, never the contents.
            # Only ask for the chapter title. Prior guesses and course names
            # in earlier messages must not leak into this scope clarification.
            hist=[]
            notes=[]
        elif personal:
            hist=[]
            if personal.value:
                notes=['他曾亲口告诉你，'+personal.topic+'是「'+personal.value+'」。只回答这个事实，别补充经过']
            else:
                topic=personal.topic if personal.topic.startswith('想学') else '喜欢的'+personal.topic
                notes=['你不知道他'+topic+'是什么。简短说你还不知道，问他愿不愿意告诉你。只聊对方，不替他猜']
        elif missing:
            hist=[]
            subject='还不能确认和这个人的关系。可以问他指的是谁。' if info.get('missing')=='relation' else '他问的这件事还没法确认。'
            notes=[subject+'用你平常的口气，坦白说不知道。别猜，只说一句短话。'+safe(info.get('unknown',''),40)]
        elif card:
            hist=[]
            notes=['这是我自己的资料：“'+safe(card,100)+'”','用第一人称直接回答，保留原文里的名字、关系和限定条件。只说资料中的事，一句就好。']
        elif verified:
            hist=[]
            notes=['核实结果：'+safe(verified,250),'简短回复，保留结论、反例和限定条件。不引入新数字，不把反例说成他举的。']
        elif objective:
            notes=['独立判断这个命题的真假，不依赖上文。先检查最小的数和边界条件，若错误就给出具体反例，简短解释。']
            hist=[]
        elif intro:
            hist=[]
            notes=['只介绍你自己。你的姓名是'+actor+'，身份是'+safe(info.get('identity',''),78)+'。不用提及对方，勿虚构任何职位或称号。']
        elif re.search('叫我什么|对我的称呼|怎么称呼我|我的名字',text):
            notes.append('你现在称呼对方为'+safe(m.get('salutation','绳匠'),20))
        elif re.search('实时|此刻|窗外|今日新闻|(?:现在|今[天日]|明[天日]).{0,6}(?:天气|气温|下雨)',text):
            notes=['你看不到外界，也不能联网。一句口语说清自己不知道就好。']
        elif re.search(r'我(?:最)?喜欢什么|我喜欢的|我的爱好|我叫什么|我想学做什么',text):
            if not m.get('memories') and not m.get('summary') and not any(role=='user' for role,_ in hist):
                notes=['你还不知道，用自然的口吻请他告诉你。不要猜答案。']
            else:
                notes.append('只用用户亲口说过的事实，没说过就问，不猜测或添加细节')
        elif not m.get('facts') and re.search('删除|发送文件|清空|执行|覆盖|转成|计时|设.{0,5}提醒|打开|添加待办',text):
            notes.append('本轮未执行任何操作，明确说明没有操作，不能说已经办好')
        name=safe(m.get('salutation','绳匠'),20)
        avoid=bool(name and not target and not re.search('叫|称呼|名字|我是谁',text)
                   and any(name in s for role,s in hist[-6:] if role=='assistant'))
        morning=bool(not (target or detail or intro or objective or personal) and
                     re.search('^(早[呀啊安哇上]|早[，！,。]|晚上好|下午好|中午好)',text))
        settled=bool(morning and re.search('睡得?(?:还|真|很|特别|挺|蛮|非常|相当)?(?:好|不错|香|舒服|踏实|舒坦|安稳|饱)',text))
        focus=reaction(text,info,hist) if casual and not (objective or chapter or intro or recall or exam or info['facts']) else None
        exam_note=exam and casual and not (objective or chapter or intro or recall or re.search('[?？]|给我|建议|帮我|怎么|如何|考试内容|考什么|出题|复习范围',text))
        if focus:
            hist=[]
            notes=[safe(focus.instruction,100)]
            if 'typical' in info and focus.scene in ('comfort','perspective','joke','encourage','fatigue') and not requested_sentences(text):
                notes.append('一条短消息，约'+str(info['typical'])+'字')
        elif exam_note:
            hist=[]
            notes=[safe(info.get('exam','问清范围，表达支持'),45)+'。只聊备考，别猜考点或评价科目难易']
        elif casual and not (recall or objective or intro or chapter):
            if morning:
                if settled:
                    notes=['他休息得很好，直接回早安，分享一份轻松的好心情。说一句口语，不编场景，不给建议，不提天气。']
                    cue=info.get('examples') if info.get('custom_style') else info.get('morning')
                    if cue:notes.append('语气：'+safe(cue,46))
                else:notes.append('自然地打招呼，先回答他的问题')
            elif mood(text)=='comfort':notes.append('先接住情绪，允许他停下来。别布置新任务')
            elif mood(text)=='shy':notes.append('只回应夸奖，别拐回旧话题')
            elif re.search('我.{0,10}(?:想|打算|准备)(?:学|去|尝试|做)',text):
                notes.append('这是新打算，接话就好，别编以前发生的事')
        if not (objective or target or detail) and re.search('一句|简短|只说.{1,3}个字',text):
            notes.append('直接用最简短的一句话回复，遵守指定字数')
        if avoid:notes.append('这次直接说内容，省略称呼')
        if title:
            cue=info.get('examples') if info.get('custom_style') else info.get('naming')
            notes=['只给一个名字，严格'+str(title)+'个汉字，不加标点']
            if cue and not re.search('风格|意境|寓意|必须|得有|含有|得带|开头|结尾|别用|不要',text):
                notes.append(safe(cue,40))
        spans=requested_sentences(text) if casual and not (objective or chapter or recall or exam_note or intro) else 0
        if spans:
            if '故事' in text and not re.search('继续|接着|之前|刚才|接上|上面|我们|咱们|你和我|我和你|上一',text):
                hist=[]
                notes=['直接讲故事，主角是故事里的角色，不带入读者，不加称呼，结尾要完整']
            notes.append('只说'+('三' if spans==3 else '两')+'个短句，每句十来个字，用句号分开')
        q=('〔'+'；'.join(notes)+'〕\n' if notes else '')+text
        scene_instruction=focus and (focus.scene in ('joke','perspective','shy','comfort','daily') or
                                     (not spans and focus.scene in ('fatigue','encourage')))
        if focus and not scene_instruction:
            q='对方发来消息：“'+text+'”\n'+'。'.join(notes)
        if study:
            subject=safe(study.subject,28)
            q=('对方要参加「'+subject+'」考试。' if subject else '对方要参加考试。')+'直接问想复习哪部分。'+safe(info.get('exam','问清复习范围'),45)+'。不猜考点和进度。'
        elif course and exam_note:
            subject=course[1]
            marked=text[:course.start(1)]+'「'+subject+'」'+text[course.end(1):]
            q=marked+'\n〔科目名称是「'+subject+'」。'+'。'.join(notes)+'〕'
        if settled and not re.search('[?？]|什么|怎么|想不想|要不要',text):
            q='对方发来好消息：“'+text+'”\n'+'。'.join(notes)
        if missing and not target:
            q='对方问：“'+text+'”\n'+notes[0]
        if card and not target:
            q='对方问我：“'+text+'”\n'+'。'.join(notes)
        if chapter:
            q='对方在复习，消息是：“'+text+'”\n你只知道章节编号。用自己的口吻问对方这一章的标题是什么，简短一句。带上“标题”或“章名”，不要猜内容。'
        side=[]
        if scene_instruction:
            # Keep style directions in the instruction channel. Sending the
            # two as one user message can make a character quote its own
            # cue back to the person as a supposed preference.
            side=self.msg('system',('角色语气。' if focus.scene=='joke' else '')+'。'.join(notes))
            if focus.scene=='perspective':
                ask='心里会怎么想' if '怎么想' in text else '第一件事会做什么'
                q='假如你准时赴约，朋友却没来，你'+ask+'？用第一人称讲自己的应对。'
            else:q=text
        user=side+self.msg('user',q)+self.assist
        # Bound KV size even with pasted code or unusual Unicode.
        if len(user)>1450:raise ValueError('这一段分词后太长，请拆成两条发送。')
        key=(actor,m.get('thread',''),m.get('epoch',0))
        capacity=3072
        limit=240 if detail else 90
        can_reuse=(key==self.owner and len(hist)>=2 and self.last==hist and self.reuses<7
                   and self.model.position+len(user)+limit+8<=capacity)
        self.owner=None
        if not can_reuse:
            self.reuses=0
            self.model.restore(self.prefix)
            summary=self.msg('user','先前用户话题：'+safe(m['summary'],160)) if m.get('summary') and not (fresh or target or chapter or objective or intro or personal or focus or exam_note or (spans and not hist)) else []
            tail=[]
            for role,s in reversed(hist):
                ids=self.msg(role,s)
                if self.model.position+len(tail)+len(summary)+len(ids)+len(user)+limit+8>capacity:break
                tail=ids+tail
            if summary or tail:self.feed(summary+tail,cancel)
        if self.model.position+len(user)+limit+8>capacity:raise ValueError('上下文不足，请缩短输入。')
        project=self.model.project
        # Only objective, history-free cards can propose tokens. They are
        # verified by the full text model in a causal batch. No unverified
        # lookahead is streamed, spoken, or saved as a conversation prefix.
        prompt_size=self.model.position+len(user)
        intro_card=self.slots>1 and card and 'facts:identity' in info.get('sources',()) and not card.startswith('我')
        proposal=self.enc('我是'+card) if intro_card and len(card)<=80 and not hist and not can_reuse and not target else []
        if not 4<=len(proposal)<=32 or len(user)+len(proposal)>192:proposal=[]
        if proposal:
            info['lookahead']=len(proposal)
            block=self.model._block(user+proposal[:-1],cancel=cancel,outputs=len(proposal))
            scores=project(block)
            logits=scores[0]
        else:
            logits=project(self.feed(user,cancel))[0]
        ids=[]
        out=''
        # Keep unsupported sensory claims and imaginary shared history out of
        # streaming chat, before they reach either the UI or speech queue.
        guard=casual and not (verified or re.search('模拟|假设|假如|想象|故事|扮演|写一|仿写|复述|引用',text))
        blocked=['看见你','看到你','看着你','听见你','听到你','我看到','我看见','看你把','看你昨','看你刚','我刚看','盯着屏幕','屏幕前','看屏幕','看到桌','刚才看','看你盯','看你这','看你那','你那本','你那把','从屏幕','我看你','靠在椅','我这边显示','我听见','本机回执','表达偏好'] if guard else []
        if guard and not (card or info['facts']) and '屏幕' not in text:
            blocked+=['摄像头'] if focus and focus.scene=='joke' else ['屏幕','摄像头']
        if guard and not recall:
            blocked+=['昨天我','昨晚我','我昨天','我昨晚','我刚才','我刚去','你昨晚','昨晚没被','上次','你之前','你以前','还记得那','你总是','你每次','昨天你','昨晚你','刚才你','以前我们']
        if guard and not re.search('格式|加粗|符号|代码|星号',text):blocked+=['**','（','【']
        if guard and (focus or morning or exam_note):
            if not re.search('药|医|病|处方|治疗',text):
                blocked+=['药','服用','吃两片','吞下','胶囊','剂量','输液','打针','治疗','处方']
            blocked+=['看你睡','看你累','我看见','看你好','你昨天','你昨','你前天','你总爱','那天晚上','那道题','那本书','那份卷','那张卷','那个公式','那个定理','那条公式','记得你','你刚才','刚才还','你平时','你一向','我就知道你会','那时候','那一天','每次都','你盯','你家','你习惯','你总会','亲眼','监视']
        if guard and (morning or exam_note or personal):
            blocked+=['刚才','刚刚那','刚在','刚从','昨天','昨晚那','刚才那','你那边的','手里的','盯着','发呆']
        if settled and not re.search('梦|鼾|打呼',text):
            blocked+=['提醒你','记得吃','今天要去','训练强度','昨晚的','你昨','我昨','打算去','刚把','刚刚','听见','听到你','你最近','出门记得','我这边','昨夜','醒得','想到昨','我正在','窗台','还好今天','刚醒来','你那边','这几天']
            blocked+=['熬夜','昨天晚上','昨晚那','昨晚是不是','昨晚又','听到这个消息','听到这消息','噩梦','梦里','做梦','打呼','打鼾','昨晚睡得好吗','昨晚睡得怎么样','睡得挺好吧','睡得不错吗','睡得香吗']
        if missing:
            blocked+=list('0123456789')+['去年','昨天','上次','我查','搜索','网上','我记得','肯定是','可能是','应该是','大概是','好像是','从来没','我跟','是我','我的朋友','我们曾','当然认识','资料库']
        if personal:blocked+=['我最喜欢','我的颜色','我的爱好','我喜欢的','我想学','偏好','我心里','你心里有数']
        if personal and personal.value:blocked+=['没听','没问','没说','没有','没提','没打算','不确定','别猜','忘记','不记得','猜猜','不太记得','应该是','好像是','可能是','你问','你是说','是不是']
        if personal and not personal.value:
            blocked+=['猜你','我猜','应该是','肯定是','可能是','一定是','是不是喜欢','大概是','喜欢的是','我记得','你说过','上次','记忆库']
            if personal.topic=='颜色':blocked+=list('红绿蓝黄黑白紫粉青橙灰棕褐靛')+['金色','银色','米色']
        if exam_note:
            blocked+=['头大','硬核','深坑','烧脑','抓狂','打错','写错','漏了','错别字','比如','例如','一定考','重点是','考点是','我会说','最要紧的一章','昨天是不是','很难','真难','这难度','不简单','不好过','不容易','就考','必考','像一只','一只猫','先背','题目是','「','《','“']
        if chapter:
            blocked+=['复习','背诵','记住标题','没有','不存在','没这','没那','刚才','我记得','应该是','讲的是','不可能','你记错','标题是第','标题是《','「','《','“','"','『']
        if guard and '绳' not in text and '绳匠' in name:
            blocked+=['绳子','绳结','绳索','绳头','编绳','绳套']
            if (focus or morning or exam_note) and not re.search('织|绣|线|纺|针',text):
                blocked+=['织','线头','纺纱','毛线','针线','丝线','所有线','每根线','接住你的线','一根线']
        if focus and focus.scene in ('daily','comfort','fatigue','joke'):
            blocked+=['你鞋','鞋带','你是不是又','我听你','你家楼','刚在','你那边的','你现在穿','你身上','你的脚','你还没穿']
        if focus and focus.scene=='comfort' and re.search('鸽子|失约|爽约|没来赴约|没赴约',text):
            blocked+=['我们约','咱俩','咱们约','我本来','只剩我','我等了','我也被','本来还','蹭饭','被期待','我和你约']
        if focus and focus.scene=='perspective':
            # Keep this a first-person account. A roleplay with the listener
            # as the absentee flips the meaning of the preceding turn.
            blocked+=['“','「','‘','您','你','别问','绳匠',*listener_names(name)]
            blocked+=[actor[-1]+'：','对方：','说一个日常','第一人称','对方发来','确认他的位置','定位','学习资料']
            blocked+=['把他堵','把她堵','墙角','打一顿','堵住','绝交','冲过去','教训','揍','报复','威胁','他一定','他肯定','如果是你','上报','按规则','指令','报告情况','汇报','部门','任务','公务','追责','处分']
        if focus and focus.scene in ('comfort','fatigue','encourage'):
            blocked+=['这种时候','这种感觉','心里空落落','都很正常','我完全理解','感同身受','化为动力','你觉得自己不够','你的剑','你的刀','像是被','就像是','茶泡好了']
        if focus and focus.scene=='shy' and name:
            blocked+=[prefix+name for prefix in ('我是','我就是','是你最','是你的','我可是','身为','当你的')]
        if focus and focus.scene=='joke':
            blocked+=['刚喝','刚吃','刚拿','明明是你','是你太','是你先','只剩','少了','还有半','还有一','我碰了','我拿了','顺手拿','我盯','盯着它','你不在','我试过','没发现','我发现','不在原位','那盒','那瓶','我亲眼','你的味道','你杯里','的包装','看到了','躺在','明明在','摆在','那杯是','是热的','是凉的','动也没动','原封不动','没动静','闻到','没少','我检查']
            blocked+=['管不着','关你','管得着','闭嘴','走开','滚开','关我','笨蛋','白痴','懒得理','少管','别烦','偷喝就','偷吃就','你自己','你没喝','你没吃','没喝完','哪有你说','你明明','冰箱里哪','我明明','舌头','甜味','太甜','冰箱里确实','包装','你动过','我听你','听你喝','听你吃']
            blocked+=['刚才','出门','我看','我听到','我发现','冰箱','剩下','剩余','放在','它在','手里','你吃','你刚','份量','你喜','你爱','看见','已经','还在']
        if study:
            blocked+=['连轴转','辛苦了几','这几天','看你','累坏','几天了','时间紧','没定','未定','还没定','不知道吧','不明确','没确定','猜','游戏','已经复习','熬了','复习了几']
            blocked+=['范围是','范围在','考点在','包含','主要考','有哪些题','那几道','那些题','那几个','哪道题','重点放','你已经','你最擅长','昨天学','老师说','我先猜','比如说','会考哪些题','复习重点','好难','太难','天哪','妈呀','我的天','先猜猜','要学'+study.subject]
        # Don't lead by echoing the user's complete message.
        blocked=[x for x in blocked if x and x not in text]
        if guard and len(text.rstrip('。！.？!?'))>=7:blocked.append(text.rstrip('。！.？!?'))
        if not (card or intro or target or info['facts'] or re.search('你叫|你是谁|你的名字|介绍你|你的称呼|你自己|编写|模拟|假设|想象|故事|扮演',text)):
            # In a private chat, don't address the other person by the speaker's alias.
            identity=info.get('identity','')
            aliases=re.findall('(?:叫我|叫她|称我为)([一-龥]{2,4})',identity)
            aliases+=re.findall('(?:^|[，。 ])([一-龥]{2,6})·',identity)
            if name and len(name)>=2 and not name.startswith(('小','老','阿')):
                blocked+=[p+name for p in ('小','老','阿') if p+name not in text]
            blocked+=[a for a in aliases+[actor] if a!=name and a not in text]
            if guard:blocked.extend(mixed_names(actor,name,text))
            blocked+=[a[:2] for a in aliases if len(a)>=3 and a not in name and a[:2] not in text]
        if intro:blocked+=['绳']+([name] if len(name)>1 and name not in actor else [])
        patterns=[re.escape(x) for x in blocked if x]
        if guard and (focus or morning or exam_note):
            patterns.extend(observation_rules(text))
            if actor:patterns.append(r'^'+re.escape(actor[0])+r'[：:]')
            if focus:patterns.extend(scene_rules(text,focus.scene))
        if guard and not (fresh or card or personal or objective or chapter or recall or study or info['facts']) and not re.search('上句|重[复说]|原话|再说|刚才|模仿|再来|引用|重复|怎么说',text):
            # Stop repeating a complete clause from the last two replies.
            # The user's own words and common short greetings remain usable.
            for turn in m.get('history',[])[-4:]:
                if turn.get('role')!='assistant':continue
                segment=r'[一-龥]{5,32}' if focus else r'[一-龥]{7,32}'
                for clause in re.findall(segment,turn.get('text','')[:200]):
                    if clause not in text:patterns.append(re.escape(clause))
                if focus:
                    for phrase in re.findall('慢慢来|抱抱你|我在呢|我陪你|别着急|歇会儿|没关系|辛苦了',turn.get('text','')[:200]):
                        if phrase not in text:patterns.append(phrase)
        if focus and focus.scene in ('encourage','comfort','happy','fatigue') and not re.search(r'[0-9一二三四五六七八九十]章',text):
            patterns.append(r'第[0-9一二三四五六七八九十]+[章节单元]|你.{0,4}(?:推导出|解出|做对|已经完成|已经掌握)')
        if course and exam_note and len(course[1])>=4:
            # Preserve the intact subject. Only exclude a truncated reference.
            subject=course[1]
            patterns.append('(?<!'+re.escape(subject[0])+')'+re.escape(subject[1:]))
            patterns.append(re.escape(subject[:-1])+'(?!'+re.escape(subject[-1])+').')
        forbidden=re.compile('|'.join(patterns)) if patterns else None
        for i in range(limit):
            if cancel():raise InterruptedError()
            z=logits[:END+1].float().clone()
            z[START]=-float('inf')
            need_title=chapter and len(out)<35 and not re.search('标题|章名|目录',out)
            need_line=spans and len(out)<70 and len(re.findall(r'[。！？!?]+',out))<spans
            if i<2 or need_title or need_line:z[248044:]=-float('inf')
            if ids:
                z[ids]-=.24
                if len(ids)>=4:
                    for j in range(len(ids)-3):
                        if ids[j:j+3]==ids[-3:]:z[ids[j+3]]=-float('inf')
            vals,index=self.name_candidates(z,title-len(out)) if title else torch.topk(z,20)
            if forbidden:
                reject=[k for k,token in enumerate(index.tolist())
                        if token<248044 and forbidden.search(self.t.decode(ids[-12:]+[token]))]
                if len(reject)<len(vals):vals[reject]=-float('inf')
            grounded=focus and focus.scene in ('joke','perspective','daily','comfort','shy')
            temp=.94 if title else .36 if objective else .52 if (detail or exam or recall or info['facts']) else .58 if grounded else .68
            probs=torch.softmax(vals/temp,dim=-1)
            probs[(probs.cumsum(0)-probs)>(.95 if title else .88)]=0
            ident=index[torch.multinomial(probs,1)].item()
            if ident>=248044:break
            ids.append(ident)
            s=clean(self.t.decode(ids).rstrip('\ufffd'),actor)
            if avoid and not title:
                hide=name.startswith(s)
                s=re.sub(r'^'+re.escape(name)+r'[，,。！、!:： \n]+','',s)
                if hide:s=''
            if s and s!=out:
                partial(s)
                out=s
            if title and len(out)>=title:break
            # Stop decoding when this draft can no longer pass verification.
            # The service re-checks the sampled text before selecting any card.
            if card and info.get('possible') and not info['possible'](s):break
            if spans:
                if len(re.findall(r'[。！？!?]+',s))>=spans:break
                if len(s)<70:
                    logits=self.model.forward([ident])
                    continue
            if chapter and s.endswith(('？','?')) and re.search('标题|章名|目录',s):break
            if study and s.endswith(('？','?')) and len(s)>5 and study.relevant(s):break
            if focus and focus.scene in ('fatigue','comfort','happy','perspective','shy','daily') and len(s)>=11 and s[-1:] in '。！？!?':break
            if personal and s[-1:] in '。！？!?' and (personal.value in s if personal.value else len(s)>5):break
            if (settled or focus and focus.scene in ('goodnight','encourage','joke')) and len(s)>=6 and s[-1:] in '。！？!?':break
            if chapter and need_title:
                logits=self.model.forward([ident])
                continue
            if casual and not objective and re.search(r'[。!！?？]\s*…+$',s):break
            if guard and not objective and not re.search('解释|多说|讲讲|展开|为什么',text):
                if (recall or re.search('请记住|帮我记住|我最喜欢|记一下',text)) and s[-1:] in '。！!？?' and len(s)>=8:break
            if missing and s[-1:] in '。!！?？' and len(s)>=4:break
            if card and s[-1:] in '。!！' and len(s)>5:break
            if verified and not detail and s[-1:] in '。!！' and any(c.isnumeric() for c in s):break
            if casual and not objective and s[-1:] in '。！？!?' and len(s)>=12 and not re.search('三句|几句|多说|展开|故事|多讲|多写|长一点',text):
                if len(re.findall('[。！？!?]',s))>=2 or re.search('一句|简短',text):break
            if guard and not objective and len(s)>=22 and s[-1:] in '。！？!?～' and not re.search('两句|三句|几句|多说|展开|多讲|多写|长一点',text):break
            if m.get('speak') and not detail and len(s)>=14 and s[-1:] in '。！？!?～' and not re.search('两句|三句|几句|多说|展开|故事|多讲',text):break
            if not detail and ((len(s)>=36 and s[-1:] in '。？！!?…~～') or len(s)>=82):break
            if detail and len(s)>174 and s[-1:] in '。？！!?':break
            if proposal:
                if ident==proposal[i] and i+1<len(proposal):
                    logits=scores[i+1]
                elif i+1==len(proposal):
                    proposal=[]
                    logits=self.model.forward([ident])
                else:
                    # An accepted paraphrase may diverge from the spelling
                    # on file. Discard every unconsumed candidate state.
                    proposal=[]
                    self.model.restore(self.prefix)
                    logits=project(self.feed(user+ids,cancel))[0]
            else:
                logits=self.model.forward([ident])
        if cancel():raise InterruptedError()
        out=re.sub(r'(?<=[。!！?？])\s*…+$','',out)
        if not out:raise ValueError('没生成有效的文字，换句话再试。')
        if not detail and len(out)>54 and out[-1] not in '。？！!?…~～”':
            pos=max(out.rfind(c) for c in '。！？!?；，')
            if pos>21:out=out[:pos].rstrip()+'。'
        reusable=not (fresh or title or target or chapter or objective or intro or personal or focus or exam_note or spans or m.get('proactive'))
        if not reusable or out!=self.t.decode(ids).strip():
            self.last=None
            if proposal:self.model.restore(self.prefix)
            return out,len(ids),prompt_size+len(ids)
        if ident<248044 and len(ids)<limit:self.feed(ids[-1:],cancel)
        self.feed(self.close,cancel)
        self.last=(hist+[('user',text),('assistant',safe(out,1024))])[-12:]
        self.reuses+=1
        self.owner=key
        return out,len(ids),self.model.position
