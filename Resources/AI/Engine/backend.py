"""Newline JSON over two anonymous pipes. One decoder and one optional speech engine."""
import sys, threading, queue, base64, json, os, hashlib, time, re, gc
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
from grounding import verify
from lore import statement, unverified
from recall import lookup
from voice_reference import FOLDERS as VOICE_FOLDERS
from support import exam_notice, requested_sentences, leisure_walk, walk_supported, banter_supported, perspective_supported, reaction

ROOT=Path(__file__).resolve().parents[2]
HERE=Path(__file__).resolve().parent
MANIFEST=json.loads((HERE/'weights.json').read_text())
out_lock=threading.Lock()
clock=time.monotonic

def send(event,job='',**data):
    with out_lock:
        try:print(json.dumps(dict(event=event,job=job,**data),ensure_ascii=False),flush=True)
        except BrokenPipeError:os._exit(0)

def problem(e):
    if isinstance(e,PermissionError):return '请在系统设置允许值班室读取选定的模型或素材目录。'
    if isinstance(e,FileNotFoundError):return '缺少模型或本地参考素材，请检查路径。'
    if isinstance(e,ImportError):return '本机 Python 环境缺少依赖：'+str(getattr(e,'name',None) or 'torch / tokenizers')
    if isinstance(e,(MemoryError,BufferError)):return '可用内存不足，请释放模型后重试。'
    if isinstance(e,ValueError) and any(str(e).startswith(t) for t in ('模型','上下文','这一段','没生成','缺少','参考','知识')):return str(e)[:100]
    return '本地引擎暂时无法完成请求（'+type(e).__name__+'）。可重载模型或检查素材。'

def check(path,chat,deep=False,cancel=lambda:False):
    total=0
    for key,(size,wanted) in MANIFEST.items():
        if (key in ('chat','header')) != chat:continue
        f=path if chat else path/key
        if not f.is_file() or (key!='header' and f.stat().st_size!=size):
            raise ValueError('模型文件缺失、大小不匹配或不是支持的版本：'+(path.name if chat else key))
        if key!='header':total+=size
        if deep or key=='header' or size<65536:
            h=hashlib.sha256()
            with f.open('rb') as fp:
                left=size
                while left:
                    if cancel():raise InterruptedError()
                    b=fp.read(min(left,4<<20))
                    if not b:raise ValueError('模型不完整，请重新选择。')
                    h.update(b)
                    left-=len(b)
            if h.hexdigest()!=wanted:raise ValueError('模型校验失败：'+(path.name if chat else key))
    return total

class Service:
    def __init__(self,home,source,chat,tts,mode):
        self.home=Path(home)
        self.source=source
        self.chatpath=Path(chat)
        self.ttspath=Path(tts)
        self.mode=mode
        if mode=='eco':os.environ['ERIDU_ECO']='1'
        else:os.environ.pop('ERIDU_ECO',None)
        self.engine=self.voice=self.kb=None
        self.torch=False
        self.pool=ThreadPoolExecutor(max_workers=1)
        self.rate=0
        self.pressure=False
        self.parallel=(mode=="fast")
        self.prior_parallel=self.parallel
        self.speaker=''
        self.actor=''
    def init_torch(self):
        if self.torch:return
        import torch
        torch.set_num_threads(2 if self.mode=='eco' else 4)
        torch.set_num_interop_threads(1)
        torch.set_grad_enabled(False)
        self.torch=True
    def status(self,job=''):
        send('status',job,chat=self.engine is not None,voice=self.voice is not None,actor=self.actor,speaker=self.speaker,
             context=self.engine.model.position if self.engine else 0,parallel=self.parallel,limited=self.pressure,
             slots=self.engine.slots if self.engine else 0)
    def load_chat(self,job,m,cancel):
        if self.engine is None:
            start=clock()
            send('phase',job,text='载入对话模型')
            check(self.chatpath,True,cancel=cancel)
            self.init_torch()
            from conversation import Chat
            if cancel():raise InterruptedError()
            self.engine=Chat(self.chatpath,self.mode)
            if self.pressure:self.engine.cache_limits(True)
            send('loaded',job,model='chat',seconds=clock()-start)
        actor=m['actor']
        persona=self.kb.context(actor,'','normal','')['persona']
        self.engine.prime(m,persona,cancel)
        self.actor=actor
    def load_voice(self,job,cancel):
        if self.voice is None:
            start=clock()
            send('phase',job,text='准备中文声音')
            check(self.ttspath,False,cancel=cancel)
            self.init_torch()
            from voice import Voice
            if cancel():raise InterruptedError()
            self.voice=Voice(str(self.ttspath),self.source,str(self.home/'Cache'))
            send('loaded',job,model='voice',seconds=clock()-start)
    def process(self,job,m,cancel):
        start=clock()
        cmd=m['cmd']
        if cmd=='status':
            return
        if cmd=='invalidate':
            if self.engine:self.engine.clear_dialogues()
            return
        if cmd=='recovered':
            if self.pressure:
                self.pressure=False
                self.parallel=self.prior_parallel
                if self.engine:self.engine.cache_limits(False)
            return
        if cmd=='pressure':
            if not self.pressure:self.prior_parallel=self.parallel
            self.voice=None
            self.speaker=self.actor=''
            self.pressure=True
            self.parallel=False
            if self.engine:
                self.engine.cache_limits(True)
                self.engine.forget()
            gc.collect()
            return
        if cmd=='check':
            for chat,path in [(True,self.chatpath),(False,self.ttspath)]:
                send('verified',job,model='chat' if chat else 'voice',size=check(path,chat,True,cancel))
            return
        actor=m['actor']
        if actor not in ('千夏','叶瞬光','蕾米埃尔','星见雅','仪玄','大挽昼','中挽昼','小挽昼'):raise ValueError()
        group=m.get('group','')
        if self.kb is None:
            from knowledge import Knowledge
            self.kb=Knowledge(str(ROOT),str(self.home))
        if cmd in ('reset','rebuild'):
            message=self.kb.reset(actor) if cmd=='reset' else self.kb.rebuild(actor)
            if self.engine:self.engine.forget()
            send('notice',job,text=message or '已恢复人格')
            return
        if cmd in ('ask','warm','both'):
            self.load_chat(job,m,cancel)
            self.status(job)
            if cmd=='warm':return
        voiced=actor in VOICE_FOLDERS
        if cmd in ('voice','both','read') and not voiced:raise ValueError()
        if cmd in ('voice','both'):
            self.load_voice(job,cancel)
            if cancel():raise InterruptedError()
            self.voice.prepare(actor,group,'normal',cancel,prime_codec=self.mode!='eco' and not self.pressure)
            if cancel():raise InterruptedError()
            self.speaker=actor
            return
        from conversation import mood,style
        prompt=m['text']
        speaking=voiced and (cmd=='read' or m.get('speak',False))
        portions=[]
        seen=0
        first=0
        out_time=0
        audio_bytes=0
        synth_seconds=0.
        last_speech_end=0.
        emitted=0
        overlaps=False
        # Bind the same reference even if the emotional classifier notices
        # something new near the end of a parallel response.
        voice_style=None
        error=[]
        muted=m.get('_mute')
        def silence():return cancel() or (muted is not None and muted.is_set())
        def speak(phrase,tone,continuation=False,ready=0.):
            nonlocal audio_bytes,synth_seconds,last_speech_end
            if silence() or error:return
            began=clock()
            # Speech calls run in order on one worker. Only discount time
            # spent waiting for text. Retain scheduling and codec delays.
            text_idle=max(0.,ready-last_speech_end) if audio_bytes and last_speech_end else 0.
            try:
                import torch
                from voice_text import clean
                if not clean(phrase):return
                if not re.search(r'[\w\u3400-\u9fff]',phrase):return
                with torch.inference_mode():
                    self.load_voice(job,silence)
                    if silence():return
                    self.speaker=actor
                    def emit(b):
                        nonlocal audio_bytes
                        if not silence() and b:
                            send('audio',job,pcm=base64.b64encode(b).decode('ascii'),first=not audio_bytes,
                                 pacing=self.voice.frame_rtf,latency=clock()-start,
                                 opening=self.voice.opening_delay,textIdle=text_idle,pendingText=continuation,
                                 boundaries=self.voice.boundaries+int(continuation),
                                 characters=self.voice.phonetic_length)
                            audio_bytes+=len(b)
                    self.voice.speak(phrase,tone,emit,silence,actor,group)
            except InterruptedError:pass
            except Exception as exc:
                error.append(problem(exc))
                send('speechError',job,text=error[-1])
            finally:
                last_speech_end=clock()
                synth_seconds+=last_speech_end-began
        if cmd=='read':
            speak(prompt,m.get('style','normal'))
        elif cmd=='ask':
            emotion=mood(prompt,old=m.get('mood',''))
            # Queue preparation once, on the same serial lane as speech. A new
            # request can reuse the loaded weights even if the old one is cancelled.
            def prepare():
                if silence():return
                try:
                    import torch
                    with torch.inference_mode():
                        self.load_voice(job,silence)
                        if not silence():
                            self.voice.prepare(actor,group,style(emotion),silence,prime_codec=True)
                            if silence():return
                            self.speaker=actor
                except InterruptedError:pass
                except Exception as exc:
                    if not silence():
                        error.append(problem(exc))
                        send('speechError',job,text=error[-1])
            recent=' '.join(v['text'] for v in m.get('history',[])[-4:] if v['role']=='user')
            info=self.kb.context(actor,prompt,emotion,recent)
            if re.search('翻成|译成|翻译|英译中|中译英',prompt):info.update(facts='',examples='',sources=[])
            # A receipt is never generated by the decoder. Hold requests for
            # operations until the text can be compared to the native status.
            receipt=m.get('facts','')
            fact=verify(prompt) if not receipt and not m.get('proactive') else None
            personal=lookup(m) if not fact else None
            card=statement(prompt,info) if not (fact or personal or receipt or m.get('proactive')) else None
            missing=unverified(prompt,info) if not (card or fact or personal or receipt or m.get('proactive')) else None
            study=exam_notice(prompt) if not (card or fact or personal or missing or receipt or m.get('proactive')) else None
            if study:info.update(study=study,examples='',sources=[])
            walk=leisure_walk(prompt) and not (study or personal or fact or card or missing or receipt or m.get('proactive'))
            recent_dialogue=[(v['role'],v['text']) for v in m.get('history',[])[-12:] if v['role'] in ('user','assistant')]
            casual=reaction(prompt,info,recent_dialogue) if not (walk or study or personal or fact or card or missing or receipt or m.get('proactive')) else None
            banter=casual and casual.scene=='joke'
            perspective=casual and casual.scene=='perspective' and not info.get('facts')
            if missing:info.update(missing=missing.topic,examples='',sources=[])
            if personal:
                info.update(personal=personal,facts='',examples='',sources=['个人信息'] if personal.value else [])
            if fact:info.update(verified=fact.evidence,facts='',examples='',sources=['本机核验'])
            if card:info.update(card=card.evidence,possible=card.possible,examples='',sources=[s for s in info['sources'] if not s.startswith('examples:')])
            operation=bool(personal or missing or study or walk or banter or perspective or card or fact or receipt or re.search(r'删除|上传|发送文件|清空|执行|覆盖|转成|转为|计时|提醒|打开|待办|发给|移动文件|帮我.{0,10}文件',prompt))
            # For everyday short turns another independent prefill costs
            # more than it saves. Keep the prompt warm while text arrives.
            # Longer replies may still overlap on machines keeping up.
            compact=requested_sentences(prompt) or not re.search(
                '详细|解释|分析|多说|展开|多讲|长一点|长篇|故事|计划|原理|举例|步骤|要点|清单',prompt)
            def draft(s):
                nonlocal first,seen,overlaps,emitted,voice_style
                if not first:first=clock()
                emitted+=1
                if operation:return
                send('draft',job,text=s)
                # Hand off a complete clause only. Never enqueue an open code/JSON block.
                can_overlap=m.get('parallel',True) and self.parallel and not self.pressure
                if not speaking or seen or not can_overlap or any(k in s for k in ['`','{','<think','http']):return
                # Short multi-sentence replies sound more consistent as one
                # take. An early 7-character fragment also tends to run out
                # while the chat model still owns the CPU. For long replies,
                # start only on a substantial, closed, plain-text prefix.
                if len(s)<(93 if compact else 77):return
                marks=[m.end() for m in re.finditer('[。！？!?](?:[”」])?',s)
                       if 27 <= m.end() <= min(65,len(s)-10)]
                if not marks:return
                prefix=s[:marks[-1]]
                if not re.fullmatch(r'[\u3400-\u9fff，。！？、：；…“”「」 \t!?]+',prefix):return
                seen=len(prefix)
                voice_style=style(mood(prompt,prefix,m.get('mood','')))
                portions.append(self.pool.submit(speak,prefix,voice_style,True))
                overlaps=True
            try:
                if speaking and self.mode!='eco' and not self.pressure and m.get('parallel',True):
                    portions.append(self.pool.submit(prepare))
                answer,tokens,use=self.engine.reply(m,info,draft,cancel)
                if cancel():raise InterruptedError()
                first_token=first
                evidence=card or fact or missing
                corrected=bool(evidence and not evidence.accepts(answer))
                if corrected:
                    self.engine.owner=None
                    answer=evidence.evidence
                checked=''
                if missing:checked='资料未确认'
                if perspective and not perspective_supported(answer,m.get('salutation') or ''):
                    # A rejected draft must not reach the speech queue, even
                    # when its first clause was long enough to be spoken.
                    self.engine.owner=None
                    answer='我会先问问朋友还来不来，再决定要不要等。'
                    checked='区分对话双方'
                    corrected=True
                if banter and not banter_supported(prompt,answer):
                    self.engine.owner=None
                    first_line=re.match(r'^.{1,38}?[。！？!?]',answer,re.S)
                    if first_line and banter_supported(prompt,first_line[0]):
                        answer=first_line[0]
                    else:
                        answer='隔着屏幕，我怎么够得着呀？'
                    checked='物品位置未确认'
                    corrected=True
                if walk and not walk_supported(prompt,answer):
                    # A desktop companion has no location or route data.
                    # Never stream or speak an invented destination.
                    self.engine.owner=None
                    answer='我不清楚你周围的路况。想散步的话，选自己熟悉的安全路线，走几步就好。'
                    checked='地点未确认'
                    corrected=True
                if study and not study.accepts(answer):
                    # Preserve a valid first question but drop invented topics
                    # and invalidate the private decoder's rejected history.
                    self.engine.owner=None
                    question=re.match(r'^.{2,36}?[？?]',answer,re.S)
                    if question and study.accepts(question[0]):
                        answer=question[0]
                    else:
                        answer='考试范围定下来了吗？'
                    checked='范围待确认'
                    corrected=True
                if card:checked='角色资料原文' if corrected else '参考角色资料'
                if fact:checked='本机核算' if corrected else '本机核验'
                if personal and not personal.accepts(answer):
                    self.engine.owner=None
                    if personal.value:
                        answer=personal.value+'。'
                        checked='来自你的消息'
                    else:
                        # No supported value. Do not leak a fabricated memory,
                        # including in drafts or the first synthesized phrase.
                        answer='还不确定。你说的'+personal.topic+'，能告诉我吗？'
                        checked='没有明确记录'
                    corrected=True
                if operation:
                    # Unsupported and rejected actions must never be described
                    # as complete or read out as such, even transiently.
                    status=receipt.split('  ',1)[0]
                    approved=any(t in status for t in ('已开始','已添加','已暂停','已核算','已请求打开','已提交'))
                    claimed=re.search('(已|帮你|替你).{0,10}(执行|写入|做好|设置|设好|提交|添加|完成|打开|建好|开始|安排|创建|转换)|搞定|办妥|转换成功|我会.{0,8}提醒你|计时开始|开始计时',answer)
                    forbidden=re.search('删除了|已.{0,4}(删除|分享|上传|发送|覆盖)|发给.+了',answer)
                    premature='文档转 PDF' in status and re.search('成功转换|已.{0,7}转成|转换.{0,6}(成功|完成|完毕)|已.{0,8}完成|转好了',answer)
                    if (not approved and claimed) or forbidden or premature:
                        self.engine.owner=None
                        send('notice',job,text='请查看本机工具结果')
                        send('error',job,text='请以消息下的本机执行记录为准。' if receipt else '本轮未执行操作。可在值班室里查看支持的工具。')
                        return
                    if '计算 · 已核算' in receipt:
                        value=receipt.split(' = ')[-1].split('。')[0]
                        if not re.search(r'(?<![0-9.])'+re.escape(value)+r'(?![0-9.])',answer):
                            self.engine.owner=None
                            send('error',job,text='回复与核算结果不符，请以计算器记录为准。')
                            return
                    send('draft',job,text=answer)
                    first=clock()
                out_time=clock()
                # A batch can produce several sampled tokens within one
                # projection. Count all the time spent preparing it and
                # never use it to estimate ordinary decoder throughput.
                batched=bool(info.get('lookahead'))
                rate=tokens/max(.02,out_time-start) if batched else (tokens-1)/max(.02,out_time-(first_token or start))
                if overlaps and rate<max(4.5,self.rate*.68) and emitted>=12:self.parallel=False
                if not (overlaps or batched) and emitted>=15:self.rate=rate if not self.rate else self.rate*.75+rate*.25
                emotion=mood(prompt,answer,m.get('mood',''))
                voice_style=voice_style or style(emotion)
                # Only a confirmed, single remaining take can safely release
                # the player while the first take is still in flight.
                single_tail=False
                if overlaps and not silence() and not error and seen<len(answer)<=100:
                    from voice_text import phrases
                    single_tail=len(list(phrases(answer[seen:])))==1
                send('answer',job,text=answer,emotion=emotion,voice_style=voice_style,tokens=tokens,singleTail=single_tail,
                    checked=checked,corrected=corrected,
                    first=first-start,speed=rate,context=use,seconds=out_time-start,overlap=overlaps,
                    sources=[str(i)[:90] for i in info.get('sources',[])][:5])
                if speaking and seen<len(answer):
                    portions.append(self.pool.submit(speak,answer[seen:],voice_style,False,out_time))
            finally:
                for future in portions:
                    if silence() and future.cancel():continue
                    future.result()
        else:raise ValueError()
        if audio_bytes:
            send('spoken',job,duration=audio_bytes/48000,elapsed=clock()-start,synthesis=synth_seconds)

def main():
    os.umask(0o077)
    service=Service(*sys.argv[1:])
    # The single writer caps data jobs. Privacy and memory-pressure signals
    # must still get through even during a burst of rapid switches.
    jobs=queue.Queue()
    flags={}
    def receive():
        try:
            for line in sys.stdin:
                req=json.loads(line)
                job=req.get('job','')
                if req['cmd']=='quit':break
                if req['cmd'] in ('stop','mute'):
                    pair=flags.get(job)
                    if pair:pair[0 if req['cmd']=='stop' else 1].set()
                    continue
                flag=threading.Event()
                req['_mute']=threading.Event()
                flags[job]=(flag,req['_mute'])
                if jobs.qsize()<20 or req['cmd'] in ('invalidate','pressure','recovered'):
                    jobs.put_nowait((job,req,flag))
                else:
                    flags.pop(job,None)
                    send('error',job,text='本地请求较多，请稍后重试。')
                    send('end',job,cancelled=True)
        finally:os._exit(0)
    threading.Thread(target=receive,daemon=True).start()
    send('ready')
    while True:
        job,m,flag=jobs.get()
        try:
            if not flag.is_set():service.process(job,m,flag.is_set)
        except InterruptedError:pass
        except Exception as exc:send('error',job,text=problem(exc))
        finally:
            flags.pop(job,None)
            service.status(job)
            send('end',job,cancelled=flag.is_set())
if __name__=='__main__':main()
