import SwiftUI

/// Editing is explicit. Switching the scope picker never publishes an
/// existing private fact. The editor asks separately before making it public.
struct AIMemoryView: View {
    let actor: String
    @ObservedObject private var hub = AIHub.shared
    @ObservedObject private var memory = AIMemory.shared
    @Environment(\.dismiss) private var dismiss
    @LocalRoomState private var shared = false
    @LocalRoomState private var search = ""
    @LocalRoomState private var all = [AIMemo]()
    @LocalRoomState private var editing: AIMemo?
    @LocalRoomState private var newNote = false
    @LocalRoomState private var confirm: Change?
    private enum Change: Identifiable {
        case remove(AIMemo), erase, publish(AIMemo)
        var id: String {
            switch self {
            case .remove: return "remove"
            case .erase: return "erase"
            case .publish: return "publish"
            }
        }
    }

    private var scope: String { shared ? "公共资料" : actor + "的私人记忆" }
    private var enabled: Bool { hub.settings.history && hub.settings.remember }
    private var visible: [AIMemo] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return all }
        return all.filter { $0.text.localizedCaseInsensitiveContains(q) || $0.kind.rawValue.localizedCaseInsensitiveContains(q) }
    }
    private func refresh() { all = memory.notes(actor, shared: shared) }
    private func apply(_ change: () -> Bool) {
        if change() {
            hub.privacyChange()
            refresh()
        }
    }
    private func submit(_ memo: AIMemo) {
        apply {
            let success = memory.saveMemo(actor, memo, editing: !newNote)
            if success {
                editing = nil
                search = ""
                shared = memo.shared
            }
            return success
        }
    }
    private func ask(_ change: Change) -> Alert {
        switch change {
        case .publish(let memo):
            return Alert(title: Text("向全部角色共享这条资料？"),
                message: Text("所有角色都可以在相关话题中使用它。聊天原文不会共享。"),
                primaryButton: .default(Text("共享")) { submit(memo) }, secondaryButton: .cancel(Text("取消")))
        case .remove(let memo):
            return Alert(title: Text("删除这条\(shared ? "公共资料" : "私人记忆")？"),
                message: Text("聊天原文仍可回看。\(shared ? "所有角色" : actor)将从下一轮开始使用新的上下文。"),
                primaryButton: .destructive(Text("删除")) { apply { memory.deleteMemo(actor, memo) } },
                secondaryButton: .cancel(Text("取消")))
        case .erase:
            return Alert(title: Text("清空\(scope)？"),
                message: Text("将删除全部 \(all.count) 条，包括搜索结果之外的条目。聊天原文保留，\(shared ? "全部角色" : actor)的对话上下文将重置。"),
                primaryButton: .destructive(Text("清空")) { apply { memory.clearMemos(actor, shared: shared) } },
                secondaryButton: .cancel(Text("取消")))
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Image(systemName: "brain.head.profile").font(.title2).foregroundStyle(Color.accentColor)
                Text(actor + " · 记忆").font(.title2.bold())
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction).disabled(editing != nil)
            }
            Divider()
            if let draft = Binding($editing) {
                editor(draft)
            } else {
                settings
                if hub.settings.history { list } else {
                    ContentUnavailableView("仅保留当前会话", systemImage: "lock.shield",
                        description: Text("临时聊天不会保存到本地，也不会调用长期记忆。\n重新打开历史后可管理之前保存的资料。"))
                }
            }
            if !memory.error.isEmpty {
                Label(memory.error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(22)
        .frame(minWidth: 540, idealWidth: 600, minHeight: 470, idealHeight: 530)
        .onAppear { refresh() }
        .onChange(of: memory.revision) { _, _ in refresh() }
        .onChange(of: shared) { _, _ in search = ""; refresh() }
        .onChange(of: actor) { _, _ in editing = nil; confirm = nil; search = ""; refresh() }
        .alert(item: $confirm, content: ask)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                Toggle("保存聊天历史", isOn: $hub.settings.history)
                Toggle("启用长期记忆", isOn: $hub.settings.remember).disabled(!hub.settings.history)
                Toggle("暂停记录", isOn: $hub.settings.pauseMemory).disabled(!enabled)
            }.toggleStyle(.switch).controlSize(.small)
            if hub.settings.history {
                Text(!enabled ? "长期记忆已关闭。旧资料可查看和删除，不会自动新增或用于回复。" :
                    hub.settings.pauseMemory ? "已暂停自动记录。对话仍可使用已有条目，你也可以手动编辑。" :
                    "只从你明确说出的信息中提取私人记忆。开关适用于全部角色。")
                    .foregroundStyle(.secondary).font(.callout)
            } else {
                Text("切换存储模式不会把临时会话写入历史。").foregroundStyle(.secondary).font(.callout)
            }
        }
    }
    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("范围", selection: $shared) {
                    Text("仅\(actor)").tag(false)
                    Text("公共资料").tag(true)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
                TextField("搜索内容或类别", text: $search).textFieldStyle(.roundedBorder)
                Button {
                    newNote = true
                    editing = AIMemo(kind: .request, text: "", shared: shared)
                } label: { Label("添加", systemImage: "plus") }.disabled(!enabled)
            }
            Text(shared ? "只有你选择共享的条目会提供给全部角色。" : "这里的条目仅供\(actor)使用，切换角色不会带走它们。")
                .font(.caption).foregroundStyle(.secondary)
            let rows = visible
            if rows.isEmpty {
                ContentUnavailableView(search.isEmpty ? (shared ? "还没有公共资料" : "还没有私人记忆") : "没有匹配项",
                    systemImage: search.isEmpty ? (shared ? "person.2" : "lock") : "magnifyingglass",
                    description: Text(search.isEmpty ? "启用长期记忆后，可用「添加」录入资料。" : "换个词试试。"))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(rows) { memo in
                            HStack(alignment: .top, spacing: 10) {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 7) {
                                        Text(memo.kind.rawValue).fontWeight(.semibold).foregroundStyle(Color.accentColor)
                                        Text(memo.source == nil ? "手动" : "来自你的消息")
                                        Text(memo.updated, format: .dateTime.month().day().hour().minute())
                                        if let expiry = memo.expires {
                                            Text("至 " + expiry.formatted(date: .numeric, time: .omitted))
                                        }
                                    }.font(.caption).foregroundStyle(.secondary)
                                    Text(memo.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                Button {
                                    newNote = false
                                    editing = memo
                                } label: { Image(systemName: "pencil").frame(width: 20, height: 20) }
                                    .disabled(!enabled).help("编辑与调整共享范围").accessibilityLabel("编辑")
                                Button(role: .destructive) { confirm = .remove(memo) } label: {
                                    Image(systemName: "trash").frame(width: 20, height: 20)
                                }.help("删除这条记忆").accessibilityLabel("删除")
                            }.padding(.vertical, 11).padding(.horizontal, 8).buttonStyle(.borderless)
                            Divider()
                        }
                    }
                }
            }
            HStack {
                Text("显示 \(rows.count) / \(all.count) 条").foregroundStyle(.secondary)
                Spacer()
                Button("清空\(shared ? "公共资料" : "私人记忆")…", role: .destructive) { confirm = .erase }
                    .disabled(all.isEmpty)
            }
        }
    }
    private func editor(_ draft: Binding<AIMemo>) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(newNote ? "添加资料" : "编辑记忆").font(.headline)
                Spacer()
                Picker("类别", selection: draft.kind) {
                    ForEach(AIMemo.Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.fixedSize()
            }
            TextEditor(text: draft.text).font(.body).padding(6)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))
                .frame(minHeight: 100)
            Text("只写你希望被记住的信息。请勿填写密码、验证码或密钥。")
                .foregroundStyle(.secondary).font(.callout)
            Toggle("作为公共资料，允许全部角色使用", isOn: draft.shared)
            Text(draft.wrappedValue.shared ? "只有本条资料会共享，与角色的对话仍然独立。" : "这条资料仅供\(actor)使用。")
                .font(.callout).foregroundStyle(.secondary)
            if !newNote {
                Text("编辑后将独立保存，清空聊天时仍会保留，不再自动到期。旧对话原文可回看，但不再进入模型上下文。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                let text = draft.wrappedValue.text
                Text("\(text.count) / 300").font(.caption.monospacedDigit()).foregroundStyle(text.count > 300 ? .red : .secondary)
                Spacer()
                Button("取消") { editing = nil }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    let memo = draft.wrappedValue
                    if memo.shared { confirm = .publish(memo) } else { submit(memo) }
                }.buttonStyle(.borderedProminent)
                .disabled(!enabled || text.count > 300 || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
