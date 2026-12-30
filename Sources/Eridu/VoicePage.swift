import SwiftUI
import UniformTypeIdentifiers

private typealias VoiceState<T> = SwiftUI.State<T>

/// Previewing an actor from the sound pack does not change the desktop roster.
struct VoicePage: View {
    let name: String
    var selectActor: ((String) -> Void)? = nil
    @ObservedObject private var voice = Voice.shared
    @VoiceState private var audition: String?
    @VoiceState private var problem: String?

    var body: some View {
        let connected = VoiceLibrary.root != nil
        let actor = connected ? audition ?? (name == samplePet && voice.lines(name).isEmpty ? "千夏" : name) : name
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                VoiceButton()
                if connected {
                    Label("八人语音包已连接", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.secondary).font(.callout)
                    Spacer(minLength: 0)
                    Picker("试听角色", selection: Binding(get: { actor }, set: { audition = $0 })) {
                        if !roster.contains(name) { Text(name).tag(name) }
                        ForEach(roster, id: \.self) { Text($0).tag($0) }
                    }
                    .frame(width: 168).help("只切换收藏馆中的录音，不改变桌面角色")
                    Button("断开连接") {
                        do {
                            try VoiceLibrary.disconnect()
                            audition = nil
                        } catch { problem = error.localizedDescription }
                    }
                    .help("保留本机语音包、收藏和编辑记录，再次导入同一包即可恢复连接")
                } else {
                    Text(LocalLibrary.active != nil && !voice.lines("千夏").isEmpty ? "正在使用本地角色库中的语音索引。" : "未连接八人语音包，可单独添加录音。").foregroundStyle(.secondary).font(.callout)
                }
            }
            Divider()
            VoiceCatalogPage(name: actor, selectActor: { target in
                if connected && (roster.contains(target) || target == name) {
                    audition = target
                } else {
                    selectActor?(target)
                }
            })
            .id(actor).id(connected)
        }
        .alert("未能断开语音包", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(problem ?? "") }
    }
}

/// All navigation remains in the host window. Only content editing opens a sheet.
private struct VoiceCatalogPage: View {
    let name: String
    var selectActor: ((String) -> Void)? = nil
    @ObservedObject private var voice = Voice.shared
    @VoiceState private var search = ""
    @VoiceState var mode = "全部"
    @VoiceState private var group: RemielleSource?
    @VoiceState private var event = "所有事件"
    @VoiceState var options = false
    @VoiceState var located = Optional<String>.none
    @VoiceState private var editing: VoiceEdit?
    @VoiceState private var reset: VoiceLine?
    private var modes: [String] {
        ["全部", "常用互动"] + (Voice.hasPoseCues(name) ? ["图鉴配音"] : [])
            + ["收藏", "最近", "双语", "补全台词", "声音片段", "缺配音", "禁播", "已编辑"]
    }

    private func filtered(_ all: [VoiceLine]) -> [VoiceLine] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        var rows = all
        switch mode {
        case "常用互动": rows = rows.filter { !voice.events(name, $0, voice.language).isEmpty }
        case "图鉴配音": rows = rows.filter { !Voice.poseLabels(name, id: $0.id, locale: voice.language).isEmpty }
        case "收藏": rows = rows.filter { voice.isStarred(name, $0.id) }
        case "最近":
            let byID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            var seen = Set<String>()
            rows = voice.recent(name).compactMap { seen.insert($0).inserted ? byID[$0] : nil }
        case "双语": rows = rows.filter { $0.zh != nil && $0.ja != nil }
        case "补全台词":
            rows = rows.filter { row in [row.zh, row.ja].compactMap { $0 }.contains { $0.captionSource != nil && !$0.isSound } }
        case "听辨待核": rows = rows.filter { $0.zh?.captionSource == mode || $0.ja?.captionSource == mode }
        case "中日差异": rows = rows.filter { $0.captionNote != nil }
        case "声音片段": rows = rows.filter { $0.zh?.isSound == true || $0.ja?.isSound == true }
        case "缺配音": rows = rows.filter { $0.zh == nil || $0.ja == nil }
        case "禁播": rows = rows.filter { voice.isDenied(name, $0.id, "zh") || voice.isDenied(name, $0.id, "ja") }
        case "已编辑": rows = rows.filter { voice.edited(name, row: $0) }
        default: break
        }
        if event != "所有事件" {
            rows = rows.filter { voice.events(name, $0, voice.language).contains(event) || $0.category == event }
        }
        if let group { rows = rows.filter { $0.sourceGroup == group } }
        if !text.isEmpty {
            rows = rows.filter { row in
                row.matches(text) || Voice.poseLabels(name, id: row.id, locale: voice.language).contains { $0.contains(text) }
            }
        }
        return rows
    }

    var body: some View {
        let all = voice.lines(name)
        let target = located.flatMap { id in all.first { $0.id == id } }
        let results = target.map { [$0] } ?? filtered(all)
        VStack(alignment: .leading, spacing: 12) {
            header(all)
            if target == nil, name == "蕾米埃尔", !all.isEmpty {
                HStack {
                    Picker("录音来源", selection: $group) {
                        Text("全部").tag(nil as RemielleSource?)
                        ForEach(RemielleSource.allCases, id: \.self) { g in
                            Text(g.title).tag(Optional(g))
                        }
                    }.pickerStyle(.segmented).frame(width: 348)
                    Spacer()
                    Text("互动优先使用「\(voice.preferredSource()?.title ?? "本体")」组 · 手动绑定优先")
                        .foregroundStyle(.secondary).font(.caption)
                }
            }
            if options { controls }
            if let problem = voice.indexError(name) {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            if target == nil, name == "千夏", let egg = all.first(where: \.isEgg), egg.ja == nil {
                HStack(spacing: 8) {
                    Image(systemName: "pin.fill").foregroundStyle(.tint)
                    Text("「讨厌」中文已核对 · 日文原声缺失，日配只做动作。").font(.callout)
                    Spacer(minLength: 0)
                    Button("补入日语原声") { editing = VoiceEdit(row: egg, locale: "ja") }
                }
                .padding(10).background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
            }
            if let target { detailBar(target) } else { searchBar(all) }
            if all.isEmpty {
                ContentUnavailableView {
                    Label("暂无\(name)的录音", systemImage: "waveform.slash")
                } description: {
                    Text("角色继续使用动作和文字气泡。导入原声后可编辑字幕、补齐另一种配音，并绑定互动。")
                } actions: {
                    Button("添加第一条录音") { editing = VoiceEdit(row: nil, locale: voice.language) }
                        .buttonStyle(.borderedProminent)
                }
            } else if results.isEmpty {
                ContentUnavailableView(
                    "没有匹配的录音", systemImage: "text.magnifyingglass",
                    description: Text("可更换筛选条件，或搜索字幕、文件名和游戏事件。"))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(results) { row in
                            VoiceEntry(
                                name: name, row: row, showDate: mode == "最近",
                                locate: target == nil ? { located = row.id } : nil,
                                edit: { editing = VoiceEdit(row: row, locale: $0) }, reset: { reset = row },
                                expanded: target != nil
                            )
                            .padding(8)
                            Divider().opacity(0.6)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(target?.id ?? name)
            }
            footer(all: all, visible: results.count)
        }
        .sheet(item: $editing) { item in
            VoiceEditPane(name: name, row: item.row, locale: item.locale)
        }
        .confirmationDialog(
            "恢复这条语音的原始信息？", isPresented: Binding(get: { reset != nil }, set: { if !$0 { reset = nil } }),
            presenting: reset
        ) { row in
            Button(row.kind == "custom" ? "从收藏馆移除" : "恢复原始记录", role: .destructive) {
                voice.resetChanges(name, row: row)
            }
        } message: { _ in
            Text("移除此条的自定义字幕与补充录音关联。原素材和导入的本地副本都会保留。")
        }
        .onChange(of: name) { _, _ in
            mode = "全部"
            group = nil
            event = "所有事件"
            search = ""
            located = nil
        }
    }

    // Locating a clip preserves search text, category and costume filters for the return trip.
    private func detailBar(_ row: VoiceLine) -> some View {
        HStack(spacing: 12) {
            Button { located = nil } label: {
                Label("返回列表", systemImage: "chevron.left")
            }
            Text("台词详情").font(.headline)
            Spacer()
            ForEach(Voice.locales, id: \.self) { locale in
                if let clip = row[locale] {
                    Button {
                        if let url = voice.file(clip, name) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    } label: {
                        Label(locale == "zh" ? "中文文件" : "日语文件", systemImage: "folder")
                    }.help("在访达中显示 " + clip.fileName)
                }
            }
            Button { voice.stop() } label: { Label("停止", systemImage: "stop.fill") }
                .disabled(voice.nowPlaying == nil)
        }
    }

    private func header(_ rows: [VoiceLine]) -> some View {
        let zh = rows.filter { $0.zh != nil }.count
        let ja = rows.filter { $0.ja != nil }.count
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.title2.weight(.semibold)).lineLimit(1)
                Text("\(zh + ja) 段原声   ·   中文 \(zh)   日语 \(ja)")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer(minLength: 0)
            Picker("配音", selection: $voice.language) {
                Text("中文").tag("zh")
                Text("日语").tag("ja")
            }.labelsHidden().pickerStyle(.segmented).frame(width: 118)
            Button {
                voice.muted.toggle()
            } label: {
                Image(systemName: voice.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 17)
            }.help(voice.muted ? "恢复桌宠声音" : "仅静音桌宠")
            Button {
                options.toggle()
            } label: {
                Label("设置", systemImage: "slider.horizontal.3")
            }.help("调整音量、字幕、主动语音频率和活泼模式的随机对白范围")
            Button {
                editing = VoiceEdit(row: nil, locale: voice.language)
            } label: {
                Label("添加录音", systemImage: "plus")
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                HStack(spacing: 7) {
                    Text("总音量")
                    Slider(value: $voice.volume, in: 0...1)
                    Text(voice.volume.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
                }
                HStack(spacing: 7) {
                    Text("角色音量")
                    Slider(
                        value: Binding(get: { voice.characterVolume(name) }, set: { voice.setVolume(name, $0) }),
                        in: 0...1)
                    Text(voice.characterVolume(name).formatted(.percent.precision(.fractionLength(0))))
                        .monospacedDigit()
                }
                Toggle("均衡音量", isOn: $voice.balance)
            }
            HStack(spacing: 14) {
                Picker(
                    "主动语音", selection: Binding(get: { voice.frequency(name) }, set: { voice.setFrequency(name, $0) })
                ) {
                    ForEach(Voice.frequencies.indices, id: \.self) { i in Text(Voice.frequencies[i]).tag(i) }
                }
                Picker("字幕", selection: $voice.captions) {
                    ForEach(["zh", "ja", "match", "both", "none"], id: \.self) { code in
                        Text(Voice.subtitleNames[code] ?? code).tag(code)
                    }
                }
                Toggle("纯动作", isOn: $voice.silent)
            }
            HStack(spacing: 12) {
                Picker("活泼模式随机对白", selection: Binding(
                    get: { voice.livelyStarsOnly(name) },
                    set: { voice.setLivelyStarsOnly(name, $0) }
                )) {
                    Text("全部台词（含剧情）").tag(false)
                    Text("仅星标收藏").tag(true)
                }.pickerStyle(.segmented).fixedSize()
                let count = voice.conversation(name, locale: voice.language).count
                Text(count > 0 ? "可选 \(count) 条" : "暂无可用对白，角色会继续做动作")
                    .foregroundStyle(.secondary).font(.caption)
            }
            Text("正常、活泼模式下，点角色或演示动作能听到回应。活泼模式会轮播动作。选「仅互动」可关闭主动对白，选「纯动作」可同时关闭录音和字幕。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .controlSize(.small).padding(12)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
    }

    private func searchBar(_ rows: [VoiceLine]) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(Voice.hasPoseCues(name) ? "搜索台词、动作、文件名或原编号" : "搜索中日字幕、录音文件或事件", text: $search)
                    .textFieldStyle(.plain)
                if !search.isEmpty {
                    Button {
                        search = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }.buttonStyle(.plain)
                }
            }.padding(.vertical, 6).padding(.horizontal, 9)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            Picker("范围", selection: $mode) {
                ForEach(modes, id: \.self) { Text($0).tag($0) }
                if rows.contains(where: { $0.zh?.captionSource == "听辨待核" || $0.ja?.captionSource == "听辨待核" }) {
                    Text("听辨待核").tag("听辨待核")
                }
                if rows.contains(where: { $0.captionNote != nil }) {
                    Text("中日差异").tag("中日差异")
                }
            }.labelsHidden().frame(width: 106)
            Picker("类型", selection: $event) {
                Text("所有事件").tag("所有事件")
                Section("互动") {
                    ForEach(Voice.events + (name == "千夏" ? ["讨厌"] : []), id: \.self) { Text($0).tag($0) }
                }
                Section("来源") {
                    ForEach(Set(rows.map(\.category)).sorted(), id: \.self) { Text($0).tag($0) }
                }
            }.labelsHidden().frame(width: 124)
            Button {
                voice.stop()
            } label: {
                Label("停止", systemImage: "stop.fill")
            }
            .disabled(voice.nowPlaying == nil)
        }
    }

    private func footer(all: [VoiceLine], visible: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                Text("\(visible) / \(all.count) 条").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                if voice.checking {
                    ProgressView().controlSize(.mini)
                    Text(voice.diagnosis).font(.caption)
                } else if !voice.status.isEmpty {
                    Text(voice.status).font(.caption).lineLimit(2).foregroundStyle(.secondary)
                } else if let id = voice.nowPlaying {
                    Image(systemName: "waveform").foregroundStyle(.tint)
                    if voice.nowActor == name, let row = all.first(where: { $0.id == id }),
                        let clip = row[voice.nowLocale ?? voice.language] {
                        Text(clip.text.isEmpty ? clip.fileName : clip.text)
                            .font(.caption).lineLimit(1).help(clip.text)
                        if located != id {
                            Button("定位台词") { located = id }
                                .controlSize(.small).fixedSize().help("展开正在播放的录音，返回后保留筛选")
                        }
                    } else {
                        Text("\(voice.nowActor ?? "") · \(voice.nowLocale == "ja" ? "日语" : "中文")播放中").font(.caption)
                        if let actor = voice.nowActor, let selectActor {
                            Button("查看该角色") { selectActor(actor) }.controlSize(.small)
                        }
                    }
                }
                Spacer(minLength: 0)
                Button(voice.checking ? "取消检查" : "检查录音与字幕") {
                    if voice.checking { voice.cancelCheck() } else { voice.check(name) }
                }.controlSize(.small).disabled(all.isEmpty && !voice.checking)
            }
            if !voice.lastCheck(name).isEmpty {
                Text(voice.lastCheck(name)).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
    }
}

private struct VoiceEntry: View {
    let name: String
    let row: VoiceLine
    let showDate: Bool
    let locate: (() -> Void)?
    let edit: (String) -> Void
    let reset: () -> Void
    @ObservedObject private var voice = Voice.shared
    @VoiceState var expanded = false
    private var tags: String {
        (Voice.poseLabels(name, id: row.id, locale: voice.language) + voice.events(name, row, voice.language)).joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 10) {
            if row.isEgg { Image(systemName: "pin.fill").foregroundStyle(.tint).help("专属彩蛋已置顶") }
            Button {
                voice.star(name, row.id)
            } label: {
                Image(systemName: voice.isStarred(name, row.id) ? "star.fill" : "star")
                    .foregroundStyle(voice.isStarred(name, row.id) ? Color.orange : Color.secondary)
            }.buttonStyle(.plain).help("切换收藏")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    if let origin = row.sourceGroup { Text(origin.title).foregroundStyle(.tint) }
                    Text(row.category).foregroundStyle(.secondary)
                    if let note = row.captionNote {
                        Text(note).foregroundStyle(.orange).fixedSize()
                            .help("中日录音内容或分句不同，播放时字幕只跟随实际配音。")
                    }
                    if !tags.isEmpty { Text(tags).foregroundStyle(.tint).lineLimit(1).help(tags) }
                    if showDate { Text(voice.lastHeard(name, row)).foregroundStyle(.secondary) }
                }.font(.caption)
                let primary = voice.language
                let secondary = primary == "zh" ? "ja" : "zh"
                if let clip = row[primary] { transcript(clip, primary, main: true) }
                if let clip = row[secondary] { transcript(clip, secondary, main: row[primary] == nil) }
                if expanded && !row.source.isEmpty {
                    Text(row.source).font(.caption2.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { expanded.toggle() }
            .help(expanded ? "点击收起" : "点击展开完整台词、文件名和事件")
            button("zh")
            button("ja")
            Menu {
                if let locate {
                    Button("查看台词详情", action: locate)
                    Divider()
                }
                ForEach(Voice.locales, id: \.self) { locale in
                    section(locale)
                }
                if voice.edited(name, row: row) {
                    Divider()
                    Button(row.kind == "custom" ? "从收藏馆移除…" : "恢复原始记录…", role: .destructive) { reset() }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("字幕、禁播与互动绑定")
        }
        .contentShape(Rectangle())
    }

    private func transcript(_ clip: VoiceClip, _ locale: String, main: Bool) -> some View {
        let live = voice.nowActor == name && voice.nowPlaying == row.id && voice.nowLocale == locale
        let title = clip.text.isEmpty ? clip.fileName : clip.text
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(locale == "zh" ? "中" : "日")
                .font(.caption2.weight(.medium)).foregroundStyle(live ? Color.accentColor : Color.secondary)
                .padding(.horizontal, 3).padding(.vertical, 1)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 3))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: expanded ? title : title.replacingOccurrences(of: "\n", with: ""))
                    .font(main ? .body.weight(.medium) : .callout)
                    .foregroundStyle(live ? Color.accentColor : main ? Color.primary : Color.secondary)
                    .lineLimit(expanded ? nil : 2).fixedSize(horizontal: false, vertical: true)
                if expanded {
                    Text(clip.fileName).font(.caption).foregroundStyle(.secondary)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    if let original = clip.originalName {
                        Text("原编号 " + (original as NSString).deletingPathExtension)
                            .font(.caption2.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
            }
            if let source = clip.captionSource {
                Text(source).font(.caption2).foregroundStyle(source == "听辨待核" ? Color.orange : Color.secondary).fixedSize()
            }
        }
    }

    private func button(_ locale: String) -> some View {
        let now = voice.nowPlaying == row.id && voice.nowActor == name && voice.nowLocale == locale
        let unavailable = row[locale] == nil
        let denied = voice.isDenied(name, row.id, locale)
        let label = locale == "zh" ? "中" : "日"
        return Button {
            if now { voice.stop() } else { voice.preview(name, row, locale: locale) }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: denied ? "speaker.slash" : (now ? "stop.fill" : "play.fill")).font(.caption2)
                Text(label).font(.callout)
            }.frame(width: 32)
        }
        .disabled(unavailable || denied)
        .help(unavailable ? "未收录此语言" : denied ? "此录音已禁播" : String(format: "试听 · %.2f 秒", row[locale]?.seconds ?? 0))
    }

    @ViewBuilder private func section(_ locale: String) -> some View {
        let lang = locale == "zh" ? "中文" : "日文"
        Section(lang) {
            if let clip = row[locale] {
                Button("查看或编辑\(lang)字幕…") { edit(locale) }
                Button(voice.isDenied(name, row.id, locale) ? "解除\(lang)禁播" : "禁播此条\(lang)录音") {
                    voice.deny(name, row.id, locale)
                }
                Menu("绑定\(lang)互动") {
                    ForEach(Voice.events, id: \.self) { event in
                        let chosen = voice.binding(name, event, locale) == row.id
                        Button(chosen ? "✓ \(event) · 恢复默认" : event) {
                            voice.bind(name, event: event, locale: locale, id: chosen ? nil : row.id)
                        }
                    }
                }
                Button("复制\(lang)台词") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(clip.text, forType: .string)
                }.disabled(clip.text.isEmpty)
                Button("在访达中显示\(lang)录音") {
                    if let url = voice.file(clip, name) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
            } else {
                Button("补入对应的\(lang)原声…") { edit(locale) }
            }
        }
    }
}

private struct VoiceEdit: Identifiable {
    let id = UUID()
    let row: VoiceLine?
    let locale: String
}

private struct VoiceEditPane: View {
    let name: String
    let row: VoiceLine?
    @VoiceState var locale: String
    @VoiceState private var subtitle = ""
    @VoiceState private var file: URL?
    @VoiceState private var error = ""
    @VoiceState private var confirmed = false
    @Environment(\.dismiss) private var dismiss
    private var entry: VoiceClip? { row?[locale] }
    private var pairing: Bool { row != nil && entry == nil }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(entry == nil ? "导入\(name)的录音" : "查看与编辑字幕").font(.title2.bold())
            if let row {
                Text(row.source).font(.caption.monospaced()).textSelection(.enabled)
                if let ref = row[locale == "zh" ? "ja" : "zh"], !ref.text.isEmpty {
                    Text("对照  " + ref.text).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(5)
                }
            }
            Picker("录音语言", selection: $locale) {
                Text("中文").tag("zh")
                Text("日文").tag("ja")
            }
            .pickerStyle(.segmented).disabled(row != nil)
            if entry == nil {
                HStack {
                    Button("选择录音…") {
                        let panel = NSOpenPanel()
                        panel.allowedContentTypes = [.audio]
                        panel.allowsMultipleSelection = false
                        if panel.runModal() == .OK {
                            file = panel.url
                            confirmed = false
                        }
                    }
                    Text(file?.lastPathComponent ?? "WAV、AIFF、MP3、M4A 等本地音频")
                        .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                }
                if pairing {
                    Toggle("我已确认这是同一句台词的对应配音", isOn: $confirmed)
                }
            } else {
                Text(entry?.path ?? "").font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
            HStack {
                Text(locale == "zh" ? "中文字幕" : "日文字幕").font(.headline)
                Spacer()
                Button("读取纯文本…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.plainText]
                    if panel.runModal() == .OK, let url = panel.url {
                        do {
                            let props = try url.resourceValues(forKeys: [.fileSizeKey])
                            guard (props.fileSize ?? 0) < 64 * 1024 else {
                                error = "字幕文本不能超过 64 KB。"
                                return
                            }
                            subtitle = try String(contentsOf: url, encoding: .utf8)
                            error = ""
                        } catch { self.error = "需要 UTF-8 编码的纯文本字幕。" }
                    }
                }.controlSize(.small)
            }
            TextEditor(text: $subtitle).font(.body).frame(height: 88)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(.quaternary))
            if !error.isEmpty { Text(error).foregroundStyle(.red).font(.caption) }
            Text("仅保存到本机。原录音与字幕文件保持不变。").font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    do {
                        if let file {
                            try Voice.shared.importClip(file, name: name, row: row, locale: locale, subtitle: subtitle)
                        } else if let row {
                            Voice.shared.editSubtitle(name, row: row, locale: locale, subtitle: subtitle)
                        }
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                .disabled((entry == nil && file == nil) || (pairing && !confirmed))
            }
        }
        .padding(24).frame(width: 500)
        .onAppear { subtitle = entry?.text ?? "" }
    }
}
