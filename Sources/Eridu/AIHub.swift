import AppKit
import Combine

struct AIStats {
    var chat = false, voice = false, parallel = false
    var actor = "", speaker = ""
    var context = 0, tokens = 0
    var first = 0.0, rate = 0.0, speech = 0.0, playback = 0.0, memory = 0.0, peak = 0.0
    var duration = 0.0, generation = 0.0, synthesis = 0.0, warmTime = 0.0
    var sources = [String]()
    var verification = ""
}

final class AIHub: ObservableObject {
    static let shared = AIHub()
    let engine = AIEngine(), memory = AIMemory.shared, speaker = AISpeaker.shared
    @Published private(set) var actor = "千夏"
    @Published var settings: AISettings {
        didSet {
            guard settings != oldValue else { return }
            try? writeJSON(settings, AISettings.file)
            if settings.history != oldValue.history || settings.remember != oldValue.remember
                || settings.pauseMemory != oldValue.pauseMemory
            {
                stop()
                savedAudio.removeAll()
                clearPresentation()
                memory.configure(
                    history: settings.history, remember: settings.remember, pauseMemory: settings.pauseMemory)
                reloadLog()
            }
            if (!settings.read && oldValue.read) || (!settings.proactiveVoice && oldValue.proactiveVoice && autoTurn) {
                silence()
            }
            if !settings.proactive && oldValue.proactive && autoTurn {
                stop()
                AIPanel.shared.dismiss()
            }
            if oldValue.arguments != settings.arguments || oldValue.enabled != settings.enabled {
                release()
                if settings.enabled && settings.mode == .fast { warm() }
            }
        }
    }
    @Published var log = [AIMessage]()
    @Published var input = ""
    @Published var phase = "按需加载"
    @Published var problem = ""
    @Published var stats = AIStats()
    @Published var busy = false
    @Published var speaking = false
    @Published var reaction: AIReaction?
    @Published var reply = ""
    @Published var attachment: URL?
    @Published var latest = UUID()
    @Published var relationship = AIRelationship()
    @Published var showMemory = false
    @Published var sheet = false
    @Published var temporary = false
    var voiceAllowed: Bool {
        let v = Voice.shared
        return aiVoices.contains(actor) && !v.muted && !v.silent && !v.blocked && v.language == "zh"
            && !room.invisible && !room.prefs.paused && !Study.shared.focusing
            && room.prefs.reactive && v.frequency(actor) > 0
    }
    // In lively mode only the collection initiates speech. Manual chat remains available.
    func mayReadAloud(proactive: Bool) -> Bool {
        voiceAllowed && (!proactive || (room.prefs.mode == "正常" && Voice.shared.frequency(actor) >= 2))
    }
    var voiceReason: String {
        if !aiVoices.contains(actor) { return "这位角色支持文字对话，原声仍可试听" }
        if Voice.shared.language != "zh" { return "AI 合成仅支持中配，日配沿用原声" }
        return "请在正常或活泼模式下朗读，并检查静音、专注和角色语音设置"
    }
    var active = "", command = ""
    var jobStart = 0.0, lastUse = instant, epoch = 0, historyLimit = 100
    var pcm = Data(), offset = 0, allowAudio = false, savedAudio = [UUID: Data]()
    private var frameRTF = 0.0, spokenLength = 0, speechBoundaries = 0
    private var firstPacketAt = 0.0, firstPacketSize = 0, openingDelay = 0.0
    private var previousPacketAt = 0.0, worstPacketTime = 0.0
    private var rebuffer = false
    private var wholeSpeech = false
    private var idleForSpeech = 0.0, partialSpeech = false, tailReady = false
    private var bufferUntil = 0.0
    private(set) var memoryWarnings = 0
    private(set) var pressureLimited = false
    private var pendingWarm = ""
    var playingID: UUID?, answerID: UUID?, turnID: UUID?
    private var timeout: DispatchWorkItem?
    private var pressure: DispatchSourceMemoryPressure?
    var autoTurn = false, lastTouch = instant
    private var didStart = false
    private var edits = [String: String]()
    private var priorFocus = false
    private var lastProactiveCheck = instant
    var pendingEvent: String?
    private var checked = Set<String>()
    var pendingReply = ""
    var audioRequested: Bool { active != "" && allowAudio }
    var thread: UUID { memory.current(actor) }
    var currentMood: String {
        if busy && command == "ask" && answerID == nil { return "思考" }
        if Date().timeIntervalSince(relationship.lastChat ?? .distantPast) > 300 { return "平静" }
        return AIActionCoordinator.emotions[relationship.mood] ?? "平静"
    }
    private init() {
        AISettings.setup()
        settings = loadJSON(AISettings.file) ?? AISettings()
        actor = roster.contains(room.primary) ? room.primary : "千夏"
        engine.receive = { [weak self] in self?.receive($0) }
        engine.failure = { [weak self] message in self?.failed(message) }
        speaker.didDrain = { [weak self] in
            guard let self else { return }
            // An underrun ends the render timeline. Re-anchor the next envelope
            // to the next actual packet rather than counting the silent gap.
            if self.busy && self.allowAudio && self.offset > 0 {
                self.rebuffer = true
            }
            self.speaker.stop()
            self.speaking = false
            self.phase = self.active.isEmpty ? "可以聊天" : (self.rebuffer ? "正在接续朗读" : "正在准备声音")
        }
        memory.configure(history: settings.history, remember: settings.remember, pauseMemory: settings.pauseMemory)
    }

    func begin() {
        guard !didStart else { return }
        didStart = true
        reloadLog()
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            guard let self, let source = self.pressure else { return }
            let kind = source.data
            self.handlePressure(critical: kind.contains(.critical),
                recovered: kind.contains(.normal) && !kind.contains(.warning) && !kind.contains(.critical))
        }
        source.resume()
        pressure = source
        if settings.enabled && settings.mode == .fast { warm() }
    }
    func handlePressure(critical: Bool, recovered: Bool) {
        if recovered {
            guard pressureLimited else { return }
            pressureLimited = false
            if engine.running { try? engine.post(["job": UUID().uuidString, "cmd": "recovered"]) }
            return
        }
        savedAudio.removeAll()
        memoryWarnings += 1
        if critical || (!busy && !speaking) {
            release()
            phase = "内存压力较高，已释放模型"
        } else if !pressureLimited {
            // Let an authorized line finish. The backend drops its caches
            // after that job and stays lean until macOS reports recovery.
            pressureLimited = true
            try? engine.post(["job": UUID().uuidString, "cmd": "pressure"])
        }
    }
    func opened() {
        begin()
        reloadLog()
        lastUse = instant
        if settings.enabled && settings.mode != .eco && !busy && !speaking
            && (!stats.chat || stats.actor != actor
                || (settings.mode == .fast && settings.read && voiceAllowed && stats.speaker != actor))
        {
            warm()
        }
    }
    func warm() { request(settings.mode == .fast && voiceAllowed && settings.read ? "both" : "warm") }
    func testVoice() {
        guard voiceAllowed else {
            problem = voiceReason
            return
        }
        read(AIMessage(role: "assistant", text: room.opt(actor).salutation + "，你好呀。能听清我的声音吗？", voiceStyle: "normal"))
    }
    func reloadLog() {
        log = memory.messages(actor, limit: historyLimit)
        relationship = memory.relationship(actor)
        latest = log.last?.id ?? UUID()
    }
    func choose(_ who: String, warm: Bool = true) {
        guard roster.contains(who), actor != who else { return }
        stop()
        edits[actor] = input
        input = edits[who] ?? ""
        AIPanel.shared.dismiss()
        savedAudio.removeAll()
        attachment = nil
        actor = who
        stats.warmTime = 0
        historyLimit = 100
        clearPresentation(invalidate: false)
        reloadLog()
        if warm { opened() }
    }
    func clearPresentation(invalidate: Bool = true) {
        reply = ""
        pendingReply = ""
        reaction = nil
        stats.sources = []
        problem = ""
        lastUse = instant
        if invalidate { invalidateContexts() }
    }
    func invalidateContexts() {
        epoch += 1
        if engine.running { try? engine.post(["cmd": "invalidate", "job": UUID().uuidString]) }
    }
    func resetConversation(_ change: () -> Void) {
        stop()
        savedAudio.removeAll()
        input = ""
        edits[actor] = nil
        attachment = nil
        change()
        historyLimit = 100
        clearPresentation()
        reloadLog()
    }
    func remove(_ m: AIMessage) { resetConversation { memory.deleteMessage(actor, id: m.id) } }
    func newChat() { resetConversation { _ = memory.newThread(actor) } }
    func select(_ id: UUID) { resetConversation { memory.select(actor, id: id) } }
    func resetPersona() {
        let defaults = PetOptions.defaults(actor)
        room.prefs.options[actor]?.levels = defaults.levels
        room.prefs.options[actor]?.salutation = defaults.salutation
        request("reset")
    }
    func wipe() {
        release()
        edits.removeAll()
        input = ""
        attachment = nil
        AIPanel.shared.dismiss()
        guard memory.resetAll() else {
            problem = memory.error
            return
        }
        // Never traverse the containing app directory or any link. Models,
        // archives, diaries, the station and adapters are not deletion targets.
        var owned = ["Settings/AI.json"]
        for name in roster {
            for directory in [
                "Profiles", "Knowledge", "Knowledge/.factory/Profiles", "Knowledge/.factory/Knowledge",
                "Knowledge/Reports",
            ] {
                owned.append(directory + "/" + name + ".json")
            }
            for suffix in ["", "-journal", "-wal", "-shm"] {
                owned.append("Knowledge/Indexes/" + name + ".sqlite3" + suffix)
            }
        }
        let model = URL(fileURLWithPath: settings.chat).resolvingSymlinksInPath().path
        let voices = URL(fileURLWithPath: settings.tts).resolvingSymlinksInPath().path + "/"
        let base = appHome.resolvingSymlinksInPath().appendingPathComponent("AI").path
        for path in owned {
            let url = aiHome.appendingPathComponent(path)
            guard fm.fileExists(atPath: url.path) else { continue }
            let actual = url.resolvingSymlinksInPath().path
            guard actual == base + "/" + path, actual != model, !actual.hasPrefix(voices),
                (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            else {
                problem = "已跳过异常路径或模型文件，部分 AI 数据未清除。"
                return
            }
            do { try fm.removeItem(at: url) } catch {
                problem = "部分 AI 文件未清除，请检查目录权限。"
                return
            }
        }
        AISettings.setup()
        settings = AISettings()
        clearPresentation()
        reloadLog()
        phase = "AI 个人数据已清空"
    }

    func tryText(_ text: String) {
        stop()
        temporary = true
        reply = ""
        request(
            "ask", args: ["text": String(text.prefix(1200)), "thread": UUID().uuidString, "speak": false],
            interrupt: false)
    }
    func send() {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard settings.enabled, !value.isEmpty else { return }
        guard value.count <= 1200 else {
            problem = "每条消息请控制在 1200 字以内。"
            return
        }
        input = ""
        submit(value)
    }
    func regenerate() {
        guard settings.enabled, log.last?.tool != "主动陪伴",
            let i = log.lastIndex(where: { $0.role == "user" })
        else { return }
        let last = log[i]
        stop()
        let tail = Array(log.dropFirst(i + 1))
        for item in tail where item.role == "assistant" { memory.deleteMessage(actor, id: item.id) }
        invalidateContexts()
        reloadLog()
        submit(last.text, redo: last)
    }
    func submit(_ value: String, redo: AIMessage? = nil, proactive: Bool = false) {
        guard settings.enabled else { return }
        // Sending as soon as the chat opens should join the same warm-up.
        // Interrupting or switching later still cancels both jobs.
        let needsVoice = (proactive ? settings.proactiveVoice : settings.read) && mayReadAloud(proactive: proactive)
        stop(keepingWarm: busy && (command == "warm" || (command == "both" && needsVoice)))
        if !proactive { pendingEvent = nil }
        lastTouch = instant
        autoTurn = proactive
        var user = redo ?? AIMessage(role: "user", text: value)
        let context = memory.context(actor, query: value, budget: 2200, excluding: redo?.id)
        if redo == nil && !proactive {
            let result = AITools.route(value, attachment: attachment)
            if result?.name == "安静陪伴" {
                settings.proactive = false
                settings.read = false
            }
            user.tool = result?.display ?? ""
            attachment = nil
            _ = memory.append(actor, user)
            reloadLog()
        }
        reply = ""
        turnID = user.id
        let rel = memory.relationship(actor)
        let age = Date().timeIntervalSince(rel.lastChat ?? .distantPast)
        let mood = age < 220 && rel.intensity > 0.25 ? rel.mood : "normal"
        var args: [String: Any] = [
            "text": value, "history": context.messages.map { ["role": $0.role, "text": $0.text] },
            "thread": thread.uuidString, "memories": context.memories, "summary": context.summary,
            "proactive": proactive, "epoch": epoch, "facts": user.tool, "mood": mood,
            "relationship": rel.turns > 12 ? "是熟悉的朋友，自然接话" : "",
            "speak": (proactive ? settings.proactiveVoice : settings.read) && mayReadAloud(proactive: proactive),
        ]
        if !user.tool.isEmpty { args["facts"] = user.tool + "。按结果简短回应，不得改写数值或声称额外操作。" }
        if ProcessInfo.processInfo.thermalState.rawValue >= 2 || ProcessInfo.processInfo.isLowPowerModeEnabled {
            args["parallel"] = false
        }
        if settings.gestures {
            AIActionCoordinator.play(actor, AIActionCoordinator.reaction(actor, "", "thinking", "normal"))
        }
        request("ask", args: args, interrupt: false)
    }
    func read(_ m: AIMessage) {
        guard voiceAllowed, settings.enabled else {
            problem = voiceReason
            return
        }
        stop()
        playingID = m.id
        if let data = savedAudio[m.id] {
            pcm = data
            allowAudio = true
            phase = "重播 AI 语音"
            playBuffered(final: true)
            return
        }
        request(
            "read", args: ["text": m.text, "style": m.voiceStyle.isEmpty ? "normal" : m.voiceStyle, "speak": true],
            interrupt: false)
    }
    func request(_ cmd: String, args: [String: Any] = [:], interrupt: Bool = true) {
        guard settings.enabled else {
            phase = "AI 已关闭"
            return
        }
        if interrupt { stop() }
        if cmd == "check" {
            checked = []
            stats.verification = ""
        }
        if cmd == "ask" { stats.sources = [] }
        command = cmd
        active = UUID().uuidString
        let o = room.opt(actor)
        var data = args
        data["actor"] = actor
        data["group"] = actor == "蕾米埃尔" ? Wardrobe.choice(actor).preferredVoice.rawValue : ""
        data["salutation"] = o.salutation
        data["levels"] = o.levels
        data["cmd"] = cmd
        data["job"] = active
        allowAudio = args["speak"] as? Bool == true
        if allowAudio {
            spokenLength = cmd == "read" ? (args["text"] as? String)?.count ?? 0 : 0
            frameRTF = 0
            previousPacketAt = 0
            worstPacketTime = 0
            openingDelay = 0
            speechBoundaries = 0
            idleForSpeech = 0
            partialSpeech = false
            tailReady = false
            rebuffer = false
            wholeSpeech = settings.waitForSpeech == true || instant < bufferUntil
            stats.speech = 0
            stats.playback = 0
            stats.duration = 0
            stats.generation = 0
            stats.synthesis = 0
        }
        problem = ""
        jobStart = instant
        lastUse = jobStart
        busy = true
        phase =
            [
                "ask": "在想怎么回答", "warm": "准备对话", "voice": "准备声音", "read": "合成中文语音", "check": "校验模型文件",
                "reset": "恢复默认人格", "rebuild": "整理知识索引",
            ][cmd] ?? "加载中"
        let token = active
        let timer = DispatchWorkItem { [weak self] in
            guard let self, self.active == token else { return }
            self.release()
            self.problem = "本地推理超时，已释放模型。可重新发送。"
        }
        timeout = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + (allowAudio ? 180 : 95), execute: timer)
        do { try engine.post(data, settings: settings) } catch { failed("无法启动 /usr/bin/python3 或读取本地引擎。") }
    }
    private func receive(_ value: [String: Any]) {
        let key = value["job"] as? String ?? ""
        let event = value["event"] as? String ?? ""
        let text = value["text"] as? String ?? ""
        func num(_ name: String) -> Double { (value[name] as? NSNumber)?.doubleValue ?? 0 }
        if event == "end", key == pendingWarm { pendingWarm = "" }
        if event == "status" {
            if !active.isEmpty && key != active { return }
            stats.chat = value["chat"] as? Bool == true
            stats.voice = value["voice"] as? Bool == true
            stats.parallel = value["parallel"] as? Bool == true
            stats.actor = value["actor"] as? String ?? ""
            stats.speaker = value["speaker"] as? String ?? ""
            stats.context = Int(num("context"))
            return
        }
        guard !key.isEmpty, key == active else { return }
        lastUse = instant
        switch event {
        case "phase": phase = text
        case "verified":
            checked.insert(value["model"] as? String ?? "")
            stats.verification = checked.count == 2 ? "两套模型 SHA-256 校验通过" : "聊天模型通过，正在校验语音"
        case "draft":
            spokenLength = max(spokenLength, text.count)
            phase = "正在回复"
            pendingReply = text
            reply = text
        case "answer":
            if temporary {
                reply = text
                pendingReply = ""
                stats.first = num("first")
                stats.rate = num("speed")
                stats.context = Int(num("context"))
                return
            }
            spokenLength = text.count
            tailReady = value["singleTail"] as? Bool == true
            let emotion = value["emotion"] as? String ?? "normal"
            let style = value["voice_style"] as? String ?? "normal"
            let r = AIActionCoordinator.reaction(actor, text, emotion, style)
            reaction = r
            if settings.gestures { AIActionCoordinator.play(actor, r) }
            var state = memory.relationship(actor)
            if !autoTurn {
                state.turns += 1
                state.familiarity = min(1, Double(state.turns) / 120)
                state.closeness = min(1, 0.5 * state.familiarity + room.opt(actor).levels[6] * 0.5)
                state.willingness = min(1, 0.5 * room.opt(actor).levels[8] + 0.25 + state.familiarity * 0.25)
                if let user = log.last(where: { $0.id == turnID }) {
                    let topic = String(user.text.prefix(24))
                    state.topics = Array(([topic] + state.topics.filter { $0 != topic }).prefix(4))
                }
            }
            state.intensity = (state.mood == emotion && state.intensity > 0.25) ? state.intensity * 0.47 : r.intensity
            state.mood = emotion
            state.lastChat = Date()
            memory.saveRelationship(actor, state)
            let response = AIMessage(
                role: "assistant", text: text, emotion: emotion, tool: autoTurn ? "主动陪伴" : (value["checked"] as? String ?? ""), voiceStyle: style)
            _ = memory.append(actor, response, learn: false)
            answerID = response.id
            playingID = response.id
            latest = response.id
            pendingReply = ""
            reply = text
            reloadLog()
            stats.first = num("first")
            stats.rate = num("speed")
            stats.tokens = Int(num("tokens"))
            stats.sources = value["sources"] as? [String] ?? []
            stats.context = Int(num("context"))
            phase = allowAudio ? "正在准备声音" : "可以聊天"
        case "audio":
            guard allowAudio, mayReadAloud(proactive: autoTurn), let b64 = value["pcm"] as? String, let data = Data(base64Encoded: b64),
                pcm.count + data.count < 24_000_000
            else {
                silence()
                return
            }
            if pcm.isEmpty {
                firstPacketAt = instant
                firstPacketSize = data.count
                stats.speech = firstPacketAt - jobStart
            } else if previousPacketAt > 0, offset == 0 {
                worstPacketTime = max(worstPacketTime, instant - previousPacketAt)
            }
            previousPacketAt = instant
            frameRTF = num("pacing")
            partialSpeech = value["pendingText"] as? Bool == true
            idleForSpeech = max(0, num("textIdle"))
            openingDelay = max(openingDelay, num("opening"))
            speechBoundaries = max(speechBoundaries, Int(num("boundaries")))
            spokenLength = max(spokenLength, Int(num("characters")))
            pcm.append(data)
            playBuffered(final: false)
        case "spoken":
            stats.duration = num("duration")
            stats.generation = num("elapsed")
            stats.synthesis = num("synthesis")
        case "notice": phase = text
        case "speechError", "error":
            if allowAudio {
                // Never save or replay an incomplete utterance. Keep the text job alive.
                speaker.stop()
                speaking = false
                allowAudio = false
                playingID = nil
                pcm = Data()
                offset = 0
            }
            problem = text
            if command == "check" { stats.verification = "校验未通过" }
        case "end":
            if (command == "warm" || command == "both") && problem.isEmpty && stats.actor == actor {
                stats.warmTime = instant - jobStart
            }
            timeout?.cancel()
            if allowAudio && mayReadAloud(proactive: autoTurn) && !pcm.isEmpty {
                playBuffered(final: true)
                if allowAudio, let id = playingID, let index = log.firstIndex(where: { $0.id == id }) {
                    let duration = Double(pcm.count) / 48000
                    log[index].duration = duration
                    memory.update(actor, log[index])
                    if !pressureLimited {
                        if savedAudio.count >= 8 { savedAudio.removeAll() }
                        savedAudio[id] = pcm
                    }
                }
            }
            busy = false
            active = ""
            turnID = nil
            pendingReply = ""
            if !speaker.isPlaying {
                speaker.stop()
                speaking = false
            }
            if !["rebuild", "reset"].contains(command) || !problem.isEmpty {
                phase = speaking ? "正在朗读" : (stats.chat ? "可以聊天" : "就绪")
            }
            if !problem.isEmpty && reply.isEmpty { reply = problem }
            sample()
            pcm = Data()
            offset = 0
        default: break
        }
    }

    // Long lines transition from 400 ms to 800 ms packets. A trimmed
    // opening can otherwise consume the remaining samples during this change.
    static func initialAudioLead(pacing: Double, characters: Int, boundaries: Int = 0,
                                 opening: Double = 0, lowPower: Bool = false) -> Double {
        let rate = pacing.isFinite && pacing > 0 ? pacing : 1.25
        // A first packet can contain just 60–630 ms after trimming. Even on a
        // short line, do not start on the first packet alone. The decoder can
        // transition from five to ten frames before the sentence ends.
        let minimum = characters >= 12 ? (lowPower ? 1.28 : 1.02) : (lowPower ? 0.94 : 0.72)
        let base = max(minimum, min(1.3, rate * 0.62 + 0.12))
        let remaining = Double(max(characters, 8)) / 4.6
        // Budget for a fresh reference prefill and clipped leading silence
        // at each semantic boundary. Very slow synthesis retains extra lead.
        let startup = opening.isFinite && opening > 0 ? opening : 1
        // The next phrase may start with more silence than the first one.
        // Reserve one extra delivery interval when crossing that boundary.
        let nextPhrase = min(3.3, max(lowPower ? 1.95 : 1.72, startup * 1.33 + 0.35, rate * 1.65))
        let transition = min(4, Double(max(0, boundaries))) * nextPhrase
        let lag = max(0, 1 - 1/rate) * remaining
        // A long run of packets can lose playable time to both trimming
        // and scheduling jitter, even at a sub-realtime *average* pace.
        // Ramp up from a short greeting to a full sentence. The budget for
        // restarting the acoustic model already protects multi-part replies.
        let span = min(1, max(0, Double(characters - 18) / 9))
        let load = min(1, max(0, (rate - 0.48) / 0.20))
        let reserve = lowPower ? 3.0 : 1.8 + 0.95 * load
        let continuous = base + span * max(0, reserve - base)
        return min(10, max(continuous, base + transition) + lag)
    }
    // A smooth single take does not pay the same reserve as a new acoustic
    // prompt or a slow machine. Use *both* the talker speed and the time
    // that real, post-trim PCM takes to reach the main queue. A 50 ms onset
    // is never treated as if the whole decoder packet had been audible.
    static func measuredLead(pacing: Double, delivered: Double, worstGap: Double,
                             characters: Int, boundaries: Int, opening: Double,
                             lowPower: Bool) -> Double {
        let fallback = initialAudioLead(pacing: max(pacing, delivered * 0.94), characters: characters,
                                        boundaries: boundaries, opening: opening, lowPower: lowPower)
        let rate = max(pacing, delivered)
        guard !lowPower, boundaries == 0, characters > 0, pacing > 0,
            delivered > 0, rate < 0.81, worstGap > 0, worstGap < 0.49 else { return fallback }
        let long = min(1, max(0, Double(characters - 16) / 24))
        let slow = min(1, max(0, (rate - 0.52) / 0.28))
        let extended = min(1, max(0, Double(characters - 45) / 25))
        let seconds = 0.66 + 0.21 * long + 0.28 * extended + slow * (0.29 + long * 0.72)
        // A fast opening can be followed by a much slower stretch when
        // the decoder moves from five to seven and then ten frames.
        // On a long take at ~0.65x, keep enough for that transition.
        let transition = long * (1.12 + min(1, slow * 2) * 1.2)
        return min(fallback, max(seconds, transition, worstGap * 1.6 + 0.19))
    }
    func playBuffered(final: Bool) {
        guard allowAudio, mayReadAloud(proactive: autoTurn), offset < pcm.count else { return }
        // An exceptional scheduling stall can still exhaust the node.
        // Finish the remaining synthesis before resuming instead of stuttering.
        if !final && rebuffer { return }
        if !final && offset == 0 {
            if wholeSpeech || ProcessInfo.processInfo.thermalState.rawValue >= 2 {
                wholeSpeech = true
                if phase != "正在合成整段语音" { phase = "正在合成整段语音" }
                return
            }
            // Decoder cadence excludes the one-time prompt and reference setup.
            // Wait for enough samples to cover the next chunk and projected lag.
            let seconds = Double(pcm.count) / 48000
            // Decoder timing omits codec, thread scheduling and quiet-frame
            // trimming. Observe actual delivery of the next playable samples.
            let added = Double(pcm.count - firstPacketSize) / 48000
            // A complete text answer can arrive while the opening is
            // still being synthesized. After that point the tail is queued
            // on the same worker. Reserve the split cost, not the duration
            // of the entire opening. If text lags, wait for actual tail PCM.
            guard !partialSpeech || (command == "ask" && answerID != nil && tailReady) else { return }
            let span = max(0, instant - firstPacketAt)
            let activeSpan = span - min(span * 0.4, idleForSpeech)
            let delivered = added >= 0.30 ? activeSpan / added : 0
            let lowPower = settings.mode == .eco || ProcessInfo.processInfo.isLowPowerModeEnabled
            var lead = Self.measuredLead(pacing: frameRTF, delivered: delivered, worstGap: worstPacketTime,
                                         characters: spokenLength, boundaries: speechBoundaries,
                                         opening: openingDelay, lowPower: lowPower || pressureLimited)
            if pressureLimited {
                // Ordinary memory warnings can last the whole session. If
                // supply keeps up, hold a larger reserve instead of waiting
                // for the last word. Critical pressure still releases at once.
                guard !partialSpeech, delivered > 0, frameRTF > 0,
                      max(delivered, frameRTF) < 0.94, worstPacketTime < 1.1 else { return }
                let short = !lowPower && speechBoundaries == 0 && (1...22).contains(spokenLength)
                    && max(delivered, frameRTF) < 0.67 && worstPacketTime < 0.36
                lead = max(lead, short ? 1.55 : 3.2 + min(1.6, Double(speechBoundaries) * 0.8))
            }
            guard seconds >= max(lead, idleForSpeech > 0 ? 3.5 : 0) else {
                if phase != "正在缓冲语音" { phase = "正在缓冲语音" }
                return
            }
        }
        do {
            if offset == 0 { Voice.shared.stop() }
            try speaker.enqueue(pcm.subdata(in: offset..<pcm.count), as: actor, volume: Voice.shared.outputVolume(actor))
            // The last audible sample can finish before the backend's EOS
            // event. Only a genuine restart warrants the 90-second fallback.
            if offset > 0 && rebuffer { bufferUntil = instant + 90 }
            if offset == 0 && !active.isEmpty { stats.playback = instant - jobStart }
            offset = pcm.count
            speaking = true
            phase = "正在朗读"
        } catch {
            silence()
            problem = "音频设备不可用。文字对话可以继续。"
        }
    }
    func silence() {
        if allowAudio && !active.isEmpty { try? engine.post(["cmd": "mute", "job": active]) }
        if speaker.isPlaying || speaking { speaker.stop() }
        speaking = false
        allowAudio = false
        offset = 0
        pcm = Data()
        if busy && (answerID != nil || command == "read") { stop() }
    }
    func stop(keepingWarm: Bool = false) {
        timeout?.cancel()
        if !pendingWarm.isEmpty {
            try? engine.post(["cmd": "stop", "job": pendingWarm])
            pendingWarm = ""
        }
        if keepingWarm { pendingWarm = active }
        else if !active.isEmpty { try? engine.post(["cmd": "stop", "job": active]) }
        speaker.stop()
        speaking = false
        pendingReply = ""
        busy = false
        active = ""
        turnID = nil
        playingID = nil
        answerID = nil
        offset = 0
        pcm = Data()
        allowAudio = false
        temporary = false
        autoTurn = false
        phase = stats.chat ? "可以聊天" : settings.enabled ? "按需加载" : "AI 已关闭"
    }
    func release() {
        stop()
        engine.close()
        pressureLimited = false
        savedAudio.removeAll()
        stats = AIStats()
        phase = settings.enabled ? "模型已释放" : "AI 已关闭"
    }
    func failed(_ text: String) {
        release()
        problem = text
        phase = "连接中断"
    }
    func sample() {
        guard engine.running else { return }
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        let bytes = proc_pidinfo(engine.pid, PROC_PIDTASKINFO, 0, &info, size)
        if bytes == size {
            stats.memory = Double(info.pti_resident_size) / 1_048_576
            stats.peak = max(stats.peak, stats.memory)
        }
    }
    func privacyChange() {
        if busy || speaking { stop() }
        savedAudio.removeAll()
        clearPresentation()
        reloadLog()
    }
    func touched(_ name: String, count: Int) {
        lastTouch = instant
        guard actor == name, settings.enabled, count >= 2 else { return }
        relationship.mood = actor == "蕾米埃尔" ? "tease" : "shy"
        relationship.lastChat = Date()
        relationship.intensity = 0.55
        memory.saveRelationship(actor, relationship)
    }
    func checkMode() {
        if room.invisible || room.prefs.paused {
            if busy || speaking { stop() }
            AIPanel.shared.dismiss()
        } else if !mayReadAloud(proactive: autoTurn) && (speaking || allowAudio) {
            silence()
        }
    }
    func pulse() {
        guard settings.enabled else { return }
        checkMode()
        if engine.running {
            if !busy && !speaking && instant - lastUse > settings.mode.timeout {
                release()
            } else if busy || room.page == .localAI {
                sample()
            }
        }
        if currentMood == "平静" && relationship.mood != "normal" { relationship.mood = "normal" }
        let focus = Study.shared.focusing
        if settings.proactive && focus != priorFocus { pendingEvent = focus ? "focus" : "rest" }
        priorFocus = focus
        guard settings.proactive else {
            pendingEvent = nil
            return
        }
        if pendingEvent != nil || instant - lastProactiveCheck >= 60 {
            lastProactiveCheck = instant
            tryProactive()
        }
    }
    func proactiveAllowed(_ now: Date, event: String) -> Bool {
        let c = Calendar.current
        let hour = c.component(.hour, from: now)
        let a = settings.quietStart
        let b = settings.quietEnd
        let quiet = a == b ? false : a < b ? (a..<b).contains(hour) : hour >= a || hour < b
        let sameDay = c.isDate(now, inSameDayAs: settings.lastAuto)
        return settings.enabled && settings.proactive && !quiet && !room.invisible && !room.prefs.paused
            && room.prefs.mode == "正常" && (!Study.shared.focusing || event == "focus")
            && (!sameDay || settings.times < settings.daily) && !busy && !speaking && !FlowHub.shared.isBusy
            && now.timeIntervalSince(settings.lastAuto) >= Double(max(15, settings.cooldown)) * 60
            && instant - lastTouch > 30 && Voice.shared.nowActor == nil && input.isEmpty
    }
    func tryProactive(now: Date = Date()) {
        let hour = Calendar.current.component(.hour, from: now)
        var topic = pendingEvent
        pendingEvent = nil
        if topic == nil && (6...10).contains(hour) { topic = "morning" }
        if topic == nil && (hour >= 22 || hour < 5) { topic = "night" }
        if topic == nil && settings.taskConsent {
            let tasks = Study.shared.notebook.memos.filter {
                $0.kind == .todo && Calendar.current.isDate($0.visible, inSameDayAs: now)
            }
            if !tasks.isEmpty && tasks.allSatisfy(\.done) { topic = "done" }
        }
        if topic == nil && settings.history && settings.remember && !settings.pauseMemory
            && relationship.topics.contains(where: { $0.contains("明天") && $0.contains("考") }),
            let date = relationship.lastChat, Calendar.current.isDate(date, inSameDayAs: now)
        {
            topic = "exam"
        }
        guard let event = topic, proactiveAllowed(now, event: event), settings.companions.contains(actor),
            room.prefs.active.contains(actor), let pet = room.controller?.pets[actor],
            !pet.moving, !pet.pressed, instant - pet.lastAction > 15,
            let map = AIActionCoordinator.profile(actor)["proactive"] as? [String: String], let prompt = map[event]
        else { return }
        let o = room.opt(actor)
        guard o.levels[8] > 0 && o.levels[1] > 0 else { return }
        let factor = 1.55 - 0.5 * o.levels[8] - 0.35 * o.levels[1] - 0.12 * relationship.willingness
        guard now.timeIntervalSince(settings.lastAuto) >= Double(settings.cooldown) * 60 * max(1, factor) else {
            return
        }
        let stamp = Study.shared.key(now) + "-" + event
        guard settings.lastDate != stamp else { return }
        settings.times = (Calendar.current.isDate(settings.lastAuto, inSameDayAs: now) ? settings.times : 0) + 1
        settings.lastDate = stamp
        settings.lastAuto = now
        let goal = event == "focus" && settings.focusConsent ? String(Study.shared.notebook.goal.prefix(60)) : ""
        let state =
            [
                "morning": "早晨", "night": "夜深了", "focus": "开始专注", "rest": "刚结束一轮专注", "done": "今天的待办全部完成",
                "exam": "提到明天要考试",
            ][event] ?? ""
        let outfit = Wardrobe.choice(actor).title
        AIPanel.shared.show(actor, passive: true)
        submit("当前\(hour)点，\(state)。\(goal) 你穿着\(outfit)。\(prompt)。只说一句。", proactive: true)
    }
}
