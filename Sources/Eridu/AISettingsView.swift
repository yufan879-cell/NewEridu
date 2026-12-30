import SwiftUI
import UniformTypeIdentifiers

struct AISettingsView: View {
    @ObservedObject var hub = AIHub.shared
    @ObservedObject var r = room
    @ObservedObject var db = AIMemory.shared
    @Environment(\.dismiss) var dismiss
    @LocalRoomState private var confirm = ""
    @LocalRoomState private var memory = false
    @LocalRoomState private var editor = ""
    @LocalRoomState private var example = ""
    @LocalRoomState private var chatSize = "检查中"
    @LocalRoomState private var voiceSize = "检查中"
    var compact = false
    private var who: String { hub.actor }
    private var stats: AIStats { hub.stats }
    private var cfg: Binding<AISettings> { $hub.settings }
    private func size(_ url: URL) -> String {
        guard let attr = try? fm.attributesOfItem(atPath: url.path), let n = attr[.size] as? NSNumber else {
            return "未找到"
        }
        return ByteCountFormatter.string(fromByteCount: n.int64Value, countStyle: .file)
    }
    private func reload() {
        chatSize = size(URL(fileURLWithPath: hub.settings.chat))
        let dir = URL(fileURLWithPath: hub.settings.tts)
        let sizes = ["model.safetensors", "speech_tokenizer/model.safetensors"].compactMap { p in
            (try? fm.attributesOfItem(atPath: dir.appendingPathComponent(p).path)[.size] as? NSNumber)?.int64Value
        }
        voiceSize =
            sizes.count == 2 ? ByteCountFormatter.string(fromByteCount: sizes.reduce(0, +), countStyle: .file) : "缺少权重"
    }
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                if compact { Text("对话设置").font(.title2.bold()) }
                Picker("当前角色", selection: Binding(get: { who }, set: { hub.choose($0, warm: false) })) {
                    ForEach(roster, id: \.self) { Text($0).tag($0) }
                }.frame(width: 170)
                Spacer()
                Toggle("启用本地 AI", isOn: cfg.enabled).toggleStyle(.switch)
                if compact { Button("完成") { dismiss() }.keyboardShortcut(.cancelAction) }
            }
            ScrollView {
                VStack(spacing: 14) {
                    if !hub.problem.isEmpty { Text(hub.problem).foregroundStyle(.orange).textSelection(.enabled) }
                    if compact { persona }
                    models
                    if !compact { persona }
                    privacy
                    proactive
                }.padding(2)
            }
        }
        .onAppear {
            hub.begin()
            hub.sample()
            reload()
        }
        .sheet(isPresented: $memory) { AIMemoryView(actor: who) }
        .sheet(isPresented: Binding(get: { !editor.isEmpty }, set: { if !$0 { editor = "" } })) {
            AIProfileEditor(actor: who, folder: editor)
        }
        .alert(
            confirm + "？", isPresented: Binding(get: { !confirm.isEmpty }, set: { if !$0 { confirm = "" } }),
            presenting: confirm
        ) { op in
            Button("取消", role: .cancel) {}
            Button("确认", role: .destructive) {
                if op == "恢复默认人格" {
                    hub.resetPersona()
                } else if op == "清空全部聊天记录" {
                    hub.resetConversation { db.clearHistory() }
                } else if op == "清空 AI 个人数据" {
                    hub.wipe()
                }
            }
        } message: { op in
            if op == "恢复默认人格" {
                Text("将恢复这位角色的人格文件、九项性格设置和称呼。")
            } else if op == "清空全部聊天记录" {
                Text("删除八位角色的所有会话及随会话自动提取的记忆。")
            } else {
                Text("将删除 AI 对话、记忆、编辑过的人格与知识库、缓存和 AI 设置。保留模型、原声、文件站、学习、日记和其他桌宠配置。")
            }
        }
    }

    func status(_ caption: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(caption).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 13, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(
                0.75)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    @ViewBuilder private var knowledgeCount: some View {
        let url = aiHome.appendingPathComponent("Knowledge/Reports/" + who + ".json")
        if ordinaryAsset(url, upTo: 2_000_000), let bytes = try? Data(contentsOf: url),
            let json = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
            json["actor"] as? String == who, let counts = json["counts"] as? [String: Int]
        {
            let issues = (json["excluded"] as? [Any])?.count ?? 0
            HStack {
                status("知识卡", String(counts["facts"] ?? 0))
                status("示例对话", String(counts["examples"] ?? 0))
                status("可检索字幕", String(counts["voice"] ?? 0))
                status("待复核", String(issues))
            }.padding(.vertical, 4)
        }
        if who == "大挽昼" {
            Text("中文朗读采用本机艾尔妲目录的 AdultSunbringer 录音。剧情字幕归属仍待复核，暂不用于对话检索。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private var models: some View {
        Board {
            HStack {
                Label("本地模型", systemImage: "cpu").font(.headline)
                Spacer()
                Text(hub.phase).font(.caption).foregroundStyle(.secondary)
            }
            Picker("运行方式", selection: cfg.mode) {
                ForEach(AIMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            Text(
                hub.settings.mode == .eco
                    ? "发消息时加载，空闲 75 秒后释放，语音按需加载。"
                    : hub.settings.mode == .fast ? "保留模型预热，尝试并行合成，内存占用与功耗更高。" : "打开聊天时预热，语音按需加载，空闲 8 分钟后释放。"
            )
            .font(.caption).foregroundStyle(.secondary)
            path(true)
            path(false)
            Divider()
            HStack {
                status("聊天模型", stats.chat ? stats.actor + " · 就绪" : "未载入")
                status("语音模型", stats.voice ? stats.speaker + " · 就绪" : "未载入")
                status("上下文", "\(stats.context) / 3072")
                status("常驻内存", String(format: "%.0f MiB", stats.memory))
            }
            HStack {
                status("生成速度", stats.rate > 0 ? String(format: "%.1f tok/s", stats.rate) : "—")
                status("模型首字", measure(stats.first))
                status("首包语音", measure(stats.speech))
                status("提交播放", measure(stats.playback))
            }
            HStack {
                Button("校验完整性") { hub.request("check") }
                Button("重新加载") {
                    hub.release()
                    hub.warm()
                }
                Button("释放内存") { hub.release() }
                if hub.busy || hub.speaking { Button("停止") { hub.stop() } }
            }.disabled(!hub.settings.enabled)
            if !stats.verification.isEmpty { Text(stats.verification).font(.caption) }
            if stats.chat || stats.voice {
                HStack {
                    Text("进程峰值采样 " + String(format: "%.0f MiB", stats.peak))
                    Spacer()
                    if stats.warmTime > 0 {
                        Text(String(format: "准备 %.0f ms", stats.warmTime * 1000))
                            .help("最近一次准备当前角色的用时。高性能模式可包含声音预热。")
                    }
                    if stats.voice { Text(stats.parallel ? "尝试分句并行" : "按顺序合成") }
                    if stats.duration > 0 && stats.synthesis > 0 {
                        Text(String(format: "合成 %.1f 秒 · 语音 %.1f 秒", stats.synthesis, stats.duration))
                            .help("合成用时包含朗读时按需载入的模型，不含对话生成和预热。")
                    }
                }.font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            HStack {
                TextField("输入一句话测试当前角色", text: $example)
                Button("文字测试") {
                    let value = example.isEmpty ? "早上好，你想聊什么？" : example
                    example = ""
                    hub.tryText(value)
                }.disabled(!hub.settings.enabled)
                Button("试听声音") { hub.testVoice() }.disabled(!aiVoices.contains(who) || !hub.settings.enabled)
            }
            if !hub.reply.isEmpty { Text(verbatim: hub.reply).textSelection(.enabled).lineLimit(6) }
            Text("使用本机 Qwen 模型。语音只合成中文，日配保留游戏原声。值班室静音、专注与会议状态下不自动朗读。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    func measure(_ value: Double) -> String { value > 0 ? String(format: "%.2f 秒", value) : "—" }
    func path(_ chat: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(chat ? "Qwen3.5-4B · Q4_K_M" : "Qwen3-TTS · 0.6B Base").bold()
                Text(chat ? chatSize : voiceSize).foregroundStyle(.secondary)
                Spacer()
                Button(chat ? "选择模型" : "选择目录") { choose(chat) }
                Button(chat ? "加载对话" : "加载声音") { hub.request(chat ? "warm" : "voice") }
                    .disabled(!hub.settings.enabled || (!chat && !aiVoices.contains(who)))
            }
            Text(verbatim: chat ? hub.settings.chat : hub.settings.tts).font(.caption).foregroundStyle(.secondary)
                .textSelection(.enabled).lineLimit(2).truncationMode(.middle)
        }
    }
    private func choose(_ chat: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = chat
        panel.directoryURL = AISettings.downloads
        panel.allowsMultipleSelection = false
        if chat { panel.allowedContentTypes = [UTType(filenameExtension: "gguf") ?? .data] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if chat {
            hub.settings.chat = (url.hasDirectoryPath ? url.appendingPathComponent("Qwen3.5-4B-Q4_K_M.gguf") : url).path
        } else {
            hub.settings.tts = url.path
        }
        reload()
    }
    private var persona: some View {
        Board {
            Label(who + " · 人格与知识", systemImage: "sparkles").font(.headline)
            HStack {
                Text("称呼我")
                TextField(
                    "称呼",
                    text: Binding(
                        get: { r.opt(who).salutation },
                        set: { r.prefs.options[who]?.salutation = String($0.prefix(20)) }))
                Button("编辑人格") { editor = "Profiles" }
                Button("恢复默认") { confirm = "恢复默认人格" }.disabled(!hub.settings.enabled)
            }
            Text(AIActionCoordinator.profile(who)["persona"] as? String ?? "").font(.callout).foregroundStyle(
                .secondary
            ).textSelection(.enabled)
            DisclosureGroup("性格与习惯 · 下一轮生效") {
                ForEach(
                    Array(["活跃程度", "主动闲聊", "移动频率", "待机动作", "表情幅度", "搞怪程度", "亲近程度", "睡觉频率", "主动互动"].enumerated()),
                    id: \.offset
                ) { i, label in
                    HStack {
                        Text(label).frame(width: 78, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { r.opt(who).levels[i] }, set: { r.prefs.options[who]?.levels[i] = $0 }), in: 0...1
                        )
                        Text("\(Int(r.opt(who).levels[i]*100))%").frame(width: 44).monospacedDigit()
                    }
                }
            }
            HStack {
                Button("知识与对话示例") { editor = "Knowledge" }
                Button("重建索引") { hub.request("rebuild") }.disabled(!hub.settings.enabled)
                Spacer()
                Toggle("动作与表情", isOn: cfg.gestures)
            }
            knowledgeCount
            if !stats.sources.isEmpty {
                Text("本轮参考  " + stats.sources.joined(separator: "  ·  ")).font(.caption).foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if aiVoices.contains(who) {
                Toggle("自动朗读 AI 中文回复", isOn: cfg.read)
                Toggle("完整合成后播放", isOn: Binding(
                    get: { hub.settings.waitForSpeech == true },
                    set: { hub.settings.waitForSpeech = $0 }
                ))
                Text(hub.settings.waitForSpeech == true
                    ? "下一条语音会等整段合成完再开口，文字照常显示。适合电脑忙的时候。"
                    : "自动调整缓冲，短句尽早开口。若发生断音，接下来 90 秒会等整段合成完再播放。")
                    .font(.caption).foregroundStyle(.secondary)
                if !hub.voiceAllowed { Text(hub.voiceReason).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
    private var privacy: some View {
        Board {
            Label("桌面气泡", systemImage: "text.bubble").font(.headline)
            HStack {
                Toggle("固定气泡", isOn: cfg.pinned)
                Spacer()
                Stepper("空闲 \(Int(hub.settings.seconds)) 秒后收起", value: cfg.seconds, in: 10...300, step: 5)
                    .disabled(hub.settings.pinned).fixedSize()
            }
            Text("输入中、朗读时和指针停留期间不会自动收起。").font(.caption).foregroundStyle(.secondary)
            Divider()
            Label("会话与记忆", systemImage: "lock.fill").font(.headline)
            Toggle("在这台 Mac 上保留会话历史", isOn: cfg.history)
            if !hub.settings.history { Text("临时会话仅保留在内存。旧历史仍在磁盘，可重新开启或清空。").font(.caption) }
            Toggle("记住我说过的长期事实", isOn: cfg.remember).disabled(!hub.settings.history)
            Toggle("暂停新增记忆", isOn: cfg.pauseMemory).disabled(!hub.settings.remember || !hub.settings.history)
            Text("私人记忆仅供当前角色使用。跨角色资料需要你明确设为共享。聊天和声音均在本机处理。").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("管理记忆") { memory = true }
                Button("清空全部聊天记录") { confirm = "清空全部聊天记录" }
                Button("清空 AI 个人数据", role: .destructive) { confirm = "清空 AI 个人数据" }
            }
        }
    }
    var proactive: some View {
        Board {
            Label("主动陪伴", systemImage: "moon.stars").font(.headline)
            Toggle("允许当前聊天对象在桌面值班时主动说话", isOn: cfg.proactive)
            if hub.settings.proactive {
                Toggle("主动消息也使用中文语音", isOn: cfg.proactiveVoice)
                Toggle("允许使用我设置的专注目标", isOn: cfg.focusConsent)
                Toggle("允许检查今天的待办是否全部完成", isOn: cfg.taskConsent)
                HStack {
                    Stepper("至少间隔 \(hub.settings.cooldown) 分钟", value: cfg.cooldown, in: 15...480, step: 15)
                    Spacer()
                    Stepper("每天至多 \(hub.settings.daily) 次", value: cfg.daily, in: 1...12)
                }
                HStack {
                    Text("免打扰")
                    Picker("从", selection: cfg.quietStart) { ForEach(0..<24, id: \.self) { Text("\($0) 时").tag($0) } }
                    Picker("到", selection: cfg.quietEnd) { ForEach(0..<24, id: \.self) { Text("\($0) 时").tag($0) } }
                }
                Text("起止相同则不按时段静音。会议、游戏、隐藏或暂停时不打扰。专注期间仅在开始时允许一句文字鼓励。").font(.caption).foregroundStyle(.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), alignment: .leading) {
                    ForEach(roster, id: \.self) { name in
                        Toggle(
                            name,
                            isOn: Binding(
                                get: { hub.settings.companions.contains(name) },
                                set: { on in
                                    if on {
                                        hub.settings.companions.append(name)
                                    } else {
                                        hub.settings.companions.removeAll { $0 == name }
                                    }
                                }))
                    }
                }
            }
        }
    }
}

private struct AIProfileEditor: View {
    let actor: String, folder: String
    @ObservedObject var hub = AIHub.shared
    @Environment(\.dismiss) private var dismiss
    @LocalRoomState private var text = ""
    @LocalRoomState private var error = ""
    var target: URL { aiHome.appendingPathComponent(folder + "/" + actor + ".json") }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(actor + (folder == "Profiles" ? "的人格档案" : "的知识与原创对话")).font(.headline)
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存并重建") { save() }.keyboardShortcut(.defaultAction).disabled(text.isEmpty)
            }
            Text("编辑本机副本。保留 actor 与条目 id，重复 id 和冲突内容会被标记。").foregroundStyle(.secondary)
            TextEditor(text: $text).font(.system(.body, design: .monospaced)).disableAutocorrection(true)
            Text(error.isEmpty ? target.path : error).font(.caption).foregroundStyle(
                error.isEmpty ? Color.secondary : .orange
            ).textSelection(.enabled)
        }.padding(18).frame(width: 640, height: 520)
            .onAppear {
                let src =
                    fm.fileExists(atPath: target.path)
                    ? target : resources.appendingPathComponent("AI/" + folder + "/" + actor + ".json")
                if ordinaryAsset(src, upTo: 4 * 1024 * 1024) {
                    text = (try? String(contentsOf: src, encoding: .utf8)) ?? ""
                }
            }
    }
    func save() {
        let data = Data(text.utf8)
        guard data.count < 2_000_000, let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            dict["actor"] as? String == actor
        else {
            error = "请检查 JSON 格式、角色名和文件大小。"
            return
        }
        if folder == "Profiles" {
            guard let prompt = dict["persona"] as? String,
                (1...420).contains(prompt.trimmingCharacters(in: .whitespacesAndNewlines).count)
            else {
                error = "persona 需要 1 至 420 字。"
                return
            }
        } else {
            guard dict["facts"] is [[String: Any]], dict["examples"] is [[String: Any]] else {
                error = "需要 facts 与 examples 数组。"
                return
            }
        }
        do {
            try data.write(to: target, options: .atomic)
            hub.privacyChange()
            if hub.settings.enabled { hub.request("rebuild") }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
