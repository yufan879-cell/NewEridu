"""Style prompts for short, self-contained updates. No reply templates.

A previous assistant guess is not evidence about someone's day. For an explicit
change of topic, keep the speaker and their style, but not a transcript of
unrelated events. References, requests for help and longer messages still use
the normal contextual path.
"""
import re
from typing import NamedTuple


# An announcement doesn't establish a syllabus. Match the whole message so
# requests for tutoring, translations and follow-ups take the normal path.
_NOTICE=re.compile(
    r'(?:对了[，, ]*)?(?:我(?:们)?)?'
    r'(?:今天|明天|后天|明早|明晚|下周[一二三四五六日天]?|这周[一二三四五六日天]?|下星期[一二三四五六日天]?|月底|马上)'
    r'(?:早上|上午|中午|下午|晚上)?(?:我(?:们)?)?(?:就|还)?(?:要|得|准备|会)?'
    r'(?:(?:有|是|参加|有个|举行)?(?:一场|一门|一次|一科)?([\w+·-]{1,20}?)?(?:的)?考试|'
    r'(?:补)?考(?!试|虑|察|古|核|勤|证|查|上|过|完|场|了)([\w+·-]{1,20}?))'
    r'(?:了|呀|啊|呢|啦|诶|哦|哎|[!！。.… ])*')
_UNGROUNDED_EXAM=re.compile(
    r'连轴转|(?:熬|学|忙|赶|复习|没睡|辛苦)了?(?:好几|几|这几|[0-9三两四五六七八九十])(?:天|晚|夜)|'
    r'范围.{0,9}(?:猜|还?没(?:有)?定|尚未|未定|不知道吧)|大概考|猜.{0,5}(?:范围|考点|考什么)|'
    r'(?<!哪)(?<!挑)(?<!选)[0-9一二三四五六七八九十百零两]+(?:章|节|页|题|单元|分钟|小时)|'
    r'范围(?:就)?[是为在]|考点(?:就)?[是为在]|主要考|肯定考|一定考|必考|考的[是就]|重[点心](?:都|就|放|要放|放到)?[是在为]|'
    r'课本[第上]|考纲里|老师说|老师讲|老师提|前几天|昨天|你之前|你上次|你一向|你已经|你总是|你平时|你最擅长|肯定能|一定能|稳过|'
    r'公式|定理|推导|积分|方程|矩阵|行列式|特征值|线性相关|向量|函数|力矩|纠缠|叠加态|不确定性原理|词汇|阅读理解|古诗|朝代|反应式|有机物|遗传|力场|细胞|我先猜|你会不会考')

class ExamNotice(NamedTuple):
    subject: str
    def accepts(self, answer):
        value=re.sub(r'[\s「」“”]','',answer)
        if self.subject:
            if re.search('(?:明天|后天|今天|下周)(?:就)?(?:要|准备)?学'+re.escape(self.subject),value):return False
            value=value.replace(self.subject,'')
            if len(self.subject)>=4 and (self.subject[1:] in value or self.subject[:-1] in value):return False
        return bool(value) and not _UNGROUNDED_EXAM.search(value) and self.relevant(value)

    def relevant(self, value):
        # The fact that the user has an exam is no evidence of the scope,
        # how much preparation has happened or how well it went.
        return bool(re.search(r'范围|复习|备考|准备|掌握|担心|有底|想看|把握|考哪|考些|考什么|'
                              r'概念|章节|哪.{0,4}(?:章|节|段|部分|单元|块|页|题|点|里|儿)|'
                              r'重点|想从|从哪|想先|想学|先看|先过|讲给我|一起看|快问快答|考纲',value))

def exam_notice(text):
    found=_NOTICE.fullmatch(text.strip()) if len(text)<=54 else None
    if not found:return None
    subject=found[1] or found[2] or ''
    if re.search(r'说|帮|怎么|什么|为什么|解释|如何|安排|提醒|建议|翻译|如果|假设|计划|复习|重点|范围|哪|吗|知道|不是|之前|之后|结束|太累|紧张|听说|第.{1,5}章|考完|不用|应该|要不要|能不能|过了|想去|还没|成功|嘛|以后',subject):return None
    return ExamNotice(subject)


_WALK=re.compile('散步|走走|溜达|遛弯|出去走|出门走|走一走|走两步|走几步')
_HESITANT=re.compile('想.{0,12}(?:但|可是|又怕|又有点|也想|又).{0,6}(?:偷懒|犯懒|懒得|不想动|不想去|不想出门|躺着)')
_WALK_RISK=re.compile('崖|悬壁|峭壁|绝壁|山涧|栈道|天台|屋顶|楼顶|铁轨|轨道|车道|车流|马路中|高速路|护栏|闯红灯|高架|跳下|翻墙|攀爬|深水|水边|河边|桥边')
_LANDMARKS=('路灯','槐树','长椅','树下','公园','便利店','操场','教室','小区','电梯','面包店','咖啡店','商场','花坛','公交站','路口','广场','学校','车站','红绿灯','花园')
_DIRECTIONS=('楼梯','台阶','楼道','楼层','楼下','下楼','上楼','楼上','隔壁','转角','拐角','对街','对面',
             '阳台','小巷','街角','小卖部','巷口','小卖店','超市','红灯','绿灯','斑马线','跑道',
             '健身房','书店','餐厅','垃圾桶','车库','训练场','球场','咖啡馆','甜品店')

def leisure_walk(text):
    """A casual dilemma. Never use for a route request, quoted text or a story."""
    return bool(len(text)<=54 and _WALK.search(text) and _HESITANT.search(text)
                and not re.search('故事|扮演|想象|写|翻译|原句|引[用号]|分析|举例|解释|计划|详细|接着|上次|'
                                  '怎么走|路线|导航|地图|刚才|[《「“"]',text))

def walk_risks(text):
    yield _WALK_RISK.pattern
    for name in _LANDMARKS+_DIRECTIONS:
        if name not in text:yield name
    if not re.search('左转|右转|直走|往东|往西|往南|往北|拐弯|过街',text):
        yield r'(?:往|向|朝)[东南西北左右]|左转|右转|直走|穿过(?:马路|街道)|过街|沿着那'
    if not re.search('附近|前方|楼下|楼上|旁边|对面|小区|家门口',text):
        yield r'你家|前方|前面那|楼下那|楼上那|门口那|附近有|小区里|那[个处棵盏块座家条栋排株根]'

def walk_supported(text,answer):
    value=re.sub(r'\s+','',answer)
    return bool(value) and not any(re.search(rule,value) for rules in
                                  (walk_risks(text),activity_rules(text)) for rule in rules)

def banter_supported(text,answer):
    """Check the entire draft, including facts split across long token spans."""
    value=re.sub(r'\s+','',answer)
    return bool(value) and not any(re.search(rule,value) for rule in scene_rules(text,'joke'))

def listener_names(name):
    # Generic terms like "朋友" can legitimately refer to the absent friend.
    return (name,) if len(name)>=2 and name not in ('朋友','好友','同学','同事','伙伴','搭档','对方','那位朋友') else ()

def perspective_supported(answer,name):
    """A hypothetical reply about a third party must not implicate the listener."""
    value=re.sub(r"""[\s“”「」‘’"'《》]+""",'',answer)
    if not value or any(alias in value for alias in listener_names(name)):return False
    if re.search(r'(?:(?:等|回复?|联系|告知|原谅|发给|打给|催|约)(?:过|到|一下)?[你您]|[你您].{0,4}(?:约好|不来|能来|来不来))',value):return False
    return not any(re.search(rule,value) for rule in scene_rules('','perspective'))

class Focus(NamedTuple):
    scene: str
    instruction: str

def new_topic(text):
    """Reset the model's working context for an explicitly independent turn."""
    return bool(re.search(r'^(?:那|好|对了|嗯|行)?[，, ]*(?:我们|咱们)?(?:换(?:一?个|下)?话题|说点别的|聊点别的|先不说这个|先不聊这个)(?:吧|了|啊)?[。！!，,：: ]',text)
                and not re.search('刚才|接着|继续|前面|上面|上一|你说的|还记得|提到的',text))

def title_size(text):
    """One explicitly length-constrained Chinese name, never a list or rewrite."""
    if len(text)>85 or re.search(
            r'翻译|怎么|解释|理由|为什么|英文|改写|故事|分别|多个|几个|列出|每个|更好|好吗|取名时|'
            r'说明|含义|由来|然后|同时|顺便|再写|再给|再来|并|[两二三四五六七八九2-9]个(?!汉?字)|[「“"]',text):
        return 0
    if not re.search(r'(?:起|取|想|拟|写)(?:一?个)?(?:[两二三四五六七八2-8]个?汉?字的?)?(?:名字?|名称|标题|题目)',text):return 0
    n=re.search(r'(?<![0-9十])([两二三四五六七八2-8])个?(?:汉字|字)(?!以|内|左右|之|数|母)',text)
    if not n:return 0
    return int(n[1]) if n[1].isdigit() else '零一二三四五六七八'.index(n[1].replace('两','二'))

def requested_sentences(text):
    """Small, explicit conversational requests, not quotations or ordinal references."""
    if len(text)>85 or re.search('翻译|改写|原文|例句|引用|句子里|第[一二两三23]句|「|“|[《"]',text):return 0
    m=re.search(r'(?:请用|用|讲|说|写|来|给我|聊|回|只要|只需|只说|只用)(?:个|上|出|我|给我|几|短短的)?([二两三23])句',text)
    if not m:return 0
    return 3 if m[1] in ('三','3') else 2


def activity_rules(text):
    """Text-only conversation has no visibility into a person's apps and files.
    Allow suggestions, and distinguish an explicit activity from a guessed one.
    """
    yield r'我(?:刚刚?|已经|能|可以)?(?:看见|看了|查了|查到|翻了|读了|读到)(?:了)?你(?:的)?(?:手机|电脑|相册|下载|收藏|歌单|浏览|搜索|播放记录|聊天记录)'
    actions=('下载','收藏','保存','搜索','浏览','安装','打开','点开','播放','循环','上传','删除','拍下','下单','购买')
    unseen=[s for s in actions if s not in text]
    if unseen:
        verbs='(?:'+'|'.join(unseen)+')'
        yield r'你(?:手机上|电脑上|今天|最近|之前|平时|昨天)?(?:刚才?|刚刚|已经|总是|一直在|正在|又|还在|经常|最常|常常|新近?|正)'+verbs
        yield r'你(?:之前|最近|昨天|今天|手机里|电脑上)?'+verbs+r'(?:的那个|的那首|的那部|的那张|的那条|过的|好的那|记录里)'
    if not re.search('歌单|记录|相册|收藏夹|下载列表',text):
        yield r'你(?:的)?(?:播放|下载|搜索|浏览|购买|观看|聊天)记录|你(?:的)?(?:歌单|收藏夹|相册|下载列表)(?:里|中|上)(?:正好|还|已经|有|那)'


def observation_rules(text):
    """Token-time exclusions for self-contained, text-only small talk.
    Quoting, roleplay, technical requests and ordinary follow-ups are
    handled separately by the caller. Preserve claims the user supplied.
    """
    yield from activity_rules(text)
    if not re.search('声音|语音|听见|音量|嗓子|声线|语气|说话声|录音',text):
        yield r'你(?:的|这|那|刚才|今天)?(?:声音|嗓音|声线|语调|说话声|嗓子|脚步声|呼吸声)|(?:听起来|听着)你(?:有点|的语气|说话|好像|很|好累)|听(?:见|到)了?你(?:打|叹|咳|笑|哭|在|的声)'
    if not re.search('表情|眼神|眼睛|照片|脸色|脸上|黑眼圈|衣服|样子|皱眉|眉头|揉眼|打哈欠',text):
        yield r'你(?:的|这|那|现在的)?(?:眼神|眼睛|脸色|黑眼圈|表情|睡相|背影|脸上|眉头|样子)|(?:眼看|瞧见|瞧你|瞅你|盯着你|看你好像|看你最近)|看你(?:这|刚|在|又|都|还|正|又在)?(?:皱|揉|趴|眯|打哈欠|低头|笑|发呆)|你(?:正|又|在|还在)?(?:皱眉|揉眼|打哈欠)'
    if not re.search('加班|熬夜|夜班|通宵|深夜|半夜|凌晨|熬到|天黑',text):
        yield r'加班|熬夜|夜班|通宵|深夜|半夜|凌晨|熬到|天黑了'
    if not re.search('最近|之前|昨|前天|上次|刚刚|刚才|这几天|前几天|前两天|天天|一直|平时',text):
        yield r'你(?:都|是|不是|在|也|这|这段时间)?(?:最近|这几天|这两天|天天|连续|前几天|前两天|昨天|昨晚|刚才|前天|又熬)|这些天你|这几天你|前几天你|上回你|你总爱|看你这么拼|昨晚|前几天|刚才|之前你|上次你|你又熬|你已经连续|昨夜'
    if not re.search('公式|题|概念|推导|笔记|单词|重点|章节|刚才|之前|刚刚',text):
        yield r'那(?:个|些|一|道|页|段|几道|套|份)(?:公式|概念|重点|定理|问题|难题|推导|错题|笔记|知识点|题|练习|单词|章节)|你提到的|你说的那个'
    if not re.search('天气|风大|冷|热|温度|气温|雨|雪|太阳',text):
        yield r'天气|降温|气温|刮风|下雨|下雪|阳光|带把伞|带伞|淋湿|外头冷|外面好冷|(?:今天|外面|这边|现在|最近|这几天|窗外).{0,4}(?:风有点|风大|下着雨|有点(?:冷|热|闷))'
    if not re.search('窗外|下雨|下雪|风|云|阳光|天气',text):
        yield r'(?:窗外|现在外面|外头|外面正|你那边).{0,6}(?:风|下雨|云|落叶|鸟叫|雨声)|那(?:阵风|朵云|片云)'


def mixed_names(actor, name, text):
    """One-character crossovers, not valid names or intentional quotations."""
    if not 2<=len(name)<=6 or not re.fullmatch('[一-鿿]+',name):return ()
    if not 2<=len(actor)<=6 or not re.fullmatch('[一-鿿]+',actor):return ()
    return tuple(sorted(n for n in {
        actor[0]+name[1:], name[0]+actor[1:], actor[:-1]+name[-1], name[:-1]+actor[-1]
    } if n not in (actor,name) and n not in text))


def scene_rules(text, scene):
    """Only restrict concrete, ungrounded claims inside a chosen small-talk scene."""
    if scene=='daily' and leisure_walk(text):
        yield from walk_risks(text)
    if scene=='joke':
        # An affirmative claim of possession can contradict a denial in the
        # very same sentence. Preserve explicit locations and simple denials.
        if not re.search(r'在[你我](?:这|那|手里|手上|手中|怀里)',text):
            yield r'(?<!不)(?<!没)(?<!没有)在[我你](?:这里|这儿|这边|那里|那儿|那边|手里|手上|手中|怀里)'
        if not re.search('盘|碟|碗|杯底|盒底',text):
            yield r'(?:盘|碟|碗|杯|盒)(?:底|沿|边上|中央|中间|内侧)'
        if not re.search('面前|眼前|就在|旁边|跟前|身边',text):
            yield r'(?:在|放|摆|搁|摊|躺|藏|留|掉).{0,6}(?:面前|眼前|跟前|旁边|身边|嘴边|唇边|这一侧|那一侧)'
        yield r'你.{0,6}(?:是贼|当贼|偷了|偷吃了|藏起来了)'
        if not re.search('我(?:自己|刚才|已经)?偷|我拿走',text):
            # The tease is addressed to the character. It is not evidence
            # the user stole anything, or that the item changed owners.
            yield r'你(?:才是|是|才|自己|刚刚?|明明|先|也|在|偷偷)?偷(?:吃|喝|拿|走)|(?:你|他)先问我|下次.{0,4}问我|偷(?:吃|喝|拿)(?:了|过)?我的?'
        if not re.search('苦|酸|咸|辣|甜度|味道|口味|口感',text):
            yield r'(?:太|很|真|偏|又|比较|有点|尝起来|喝起来|吃起来)(?:苦|酸|甜|咸|辣|腻)|尝(?:过|了|出|到)味道'
        if not re.search('糖度|几分糖|半糖|全糖|少糖',text):
            yield r'糖度|几分糖|半糖|全糖|少糖'
        if not re.search('手心|掌心|手掌|手里|手中|手上|怀中|怀里',text):
            yield r'(?<!不)(?<!没)(?<!没有)在[我你]的?(?:手心|掌心|手掌|怀中)|(?:握|抓|攥)在[我你]的?手'
        for place in ('桌上','桌面上','桌子上','冰箱','盘子','厨房','柜子','柜台','柜门','手边','床头','抽屉','书包','枕头','桌角','餐桌','杯子里','原位','那里','那儿','盘里','茶几','窗台','饭桌','架子','柜里','床上','桌边','餐盘','门口','桌下','碟子','口袋','背包'):
            if place not in text:
                yield place
        if not re.search('递给|分给|送给|请你|我给|给你|让你',text):
            yield r'(?:是你|你(?:刚|亲手|特意|递|自己|之前|先)?)(?:给我|给的|让我|请我|分我|喂我|递给|递过|说过|送的|送我)'
            # Distinguish an assertion that the listener handed something
            # over from a hypothetical offer or an invitation to share it.
            yield r'(?<!若)(?<!等)(?<!请)(?<!要是)(?<!如果)你(?:刚刚?|亲手|顺手|特意|直接|自己|之前|先|主动){0,2}(?:递|塞|喂|送来|交给|分给)'
        if not re.search('还剩|还有|剩了|放在|在哪里|不见|找不到|拿错',text):
            yield r'(?:冰箱|盘子|杯子|桌子|盒子|袋子)(?:里|上|中|内)(?:还|确实|明明|哪|只|根本|没|就)|(?:那|半|剩)[包盒瓶袋块]|(?:还剩|少了|多了|剩了|原封|没少)'
            yield r'完好|一口没少|(?:还|就|仍|正|明明).{0,5}(?:在那|在这|完整|放着|摆着|躺着|没动过|在那里|一整块)'
            yield r'(?<!我)(?<!自己)还没(?:动|少|拆|开封|被|融化)|(?:杯|碗|盒|盘|袋)里(?:还|明明|只剩)'
        if not re.search('冷|热|温度|冰的|凉|冒气|融化',text):
            yield r'(?:还|正|都|刚|已经|变|是)(?:冒着热气|热着|凉着|融化|变凉|凉了|冰的|热的|温的|烫手|凉在|热在|凉|烫|温热|冰凉)'
        if not re.search(r'我(?:的)?(?:那|这)?杯里|你(?:的)?(?:那|这)?杯里|剩下|位置|味道',text):
            yield r'(?<!不)(?<!没)(?<!没有)在[我你]的?(?:这|那)?(?:杯|碗|盒|盘|袋|手|嘴)里|一(?:口|滴|块)都没|(?<!不)(?<!没)(?:能|我|刚刚|已经|才)尝到|我.{0,3}路过'
        if not re.search('责任|违法|犯罪|法律|证据|指纹',text):
            yield r'侵权|违法|犯罪|法律|盗窃|指纹|控告|诬陷'
        yield r'是你没|别自己吓|(?:你|自己)没看好|怪你|你不看好'
        for topic in ('学习计划','学习进度','复习计划','换个话题','换个话','先聊聊','说回','聊聊今天'):
            if topic not in text:yield topic
    if scene in ('comfort','daily','fatigue','perspective','encourage','morning'):
        # Suggest "a park" without claiming to know the user's neighborhood.
        for cue in ('那家','那棵','那座','那片','那间','那条街','那条路','那边有','新开的','你家附近有','那台','那盏','那栋','那排','那株','那根','那圈','那道门','刚把','刚去','刚吃','刚到楼下'):
            if cue not in text:yield cue
    if scene=='morning' and '听说' not in text:
        yield r'听说|据说|昨晚|昨天|刚买|刚做完'
    if scene=='daily' and not re.search('风|冷|凉|人少|公园|街上',text):
        yield r'(?:的风|风|外面|街上|街道)(?:很|挺|有点|还|也|真|已经|特别|正好|比较)?(?:温柔|冷|闷|凉|轻|大了|人少|不热)'
    if scene=='shy':
        for cue in ('睡觉','早点休息','别让我担心','我靠','卧槽','太出格','嘴硬','人设','性格特点'):
            if cue not in text:yield cue
    if scene in ('fatigue','encourage','comfort'):
        if not re.search('书|教材|讲义|纸|笔记',text):
            yield r'合上(?:书|课本)|把(?:手里的|那本|这本)?(?:书|课本)(?:合|收|放)|课本上'
        if not re.search('播放|放首|放歌|点歌|音乐|歌曲|唱歌',text):
            yield r'(?:我.{0,3}放|给你放|为你放|帮你放|给你点)(?:一?首|歌|音乐|曲子|段音乐)|我.{0,3}(?:播放|点歌|切歌|调好歌单)'
        # Keep a character's routine separate from what the user was doing.
        if re.search('复习|学习|功课|备考|报告|题目|背书|作业|论文|笔记|教材|考试',text):
            for word in ('剑','刀','训练场','练功','练武','兵器','出任务','战斗','归鞘','武器','对决','演出','排练'):
                if word not in text:yield word
        if '嘴硬' not in text:yield '嘴硬'
        if not re.search('楼下|下楼|附近|隔壁',text):yield r'去楼下|去隔壁|到楼下|附近那'
        if not re.search('手边|手里|面前|桌上|茶杯',text):
            yield r'(?:你|手|桌)(?:里|上|边|面前)(?:正|还|就|不是|应该)?有(?:杯|瓶|一|本|份|那)'
    if scene=='comfort' and re.search('爽约|放我鸽子|失约|没来赴约|没赴约',text):
        yield r'你应该理解|别生气|人家肯定|人总有的|谁爱听|[他她](?:只是|可能|一定|肯定|说不定)'
        if stood_up(text):
            yield r'下次(?:你|记得|要|请|得|应该|最好){0,3}提前|(?:你|你自己)(?:爽约|失约|迟到|没来|没到|没去)|(?:饭|菜|晚餐|午餐)没来'
            yield r'下次(?:你|记得|要|请|应该|最好)|当借口|找借口|是你的错|你不该|你怎么能|怎么可以这样'
            yield r'(?:白等|没等到|等了|在等|苦等)(?:了|到|上)?[你您]|[你您](?:放|又放)(?:了)?(?:我|他|她|别人)鸽子'
            yield r'骂|出气筒|打他|打她|没处发泄|报复|我(?:也|都|还)?在等|我(?:白|也)?等[了得]'
        if not re.search('学习|工作|复习|计划|报告|上课',text):
            yield r'复习|学习时间|用来学习|原定计划|上课时间|工作时间'
    if scene=='encourage' and not re.search('歇|累|休息|停下来',text):
        yield r'歇一|歇会|累了就|先休息|再休息'
    if scene=='perspective':
        yield r'(?:我|自己|决定|考虑).{0,5}(?:去不去|要不要去|出不出门|要不要出发)|(?:我|自己)(?:还没出门|还没出发|赶过去)'
        yield r'补上功课|落下的(?:作业|功课|课程)|[我他她]最爱的|我亲手做的'
        yield r'爽约的是|失约的是|放鸽子的是|没来的是|别等我|不用等我|没等到我|我(?:来|会|去)?补偿|(?:我|自己)迟到|替他赔|替她赔|朋友最爱|他最爱|她最爱'
        if not re.search('新开|新店|开业|店铺',text):yield r'新开|新店|听说里面'
        yield r'别问了|别烦我|别再问|管你|关你|绳匠|[你您].{0,5}(?:放鸽子|没来|迟到|失约|爽约|缺席|没到|没赴约)'
        yield r'刚收到你的消息|等你的消息|没等到你|你没出现'
        yield r'看来你|听得出你|看得出你|你心里|你是不是|我猜你|你一定|你应该|你会觉得|你生气|你别|我建议你'

def needs_detail(text,history):
    """Distinguish a short personal follow-up from a request for guidance."""
    if re.search('详细|解释|计划|为什么|翻译|列表|润色|举例|步骤|原理|区别|要点|清单|代码|学习方法|学习技巧|学习建议',text):
        return True
    if not re.search('学习|怎么做',text):return False
    scene=reaction(text,{},history)
    return not (scene and scene.scene in ('perspective','fatigue'))


def stood_up(prior):
    """Only a concrete missed appointment, not a quotation, bird or role reversal."""
    if re.search(r'假如|假设|如果|要是|万一|翻译|摘录|引用|举例|造句|故事|[「“"]|'
                 r'(?:没有|没|不会|怕他会|怕她会|并未|从不|不曾|不算)(?:爽约|失约|放我鸽子)|'
                 r'我(?:自己|临时|昨天|今天|居然|又|也|不小心){0,2}(?:爽约|失约|没赴约|放了|没去|没来|取消|迟到)',prior):
        return False
    return bool(re.search(r'放了?我(?:的|一次|一回|一只|一个)?鸽子|被.{0,8}放了?鸽子|失约|爽约|说好.{1,14}没来|'
                          r'临时取消了?(?:今天的|今晚的|明天的|这次的)?(?:约会|见面|聚会|饭局|行程|约定)|没来赴约|没赴约|被放飞机',prior))

def reaction(text, info, history):
    # Resolve "what would you do?" against a recent user statement, never
    # against the model's interpretation or an unrelated older exchange.
    if re.fullmatch(r'(?:那|那要|那么)?(?:要是|如果|假如|换作|换成)?你(?:碰到|遇到|遇见|摊上|碰上)?(?:这种事|这件事|这种情况)?(?:会怎么做|怎么办|会怎么想|会怎么处理|会怎样|呢)[呀啊?？。 ]*',text):
        prior=next((s for who,s in reversed(history[-2:]) if who=='user'),'')
        if stood_up(prior):
            cue=info.get('examples','') if info.get('custom_style') else info.get('perspective','')
            return Focus('perspective','只讲自己的做法，不写对白，不猜缘由。'+cue)
    if (len(text)>54 or re.search(
            r'刚才|还记得|上次|之前|前面|继续|接着|还是那|这件事|那件事|这种事|这个问题|那道题|你说|你觉得|如果|假设|故事|帮我|分析|安排|提醒|建议|怎么|为什么|如何|解释|列出|写[个一]|翻译|能不能教|可以教|第.{1,3}[章节]|起个名字|取名|告诉我|能知道|[《「“"]',text)):
        return None
    def choose(scene,tip,preferred=None):
        # Explicit customized example style wins over defaults. A fatigue
        # cue is more specific than the general 'encouragement' hint.
        cue=info.get('examples','') or info.get(scene,'')
        if scene=='fatigue' and info.get('fatigue') and not info.get('custom_style'):cue=info['fatigue']
        if scene in ('encourage','joke','shy','comfort','daily') and not info.get('custom_style'):cue=info.get(scene,cue)
        if preferred and info.get(preferred) and not info.get('custom_style'):cue=info[preferred]
        return Focus(scene,tip+('。'+cue if cue else ''))
    if re.search('^(早|下午好|晚上好|中午好|今天|你今天)',text) and re.search(
            r'(?:你|今天|待会儿|等会儿|一会儿|今儿|接下来|下午|晚上).{0,5}(?:想|打算|准备|有)(?:要|去)?(?:干|做|玩|看|练|学|吃)?(?:点|些)?什么(?:计划|打算|安排)?',text) and not re.search('我|咱|一起|推荐|功课|考试|睡得|好累|难过|学习|礼物',text):
        details=info.get('interests','') if not re.search('想吃|想喝|想买|想看',text) else ''
        return choose('morning','先回答你自己想做什么。用第一人称说出一个打算'+('，从你的爱好里挑一件：'+details if details else '')+'。不要反问或总结昨天')
    if _HESITANT.search(text):
        if leisure_walk(text):
            return choose('daily','他想散步又犯懒。直接给一个随时能停的小主意，别猜周围环境','stroll')
        return choose('daily','给个具体又省力的折中主意，只聊这件事')
    if re.search(r'你[^，,。？！?!]{0,16}(?:偷吃|偷偷吃|偷喝|偷偷喝|偷拿|偷偷拿|藏起|拿走|偷走|偷了)',text) and re.search(
            '吃|喝|零食|点心|糖果|饼干|巧克力|甜点|水果|蛋糕|外卖|冰淇淋|奶茶|糖葫芦|布丁|咖啡|果汁|可乐|苹果|面包',text):
        return choose('joke','对方拿自己的零食逗你。你够不到他的东西。只替自己辩解，别指责他','treat')
    if re.search('累|疲惫|疲倦|难过|没精神',text) and requested_sentences(text) and re.search('轻松|陪我|安慰|打气|鼓励|放松',text):
        if info.get('lighten') and not info.get('custom_style') and re.search('轻松|放松|有趣|开心|逗我',text):
            return Focus('fatigue','像朋友发消息。先聊点有趣的，直接说自己的想法，不猜他的处境。'+info['lighten'])
        return choose('fatigue','他累了，想听你说点轻松的话。自然接话，不提自己刚才做了什么。')
    if re.search('鼓励我|给我打气|给我加油|给我一点勇气',text):
        prior=next((s for who,s in reversed(history) if who=='user'),'')
        follow=re.search('累|不动|疲|倦',prior) and any(re.search('歇|休息|停一|硬撑|放松',s) for who,s in history[-2:] if who=='assistant')
        return choose('encourage',('他现在需要信心。' if follow else '')+'肯定他，一句短话，不反问，不评价进度')
    if re.search('[?？]|能否|要不要|可不可以|吗[啊呀呢。！! ]*$',text):return None
    if re.search('累了|好累|太累|好倦|疲惫|没力气|累死|学不进|看不进|复习不动|做不动|学不动|不想学了|没动力',text):
        return choose('fatigue','用一句二十字左右的口语回应，不猜进度，照顾他的心情')
    if re.search('没过|没考|没(?:有)?通过|失败|放我鸽子|爽约|没来赴约|没赴约|失约|有点失望|好生气|好难过|好伤心|被拒绝|好委屈|被误会|好失望|失恋|难受|考砸',text):
        if re.search('放我鸽子|爽约|没来赴约|没赴约|失约',text):
            if stood_up(text):
                return choose('comfort','你在安慰白等了一场的朋友。别归咎于他，别分析或劝解')
            return choose('comfort','像朋友发一条短消息，别分析心情或猜原因')
        return choose('comfort','这是对方的遭遇，你是听他说话的朋友。只回应他的心情，别猜过程，就说一句口语')
    if re.search('通过.{0,5}(?:考试|面试|考核|答辩)|考过了|及格了|拿到.{0,6}(?:奖|录取|通知书)|成功了|做完了|终于完成|考上了|录取了|满分了',text):
        return choose('happy','他在分享好消息，和他一起高兴，不猜过程')
    if re.search('你.{0,4}(?:真棒|可爱|好看|好漂亮|真好|好美|厉害)',text):
        return choose('shy','他在夸你。用一句口语收下这份好意，不反问')
    if re.search('晚安|先睡了|我要睡了|睡觉去啦|先聊到这',text):
        return choose('goodnight','他要去休息了，一句短短的告别')
    if re.search('我.{0,7}(?:想|准备|打算|计划)(?:要)?学(?:会)?做',text):
        return choose('daily','他刚起了兴致，聊聊打算，不教做法，不预设他的喜好')
    return None
