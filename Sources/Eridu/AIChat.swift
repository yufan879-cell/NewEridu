import AppKit
import SwiftUI
import UniformTypeIdentifiers

private final class AITextView: NSTextView {
    var submit = {}, escape = {}
    override func keyDown(with event: NSEvent) {
        if hasMarkedText() {
            super.keyDown(with: event)
            return
        }
        if event.keyCode == 53 {
            escape()
            return
        }
        if event.keyCode == 36 || event.keyCode == 76 {
            if event.modifierFlags.contains(.shift) { insertNewlineIgnoringFieldEditor(nil) } else { submit() }
            return
        }
        super.keyDown(with: event)
    }
}
private struct AIEditor: NSViewRepresentable {
    @Binding var text: String
    let submit: () -> Void, escape: () -> Void
    final class Observer: NSObject, NSTextViewDelegate {
        var binding: Binding<String>
        init(_ binding: Binding<String>) { self.binding = binding }
        func textDidChange(_ notification: Notification) {
            if let v = notification.object as? NSTextView, !v.hasMarkedText() { binding.wrappedValue = v.string }
        }
    }
    func makeCoordinator() -> Observer { Observer($text) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        let v = AITextView()
        v.isRichText = false
        v.isAutomaticQuoteSubstitutionEnabled = false
        v.isAutomaticDashSubstitutionEnabled = false
        v.isAutomaticSpellingCorrectionEnabled = false
        v.allowsUndo = true
        v.isHorizontallyResizable = false
        v.isVerticallyResizable = true
        v.autoresizingMask = [.width]
        v.textContainer?.widthTracksTextView = true
        v.textContainerInset = NSSize(width: 3, height: 6)
        v.font = .systemFont(ofSize: 14)
        v.textColor = .labelColor
        v.drawsBackground = false
        v.string = text
        v.delegate = context.coordinator
        v.submit = submit
        v.escape = escape
        scroll.documentView = v
        DispatchQueue.main.async { if !isAudit { v.window?.makeFirstResponder(v) } }
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let v = scroll.documentView as? AITextView else { return }
        context.coordinator.binding = $text
        v.submit = submit
        v.escape = escape
        if !v.hasMarkedText(), v.string != text {
            v.string = text
            v.undoManager?.removeAllActions(withTarget: v)
        }
    }
}

private struct AIComposer: View {
    @ObservedObject var hub = AIHub.shared
    var compact = false
    var escape: () -> Void = {}
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !hub.settings.enabled {
                HStack {
                    Text("本地 AI 已关闭")
                    Spacer()
                    Button("启用") {
                        hub.settings.enabled = true
                        hub.opened()
                    }
                }
            } else {
                if let file = hub.attachment {
                    HStack {
                        Label(file.lastPathComponent, systemImage: "doc.fill").lineLimit(1)
                        Button("移除") { hub.attachment = nil }
                    }.font(.caption)
                }
                ZStack(alignment: .topLeading) {
                    if hub.input.isEmpty {
                        Text("和" + hub.actor + "说点什么…").foregroundStyle(.secondary).padding(.leading, 8).padding(
                            .top, 6
                        ).allowsHitTesting(false)
                    }
                    AIEditor(text: $hub.input, submit: { hub.send() }, escape: escape).id(hub.actor)
                }.frame(height: compact ? 43 : 60)
                HStack(spacing: 11) {
                    Button {
                        chooseFile()
                    } label: {
                        Image(systemName: "paperclip")
                    }.help("选择本次要转成 PDF 的 Word 文件")
                    Button {
                        hub.input = ""
                    } label: {
                        Image(systemName: "xmark.circle")
                    }.help("清空输入")
                    if aiVoices.contains(hub.actor) {
                        Button {
                            hub.settings.read.toggle()
                        } label: {
                            Image(systemName: hub.settings.read ? "speaker.wave.2.fill" : "speaker.slash")
                        }.help(hub.voiceAllowed ? "切换 AI 中文自动朗读" : hub.voiceReason)
                    }
                    if !compact {
                        Text(hub.input.count > 1020 ? "\(hub.input.count) / 1200" : "回车发送   ⇧ 回车换行")
                            .font(.caption).foregroundStyle(hub.input.count > 1200 ? Color.red : Color.secondary)
                    }
                    Spacer()
                    if hub.busy || hub.speaking {
                        Button {
                            hub.stop()
                        } label: {
                            Label("停止", systemImage: "stop.fill")
                        }.help("停止生成和朗读")
                    }
                    Button {
                        hub.send()
                    } label: {
                        Label("发送", systemImage: "arrow.up.circle.fill").fontWeight(.semibold)
                            .padding(.horizontal, 12).padding(.vertical, 5).foregroundStyle(night)
                            .background(lime, in: Capsule())
                    }.disabled(
                        hub.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || hub.input.count > 1200)
                }.buttonStyle(.plain)
            }
        }.padding(10).background(Color.primary.opacity(0.047), in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color.primary.opacity(0.10)))
    }
    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.title = "仅授权转换这份文档"
        panel.message = "选择后发送“转成 PDF”。文件内容不会发给聊天模型，原件保留。"
        panel.allowedContentTypes = ["doc", "docx"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let file = panel.url {
            hub.attachment = file
            if hub.input.isEmpty { hub.input = "帮我把这个 Word 转成 PDF" }
        }
    }
}
private func copyAI(_ value: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(value, forType: .string)
}

struct AIConversationView: View {
    @ObservedObject var hub = AIHub.shared
    @ObservedObject var r = room
    @ObservedObject var db = AIMemory.shared
    @LocalRoomState private var clear = false
    @LocalRoomState private var pickThread = false
    @LocalRoomState private var deleting: AIMessage?
    var tint: Color { Profile.get(hub.actor).color }
    var body: some View {
        HStack(spacing: 15) {
            sidebar.frame(width: 154)
            VStack(spacing: 11) {
                header
                Divider()
                stream
                if !hub.problem.isEmpty || !db.error.isEmpty {
                    HStack {
                        Text(hub.problem.isEmpty ? db.error : hub.problem).foregroundStyle(.orange).textSelection(
                            .enabled)
                        Spacer()
                        Button("检查") { r.open(.localAI) }
                    }.font(.callout)
                }
                AIComposer(escape: { hub.stop() })
            }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(15)
                .background(.background.opacity(0.68), in: RoundedRectangle(cornerRadius: 18))
        }
        .onAppear { hub.opened() }
        .sheet(isPresented: $hub.showMemory) { AIMemoryView(actor: hub.actor) }
        .sheet(isPresented: $hub.sheet) { AISettingsView(compact: true).frame(width: 660, height: 620).padding(18) }
        .sheet(isPresented: $pickThread) { threads }
        .alert("清空当前会话？", isPresented: $clear) {
            Button("清空", role: .destructive) { hub.resetConversation { db.clearThread(hub.actor) } }
            Button("取消", role: .cancel) {}
        } message: {
            Text("同时清除从本会话自动提取的记忆。其他会话原文与手动资料保留。")
        }
        .alert(
            "删除这条消息？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { msg in
            Button("删除", role: .destructive) { hub.remove(msg) }
            Button("取消", role: .cancel) {}
        }
    }
    var sidebar: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 16).fill(
                    LinearGradient(
                        colors: [tint.opacity(0.25), tint.opacity(0.05)], startPoint: .topLeading,
                        endPoint: .bottomTrailing))
                Portrait(name: hub.actor).padding(7)
            }.frame(minHeight: 72, maxHeight: 172)
            HStack {
                Text("对话对象").font(.caption.bold()).foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%02d", roster.count)).monospacedDigit().font(.caption2.bold())
            }.padding(.horizontal, 6)
            ScrollView(showsIndicators: false) {
                VStack(spacing: 5) {
                    ForEach(roster, id: \.self) { name in
                        Button {
                            hub.choose(name)
                        } label: {
                            HStack(spacing: 8) {
                                ZStack {
                                    Circle().fill(Profile.get(name).color.opacity(0.25))
                                    Portrait(name: name, style: "Q 版").padding(1)
                                }.frame(width: 32, height: 32)
                                Text(r.display(name)).lineLimit(1).fontWeight(name == hub.actor ? .bold : .regular)
                                Spacer(minLength: 0)
                                if aiVoices.contains(name) { Image(systemName: "waveform").font(.caption) }
                            }.padding(.horizontal, 8).padding(.vertical, 4)
                                .background(
                                    name == hub.actor ? tint.opacity(0.23) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 10)
                                )
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
            Button {
                hub.newChat()
            } label: {
                Label("新建会话", systemImage: "square.and.pencil").frame(maxWidth: .infinity)
            }.controlSize(.large)
        }
    }
    var header: some View {
        HStack(spacing: 9) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(hub.actor).font(.title3.bold())
                    Text(hub.currentMood).font(.caption).padding(.horizontal, 7).padding(.vertical, 2).background(
                        tint.opacity(0.22), in: Capsule())
                }
                HStack(spacing: 6) {
                    Circle().fill(hub.stats.chat ? .green : .secondary).frame(width: 6, height: 6)
                    Text(hub.settings.enabled ? hub.phase : "已关闭").lineLimit(1)
                    if hub.stats.rate > 0 { Text(String(format: "%.1f tok/s", hub.stats.rate)).monospacedDigit() }
                }.foregroundStyle(.secondary).font(.caption)
            }
            Spacer(minLength: 3)
            Button {
                pickThread = true
            } label: {
                Image(systemName: "clock.arrow.circlepath")
            }.help("切换或删除会话")
            Button {
                hub.showMemory = true
            } label: {
                Image(systemName: "brain")
            }.help("查看记忆")
            Button {
                hub.sheet = true
            } label: {
                Image(systemName: "slider.horizontal.3")
            }.help("对话、人格及声音设置")
            Menu {
                Button("让" + hub.actor + "上桌") { r.activate([hub.actor]) }
                Button("在桌宠旁聊天") { AIPanel.shared.show(hub.actor) }
                Button("本地 AI") { r.open(.localAI) }
                Divider()
                Button("清空当前会话", role: .destructive) { clear = true }
            } label: {
                Image(systemName: "ellipsis.circle")
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }.buttonStyle(.plain)
    }
    var stream: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 16) {
                    if hub.log.count >= hub.historyLimit {
                        Button("查看更早的记录") {
                            hub.historyLimit += 100
                            hub.reloadLog()
                        }
                    }
                    if hub.log.isEmpty && hub.pendingReply.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "bubble.left.and.text.bubble.right").font(.system(size: 29))
                            Text("和" + hub.actor + "聊聊").font(.title2.bold())
                            Text(
                                Wardrobe.choice(hub.actor).title + "  ·  "
                                    + (aiVoices.contains(hub.actor) ? "文字与 AI 中文语音" : "文字对话")
                            )
                            .foregroundStyle(.secondary)
                            Text(hub.settings.history ? "会话仅保存在这台 Mac 上" : "临时会话，退出后不保留").font(.caption)
                            HStack {
                                ForEach(["今天想聊什么？", "帮我安排复习", "现在几点了？"], id: \.self) { s in
                                    Button(s) { hub.input = s }.controlSize(.small)
                                }
                            }
                        }.padding(.vertical, 36)
                    }
                    ForEach(hub.log) { m in bubble(m) }
                    if !hub.pendingReply.isEmpty {
                        bubble(AIMessage(role: "assistant", text: hub.pendingReply), draft: true)
                    } else if hub.busy && hub.command == "ask" && hub.answerID == nil {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text(hub.phase).foregroundStyle(.secondary)
                            Spacer()
                        }
                    }
                    Color.clear.frame(height: 1).id("end")
                }.padding(.horizontal, 5).padding(.vertical, 8)
            }
            .onChange(of: hub.latest, initial: true) { _, _ in
                DispatchQueue.main.async { scroll.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: hub.pendingReply) { _, _ in scroll.scrollTo("end", anchor: .bottom) }
        }
    }
    func bubble(_ msg: AIMessage, draft: Bool = false) -> some View {
        let mine = msg.role == "user"
        return HStack {
            if mine { Spacer(minLength: 30) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(mine ? "我" : hub.actor).bold()
                    if !draft { Text(msg.date, style: .time) }
                    if msg.duration > 0 { Label(String(format: "AI 中文 %.1f 秒", msg.duration), systemImage: "waveform") }
                }.font(.caption).foregroundStyle(.secondary)
                Text(verbatim: msg.text).textSelection(.enabled).font(.system(size: 14)).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 14).padding(.vertical, 10)
                    .background(
                        mine ? tint.opacity(0.24) : Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 14)
                    )
                if !msg.tool.isEmpty {
                    Label(msg.tool, systemImage: msg.tool == "主动陪伴" ? "sparkles" : "wrench.adjustable").font(.caption)
                        .foregroundStyle(.secondary).textSelection(.enabled)
                }
                if !draft {
                    HStack(spacing: 12) {
                        if !mine && hub.settings.enabled && aiVoices.contains(hub.actor) {
                            Button {
                                hub.read(msg)
                            } label: {
                                Image(systemName: "play.circle")
                            }.help("用 AI 中文语音朗读或重播")
                        }
                        if !mine && hub.settings.enabled && msg.tool != "主动陪伴" && msg.id == hub.log.last?.id
                            && hub.log.contains(where: { $0.role == "user" })
                        {
                            Button {
                                hub.regenerate()
                            } label: {
                                Image(systemName: "arrow.clockwise")
                            }.help("重新生成，不重复执行工具")
                        }
                        if mine && hub.settings.enabled && msg.id == hub.log.last?.id && !hub.busy {
                            Button("重试") { hub.regenerate() }
                        }
                        Button {
                            copyAI(msg.text)
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }.help("复制")
                        Button {
                            deleting = msg
                        } label: {
                            Image(systemName: "trash")
                        }.help("删除这条消息")
                    }.font(.caption).buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            if !mine { Spacer(minLength: 30) }
        }
    }
    var threads: some View {
        VStack {
            HStack {
                Text(hub.actor + "的会话").font(.headline)
                Spacer()
                Button("完成") { pickThread = false }
            }
            List(db.threads(hub.actor)) { thread in
                HStack {
                    Button {
                        hub.select(thread.id)
                        pickThread = false
                    } label: {
                        Label(
                            thread.title.isEmpty ? "新会话" : thread.title,
                            systemImage: thread.id == hub.thread ? "checkmark.circle.fill" : "bubble.left"
                        ).lineLimit(1)
                    }.buttonStyle(.plain)
                    Spacer()
                    Text(thread.date, style: .date).foregroundStyle(.secondary)
                    Text("\(thread.count) 条").font(.caption)
                    Menu {
                        Button("确认删除这个会话", role: .destructive) {
                            hub.resetConversation { db.deleteThread(hub.actor, id: thread.id) }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }.fixedSize()
                }
            }
        }.padding(18).frame(width: 530, height: 380)
    }
}

private final class AIInputPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { AIPanel.shared.dismiss() }
}
final class AIPanel: ObservableObject {
    static let shared = AIPanel()
    @Published var expanded = false
    @Published var passive = false
    private(set) var panel: NSPanel?
    private var timer: Timer?
    private var last = instant
    func dismiss() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
    }
    func show(_ name: String, passive: Bool = false) {
        guard roster.contains(name) else { return }
        let hub = AIHub.shared
        dismiss()
        hub.choose(name, warm: false)
        if !passive { hub.opened() }
        self.passive = passive
        expanded = false
        last = instant
        let w = AIInputPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel = w
        w.contentView = NSHostingView(rootView: AIMiniChat())
        w.isFloatingPanel = true
        w.becomesKeyOnlyIfNeeded = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        w.level = .floating
        w.backgroundColor = .clear
        w.isOpaque = false
        w.hasShadow = true
        w.hidesOnDeactivate = false
        w.isReleasedWhenClosed = false
        follow()
        guard !isAudit else { return }
        if passive { w.orderFrontRegardless() } else { w.makeKeyAndOrderFront(nil) }
        let tracker = Timer(timeInterval: 1 / 24, repeats: true) { [weak self] _ in self?.follow() }
        RunLoop.main.add(tracker, forMode: .common)
        timer = tracker
    }
    static func position(near frame: CGRect, inside screen: CGRect, size: CGSize) -> CGRect {
        let x = frame.midX < screen.midX ? frame.maxX + 6 : frame.minX - size.width - 6
        let y = frame.midY - size.height * 0.5
        return ScreenLayout.constrained(
            CGRect(origin: CGPoint(x: x, y: y), size: size), screens: [screen], primary: screen)
    }
    func follow() {
        guard let w = panel else { return }
        let hub = AIHub.shared
        let host = room.controller?.panels[hub.actor]
        guard let screen = host?.screen ?? NSScreen.main else { return }
        let area = screen.visibleFrame.insetBy(dx: 10, dy: 10)
        let ref = host?.petFrame ?? CGRect(x: area.maxX - 5, y: area.midY, width: 5, height: 5)
        let words = hub.reply.isEmpty && !hub.busy && hub.problem.isEmpty ? 0 : hub.reply.count
        let receipt = hub.log.suffix(2).last(where: { $0.role == "user" && !$0.tool.isEmpty })
        let base = (passive ? 83 : 181) + (receipt == nil ? 0 : 44)
        let lines = words == 0 ? 0 : min(expanded ? 14 : 4, 1 + words / 20 + hub.reply.filter { $0 == "\n" }.count)
        let extra = hub.attachment == nil ? 0 : 28
        let h = base + (words == 0 ? 0 : 18 + lines * 23) + extra + (hub.problem.isEmpty ? 0 : 40)
        let target = Self.position(
            near: ref, inside: area, size: CGSize(width: min(348, area.width), height: min(Double(h), area.height)))
        if target != w.frame { w.setFrame(target, display: true) }
        if hub.busy || hub.speaking || !hub.input.isEmpty || w.frame.contains(NSEvent.mouseLocation) { last = instant }
        if !hub.settings.pinned && instant - last > max(8, hub.settings.seconds) { dismiss() }
    }
}
struct AIMiniChat: View {
    @ObservedObject var hub = AIHub.shared
    @ObservedObject var float = AIPanel.shared
    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 9) {
                Circle().fill(Profile.get(hub.actor).color).frame(width: 10, height: 10)
                Text(hub.actor).bold()
                Text(hub.busy ? hub.phase : hub.currentMood).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button {
                    hub.settings.pinned.toggle()
                } label: {
                    Image(systemName: hub.settings.pinned ? "pin.fill" : "pin")
                }.help("固定气泡")
                Button {
                    float.dismiss()
                    room.open(.ai)
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }.help("完整对话")
                Button {
                    float.dismiss()
                } label: {
                    Image(systemName: "xmark")
                }.help("关闭 · Esc")
            }
            if let receipt = hub.log.suffix(2).last(where: { $0.role == "user" && !$0.tool.isEmpty }) {
                Label(receipt.tool, systemImage: "wrench.adjustable").font(.caption).foregroundStyle(.secondary)
                    .textSelection(.enabled).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            }
            if !hub.reply.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(verbatim: hub.reply).textSelection(.enabled).font(.system(size: 14)).lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading).fixedSize(
                                horizontal: false, vertical: true)
                        Color.clear.frame(height: 1).id("bottom")
                    }.onChange(of: hub.reply) { _, _ in proxy.scrollTo("bottom") }
                }
                HStack {
                    if hub.reply.count > 60 { Button(float.expanded ? "收起" : "展开") { float.expanded.toggle() } }
                    Button("复制") { copyAI(hub.reply) }
                    Spacer()
                    if hub.settings.enabled, aiVoices.contains(hub.actor), let msg = hub.log.last,
                        msg.role == "assistant", msg.text == hub.reply
                    {
                        Button("重播") { hub.read(msg) }
                    }
                }.font(.caption).foregroundStyle(.secondary)
            }
            if !hub.problem.isEmpty && hub.problem != hub.reply {
                Text(hub.problem).font(.caption).foregroundStyle(.orange).lineLimit(2)
            }
            if float.passive {
                Button("回复") { float.show(hub.actor) }
            } else {
                AIComposer(compact: true, escape: { float.dismiss() })
            }
        }.buttonStyle(.plain).padding(13).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.primary.opacity(0.11)))
            .preferredColorScheme(room.scheme)
    }
}
