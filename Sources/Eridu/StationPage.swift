import QuickLook
import QuickLookThumbnailing
import SwiftUI

private typealias StationState<T> = SwiftUI.State<T>

protocol StationOutbound: AnyObject {}

extension Station {
    static func offeredOperation(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !(sender.draggingSource is StationOutbound) || sender.draggingSource is StationDirectoryTable.Table
        else { return [] }
        let mask = sender.draggingSourceOperationMask
        if mask.contains(.copy) { return .copy }
        if mask.contains(.generic) { return .generic }
        if mask.contains(.link) { return .link }
        return []
    }
    static func deletionTitle(_ rows: [StationItem]) -> String {
        if rows.isEmpty { return "移入废纸篓" }
        let count = rows.count > 1 ? "（\(rows.count) 项）" : ""
        if rows.allSatisfy(\.unavailable) {
            return (rows.contains { $0.needsReimport == true } ? "只移除记录" : "移除失效记录") + count
        }
        if rows.contains(where: { $0.needsReimport == true }) { return "请单独移除无权读取的记录" }
        if rows.allSatisfy({ $0.kind == .temporary || $0.unavailable }) { return "副本移入废纸篓" + count }
        if rows.allSatisfy({ $0.kind == .file }) { return "原件移入废纸篓" + count + "…" }
        return "移入废纸篓" + count + "…"
    }
    func fileAction(_ rows: [StationItem]) {
        guard !rows.isEmpty else { return }
        let snapshot = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        guard rows.allSatisfy({ snapshot[$0.id] == $0 }) else {
            message = "所选文件已发生变化，请刷新后重试。"
            return
        }
        let ids = Set(rows.map(\.id))
        if rows.allSatisfy(\.unavailable) {
            removeReferences(ids)
        } else if rows.contains(where: { $0.needsReimport == true }) {
            message = "请先单独移除无权读取的记录，或重新选取微信文件。"
        } else {
            trashItems(ids)
        }
    }
}

private struct StationReceiver: NSViewRepresentable {
    @Binding var hovering: Bool
    func makeNSView(context: Context) -> DropTarget {
        let view = DropTarget()
        view.registerForDraggedTypes(Station.dropTypes)
        view.change = { hovering = $0 }
        return view
    }
    func updateNSView(_ nsView: DropTarget, context: Context) {}
    final class DropTarget: NSView {
        var change: (Bool) -> Void = { _ in }
        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
            let op = Station.offeredOperation(sender)
            change(!op.isEmpty)
            return op
        }
        override func draggingExited(_ sender: NSDraggingInfo?) { change(false) }
        override func draggingEnded(_ sender: NSDraggingInfo) { change(false) }
        override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
            change(false)
            return !Station.offeredOperation(sender).isEmpty && Station.shared.receiveDrop(sender)
        }
    }
}

/// System three-finger drag and pointer drag both reach AppKit as mouse
/// tracking. Freeze the payload on press and commit a click only on release.
/// The first real drag consumes the click, even if the destination refuses.
struct StationDragPress {
    private var start: CGPoint?
    private var snapshot = [URL]()
    mutating func begin(at point: CGPoint, urls: [URL]) {
        start = point
        snapshot = urls
    }
    mutating func movement(to point: CGPoint) -> [URL]? {
        guard let start, hypot(point.x - start.x, point.y - start.y) >= 3 else { return nil }
        self.start = nil
        defer { snapshot = [] }
        return snapshot
    }
    mutating func release() -> Bool {
        defer {
            start = nil
            snapshot = []
        }
        return start != nil
    }
}

struct StationDrag: NSViewRepresentable {
    let urls: [URL]
    var intakeHover: Binding<Bool>? = nil
    var click: ((NSEvent.ModifierFlags) -> Void)?
    func makeNSView(context: Context) -> DragSource { DragSource() }
    func updateNSView(_ view: DragSource, context: Context) {
        if view.urls != urls {
            view.urls = urls
            view.window?.invalidateCursorRects(for: view)
        }
        view.click = click
        view.intakeHover = intakeHover
    }
    final class DragSource: NSView, NSDraggingSource, StationOutbound {
        var urls = [URL]()
        var click: ((NSEvent.ModifierFlags) -> Void)?
        // A filled file list accepts incoming items right on the filenames,
        // while the floating panel handles incoming drops at the parent level.
        var intakeHover: Binding<Bool>? {
            didSet {
                if oldValue == nil && intakeHover != nil { registerForDraggedTypes(Station.dropTypes) }
                if oldValue != nil && intakeHover == nil { unregisterDraggedTypes() }
            }
        }
        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
            let op = Station.offeredOperation(sender)
            intakeHover?.wrappedValue = !op.isEmpty
            return op
        }
        override func draggingExited(_ sender: NSDraggingInfo?) { intakeHover?.wrappedValue = false }
        override func draggingEnded(_ sender: NSDraggingInfo) { intakeHover?.wrappedValue = false }
        override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
            intakeHover?.wrappedValue = false
            return intakeHover != nil && !Station.offeredOperation(sender).isEmpty && Station.shared.receiveDrop(sender)
        }
        private var press = StationDragPress()
        private var stationExport: StationExport?
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() {
            addCursorRect(bounds, cursor: urls.isEmpty ? .arrow : .openHand)
        }
        override func hitTest(_ point: NSPoint) -> NSView? {
            // Leave the list's native contextual menu available.
            if let event = NSApp.currentEvent,
                event.type == .rightMouseDown
                    || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            {
                return nil
            }
            return super.hitTest(point)
        }
        override func mouseDown(with event: NSEvent) {
            press.begin(at: event.locationInWindow, urls: urls)
        }
        override func mouseUp(with event: NSEvent) {
            guard press.release(), bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            if let table = enclosingScrollView?.documentView as? NSTableView {
                window?.makeFirstResponder(table)
            } else if click != nil, let panel = window as? StationPanelWindow {
                panel.makeKey()
                panel.makeFirstResponder(panel.contentView)
            }
            click?(event.modifierFlags)
        }
        override func mouseDragged(with event: NSEvent) {
            guard let frozen = press.movement(to: event.locationInWindow) else { return }
            guard !frozen.isEmpty else {
                Station.shared.message = "请先移除失效记录，或重新选取无权读取的微信文件。"
                return
            }
            let point = convert(event.locationInWindow, from: nil)
            stationExport = Station.shared.exportDrag(
                frozen, frame: NSRect(x: point.x - 18, y: point.y - 18, width: 36, height: 36))
            stationExport?.start(source: self, event: event)
        }
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
            -> NSDragOperation
        { stationExport?.mask(context, allowStationBin: true) ?? .copy }
        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            guard let drag = stationExport, drag.matches(session) else { return }
            stationExport = nil
            drag.finish(operation)
        }
    }
}

/// A local drop can only request .delete for an actual in-app file drag.
/// The drag source owns the frozen batch and runs the same confirmation
/// and identity checks as when the Dock receives a file.
struct StationTrashButton: View {
    let rows: [StationItem]
    var labeled = false
    @ObservedObject var shelf = Station.shared
    @StationState private var hovering = false
    private var missing: Bool { !rows.isEmpty && rows.allSatisfy(\.unavailable) }
    var body: some View {
        let name = Station.deletionTitle(rows)
        HStack(spacing: 4) {
            Image(systemName: hovering ? "trash.fill" : missing ? "xmark.circle" : "trash")
            if labeled { Text(hovering ? "松开" : missing ? "移除" : "废纸篓") }
        }
        .font(.system(size: 12, weight: .medium))
        .frame(width: labeled ? 69 : 28, height: 29)
        .foregroundStyle(hovering ? Color.white : rows.isEmpty ? Color.secondary : Color.red)
        .background(hovering ? Color.red : Color.red.opacity(0.095), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            StationBin(hover: $hovering) { shelf.fileAction(rows) }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(name)
        .accessibilityAddTraits(.isButton).accessibilityAction { shelf.fileAction(rows) }
        .help(name + "。可将站内文件拖到这里。")
    }
}
struct StationBin: NSViewRepresentable {
    @Binding var hover: Bool
    let press: () -> Void
    func makeNSView(context: Context) -> Bin {
        let view = Bin()
        view.registerForDraggedTypes([.fileURL])
        return view
    }
    func updateNSView(_ view: Bin, context: Context) {
        view.change = { hover = $0 }
        view.action = press
    }
    final class Bin: NSView {
        var action: () -> Void = {}
        var change: (Bool) -> Void = { _ in }
        private var click = false
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { click = true }
        override func mouseDragged(with event: NSEvent) { click = false }
        override func mouseUp(with event: NSEvent) {
            defer { click = false }
            if click, bounds.contains(convert(event.locationInWindow, from: nil)) { action() }
        }
        private func accepts(_ sender: NSDraggingInfo) -> Bool {
            sender.draggingSource is StationOutbound && sender.draggingSourceOperationMask.contains(.delete)
        }
        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
            let ok = accepts(sender)
            change(ok)
            return ok ? .delete : []
        }
        override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
            accepts(sender) ? .delete : []
        }
        override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
            accepts(sender)
        }
        override func draggingExited(_ sender: NSDraggingInfo?) { change(false) }
        override func draggingEnded(_ sender: NSDraggingInfo) { change(false) }
        override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
            change(false)
            return accepts(sender)
        }
    }
}

struct StationDragHint: View {
    @StationState private var opened = false
    var body: some View {
        Button {
            opened.toggle()
        } label: {
            Image(systemName: "hand.draw").frame(width: 22, height: 22)
        }
        .buttonStyle(.plain)
        .help("如何用触控板三指拖出多项")
        .accessibilityLabel("三指拖移说明")
        .popover(isPresented: $opened) {
            VStack(alignment: .leading, spacing: 9) {
                Text("从中转站拖到其他应用").font(.headline)
                Text("在「文件夹」里浏览磁盘，双击打开，空格预览，回车改名。可把不同目录的文件加入「暂存」，一起拖到其他应用。")
                Text("把微信附件拖到桌宠或「暂存」区。若微信正在下载，等附件卡片出现后再拖出。需要保存到指定位置时，可直接拖到「文件夹」中的子文件夹。")
                Text("点左侧圆圈勾选文件，按住 Shift 可连续选择。把指针移到任一已选文件的名称、缩略图或「拖出」上，用三指拖到目标窗口后抬起。")
                Text("拖到程序坞的废纸篓，或选中后按 ⌘⌫。处理原件和文件夹时先核对路径。「移至历史」只收起卡片，不删除文件。")
                Text("支持的触控板可在「系统设置」→「辅助功能」→「指针控制」→「触控板选项」中启用拖移，将拖移样式设为「三指拖移」。")
                Text("也可以按住鼠标拖动。按 Esc 取消，文件和选择会保留。")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(16).frame(width: 285).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct StationThumbnail: View {
    let file: StationItem
    @StationState private var image: NSImage?
    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                Image(
                    systemName: file.unavailable ? "exclamationmark.triangle" : file.directory ? "folder.fill" : "doc.fill"
                ).font(.title2).foregroundStyle(.secondary)
            }
        }
        .frame(width: 38, height: 40)
        .task(id: file) {
            image = nil
            guard !file.unavailable else { return }
            if file.directory || !["图像", "音视频", "PDF"].contains(file.category) {
                image = NSWorkspace.shared.icon(forFile: file.url.path)
                return
            }
            let request = QLThumbnailGenerator.Request(
                fileAt: file.url, size: NSSize(width: 44, height: 44), scale: 2, representationTypes: .all)
            let result = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
            if !Task.isCancelled { image = result?.nsImage ?? NSWorkspace.shared.icon(forFile: file.url.path) }
        }
    }
}

struct StationPage: View {
    let storage: Bool
    @ObservedObject private var shelf = Station.shared
    @StationState private var hover = false
    @StationState private var search = ""
    @StationState private var order = "最新"
    @StationState private var filter = "全部"
    @StationState private var custom = 30
    @StationState private var showTimes = false
    @StationState private var manualConfirm = false
    @StationState private var release = false
    @StationState private var channels = ["系统分享", "AirDrop", "邮件", "信息"]
    private var visible: [StationItem] {
        shelf.items.filter {
            (!storage || $0.kind == .temporary)
                && (filter == "全部" || ($0.favorite && filter == "收藏") || ($0.unavailable && filter == "失效")
                    || $0.kind.rawValue == filter || $0.category == filter)
                && (search.isEmpty || $0.url.path.localizedCaseInsensitiveContains(search))
        }.sorted {
            if $0.pinned != $1.pinned { return $0.pinned }
            switch order {
            case "名称": return $0.shown.localizedStandardCompare($1.shown) == .orderedAscending
            case "大小": return $0.bytes > $1.bytes
            case "类型": return $0.suffix != $1.suffix ? $0.suffix < $1.suffix : $0.added > $1.added
            default: return $0.added > $1.added
            }
        }
    }
    private var picked: [StationItem] { visible.filter { shelf.selected.contains($0.id) } }
    private var urls: [URL] { picked.filter { !$0.unavailable }.map(\.url) }
    private var ids: Set<UUID> { Set(picked.map(\.id)) }
    private var valid: Bool { !picked.isEmpty && picked.count == urls.count }
    private var recommendation: String {
        #if STATION_VERIFY
            return picked.count > 1 ? "打包为 ZIP" : "转换"
        #else
            return FlowOp.suggest(urls).rawValue + "…"
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !storage {
                HStack(spacing: 14) {
                    Picker("视图", selection: $shelf.browsing) {
                        Label("暂存", systemImage: "tray").tag(false)
                        Label("文件夹", systemImage: "folder").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 197)
                    Text(shelf.browsing ? "当前目录中的原件" : "把不同位置的文件放在一起")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    if shelf.browsing {
                        Button {
                            shelf.folderFloat.go(shelf.folderPage.directory)
                            shelf.floating.browsing = true
                            shelf.showFloat()
                        } label: { Label("在小窗中打开", systemImage: "rectangle.on.rectangle") }
                        StationDragHint()
                    }
                }
            }
            if !storage { StationWeChatActions(shelf: shelf, browsing: shelf.browsing) }
            if !storage && shelf.browsing {
                StationBrowser(finder: shelf.folderPage)
            } else {
                shelfContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .quickLookPreview($shelf.preview)
    }

    private var shelfContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if storage { storageHeader } else { receiveHeader }
            if !storage, shelf.deniedWeChatFile != nil { StationCacheBar(recovery: shelf.cacheRecovery) }
            if !shelf.pending.isEmpty { sharePrompt }
            HStack {
                TextField("按名称、扩展名或路径搜索", text: $search).textFieldStyle(.roundedBorder)
                Picker("筛选", selection: $filter) {
                    ForEach(
                        ["全部", "收藏", "失效"] + (storage ? [] : StationItem.Kind.allCases.map(\.rawValue))
                            + Set(shelf.items.map(\.category)).sorted(), id: \.self
                    ) { Text($0) }
                }.labelsHidden().frame(width: 118)
                Picker("排序", selection: $order) {
                    ForEach(["最新", "名称", "类型", "大小"], id: \.self) { Text($0) }
                }.labelsHidden().frame(width: 88)
                Button {
                    shelf.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }.help("检查失效引用并刷新文件大小")
                StationDragHint()
            }
            fileList
            bottom
            HStack {
                if !shelf.undoTitle.isEmpty {
                    Button(shelf.undoTitle) { shelf.undoRemoval() }.controlSize(.small)
                }
                if shelf.message.isEmpty {
                    Text("拖到其他应用即可传递文件。⌘C 复制文件，⌘⌫ 移入废纸篓。").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(shelf.message).font(.caption).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .onAppear {
            DispatchQueue.main.async {
                shelf.refresh()
                channels = Station.services
                if !channels.contains(shelf.favoriteService) { shelf.favoriteService = "系统分享" }
            }
        }
        .sheet(isPresented: $showTimes) { timePanel }
        .alert("已核对接收方且全部文件都已送达？", isPresented: $manualConfirm) {
            Button("全部已送达") { shelf.confirmShared(urls) }
            Button("尚未确认", role: .cancel) {}
        } message: {
            Text("复制、拖出或打开分享面板都无法证明文件已送达。未确认时请继续保留。")
        }
        .alert("解除临时副本保护？", isPresented: $release) {
            Button("确认未在使用") {
                shelf.setRetention(ids, minutes: 0)
                showTimes = true
            }
            Button("继续保护", role: .cancel) {}
        } message: {
            Text("请先确认这些文件已完成分享、预览和转换，且不再被其他应用使用。")
        }
    }

    private var receiveHeader: some View {
        HStack(spacing: 12) {
            VStack(spacing: 6) {
                Label(hover ? "松开即可暂存" : "拖入文件、图片或文字", systemImage: "tray.and.arrow.down.fill")
                    .font(.headline)
                Text("微信附件收到后会显示在下方列表").font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }.frame(maxWidth: .infinity, minHeight: 68)
                .background(Color.accentColor.opacity(hover ? 0.22 : 0.07), in: RoundedRectangle(cornerRadius: 13))
                .overlay(
                    RoundedRectangle(cornerRadius: 13).stroke(
                        Color.accentColor.opacity(hover ? 1 : 0.55), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                )
                .overlay(StationReceiver(hovering: $hover))
                .help("微信和临时来源会保存独立副本，普通本地文件保留原件引用。")
            VStack(spacing: 8) {
                Button {
                    shelf.selectIntakeView()
                    shelf.showFloat()
                } label: {
                    Label("随身中转站", systemImage: "rectangle.on.rectangle").frame(minWidth: 103)
                }.help("打开置顶小窗，跨应用拖入和拖出")
                StationHandle(urls: valid ? urls : [], text: valid ? "拖出 \(urls.count) 项" : "选中后拖出")
                    .frame(width: 120)
            }
            VStack(alignment: .trailing, spacing: 8) {
                Button {
                    shelf.choose()
                } label: {
                    Label("添加文件", systemImage: "plus").frame(minWidth: 90)
                }
                .buttonStyle(.borderedProminent)
                Button {
                    shelf.receive(.general)
                } label: {
                    Label("粘贴内容", systemImage: "doc.on.clipboard").frame(minWidth: 90)
                }.keyboardShortcut("v")
            }
        }
    }

    private var storageHeader: some View {
        let clean = shelf.cleanable
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 24) {
                metric("站内项目", "\(shelf.count) 项")
                metric("临时副本", "\(shelf.temporaryCount) 份")
                metric("临时文件大小", Station.size(shelf.temporaryBytes))
                metric("可清理", Station.size(clean.reduce(0) { $0 + $1.bytes }))
                if let free = shelf.capacity { metric("磁盘可用", Station.size(free)) }
                Spacer()
                Button("预览并清理…") { shelf.clean(clean) }.disabled(clean.isEmpty)
            }
            HStack {
                Text("新副本默认保管")
                retentionPicker($shelf.defaultMinutes)
                Button("自定义…") {
                    custom = shelf.defaultMinutes
                    showTimes = true
                }
                Spacer()
                Text("收藏、固定和使用中的文件受保护。").font(.caption).foregroundStyle(.secondary)
            }
            Text("过期的临时文件会移至废纸篓。文件夹不自动清理，容量仅计索引中文件本身。").font(.caption).foregroundStyle(.secondary)
        }.padding(14).background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
    }
    private func metric(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit()
        }
    }
    private var fileList: some View {
        let rows = visible
        let selection = shelf.selected
        let selectedRows = rows.filter { selection.contains($0.id) }
        let scope = StationRowSelection(rows, selected: selection)
        return List(selection: $shelf.selected) {
            ForEach(rows) { item in
                HStack(spacing: 8) {
                    Button {
                        shelf.chooseRows(
                            [item.id], in: scope, modifiers: NSApp.currentEvent?.modifierFlags ?? [], additive: true)
                    } label: {
                        Image(systemName: selection.contains(item.id) ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 16)).frame(width: 21, height: 34)
                    }.buttonStyle(.plain).help("勾选或取消此项，Shift 连续选择")
                    HStack(spacing: 10) {
                        StationThumbnail(file: item)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 4) {
                                if item.pinned { Image(systemName: "pin.fill").font(.caption) }
                                if item.favorite {
                                    Image(systemName: "star.fill").foregroundStyle(.yellow).font(.caption)
                                }
                                Text(item.shown).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                            }
                            Text(
                                item.kind == .temporary || item.unavailable ? item.sourceLabel : item.url.deletingLastPathComponent().path
                            )
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(item.directory ? "文件夹" : "\(item.suffix)   ·   \(item.sizeText)").font(.caption.monospacedDigit())
                            Text(
                                item.added.formatted(
                                    .dateTime.month().day().hour().minute().locale(Locale(identifier: "zh_CN")))
                            ).font(.caption2).foregroundStyle(.secondary)
                        }
                        TimelineView(.periodic(from: .now, by: 60)) { tick in
                            Text(item.detail(now: tick.date)).font(.caption).foregroundStyle(
                                item.unavailable ? Color.orange : Color.secondary)
                        }.frame(width: 100, alignment: .trailing)
                    }
                    .frame(maxWidth: .infinity)
                    .overlay {
                        StationDrag(urls: scope.payload(for: [item]), intakeHover: storage ? nil : $hover) { flags in
                            shelf.chooseRows([item.id], in: scope, modifiers: flags, additive: false)
                        }
                    }
                    if item.needsReimport == true && !item.missing {
                        Button("重新选取") { shelf.reselectWeChat(item) }.buttonStyle(.borderless)
                            .help("仅重新选取这份文件，或从微信直接拖入")
                    }
                    Button {
                        shelf.fileAction([item])
                    } label: {
                        Image(systemName: item.unavailable ? "xmark.circle" : "trash")
                            .frame(width: 23, height: 30).contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                        .disabled(shelf.busy && !item.unavailable)
                        .help(Station.deletionTitle([item])).accessibilityLabel(Station.deletionTitle([item]))
                }
                .padding(.vertical, 5).tag(item.id).help(item.url.path)
                .contextMenu { commands(selection.contains(item.id) ? selectedRows : [item]) }
            }
        }
        .listStyle(.inset)
        .onDeleteCommand { shelf.fileAction(selectedRows) }
        .onKeyPress(keys: ["c", "a", .delete, .deleteForward]) { key in
            if key.modifiers == .command && key.key == "a" {
                shelf.selected = Set(rows.map(\.id))
                return .handled
            }
            if key.modifiers == .command && key.key == "c" && valid {
                shelf.copy(urls)
                return .handled
            }
            if (key.key == .delete || key.key == .deleteForward) &&
                (key.modifiers.isEmpty || key.modifiers == .command) && !selectedRows.isEmpty {
                shelf.fileAction(selectedRows)
                return .handled
            }
            return .ignored
        }
        .overlay {
            if rows.isEmpty {
                ContentUnavailableView(
                    search.isEmpty && filter == "全部" ? (storage ? "暂无临时副本" : "文件站是空的") : "没有匹配的文件",
                    systemImage: storage ? "externaldrive" : "tray",
                    description: Text(storage ? "仅显示应用接收的临时内容。" : "把文件拖到这里，或按 ⌘V 暂存。"))
                    .overlay { if !storage { StationReceiver(hovering: $hover) } }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .frame(minHeight: 112)
    }
    @ViewBuilder private func commands(_ group: [StationItem]) -> some View {
        let files = group.filter { !$0.unavailable }.map(\.url)
        let keys = Set(group.map(\.id))
        if let first = group.first, !first.unavailable && files.count == group.count {
            Button("快速查看") { shelf.preview = first.url }
            if group.count == 1 {
                Button("打开") {
                    shelf.hold(files)
                    NSWorkspace.shared.open(first.url)
                }
                if !storage, first.kind != .temporary {
                    Button(first.directory ? "在中转站中打开文件夹" : "在中转站浏览所在文件夹") {
                        if shelf.folderPage.go(first.directory ? first.url : first.url.deletingLastPathComponent()) {
                            shelf.browsing = true
                        }
                    }
                }
                if first.category == "图像" { Button("复制图片") { shelf.copy(files, picture: true) } }
                Button("重命名并存为副本…") { shelf.saveCopies(files, rename: true) }
            }
            Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting(files) }
            Button("复制文件") { shelf.copy(files) }
            Button("复制并打开 ChatGPT") { shelf.share(files, service: "复制并打开 ChatGPT") }
            Button("复制路径") { shelf.copy(files, paths: true) }
            Button("保存副本至…") { shelf.saveCopies(files) }.disabled(shelf.saving)
            Divider()
            Button("格式转换与打包…") { shelf.route(files, 0) }
            Button("运行工作流…") { shelf.route(files, 1) }
            Button("系统分享…") { shelf.share(files) }
            Button("已自行完成分享…") {
                shelf.selected = keys
                manualConfirm = true
            }
            Divider()
        }
        if group.count == 1, let row = group.first, row.needsReimport == true, !row.missing {
            Button("重新选取微信文件…") { shelf.reselectWeChat(row) }
        }
        if !group.isEmpty {
            let pin = !group.allSatisfy(\.pinned)
            let star = !group.allSatisfy(\.favorite)
            Button(pin ? "固定到顶部" : "取消固定") {
                shelf.update(keys) {
                    $0.pinned = pin
                    if pin { $0.expires = nil }
                }
            }
            Button(star ? "加入收藏" : "取消收藏") {
                shelf.update(keys) {
                    $0.favorite = star
                    if star { $0.expires = nil }
                }
            }
            if group.contains(where: { $0.kind == .temporary }) {
                Button("调整保管时间…") {
                    shelf.selected = keys
                    if group.contains(where: { $0.holdReason != nil }) { release = true } else { showTimes = true }
                }.disabled(shelf.busy)
                Button("清理临时副本…") { shelf.clean(group) }.disabled(!group.contains(where: shelf.canClean))
            }
            if group.contains(where: { $0.inHistory == true }) {
                Button("放回随身中转站") { shelf.reactivate(keys) }
            } else {
                Button("从随身中转站移至历史") { shelf.moveToHistory(keys) }
            }
            if group.allSatisfy({ $0.kind != .temporary || $0.unavailable }), !group.allSatisfy(\.unavailable) {
                Button("仅移出文件站，保留磁盘文件") { shelf.removeReferences(keys) }
            }
            Divider()
            Button(Station.deletionTitle(group), role: .destructive) { shelf.fileAction(group) }
                .disabled(shelf.busy && !group.allSatisfy(\.unavailable))
        }
    }
    private var bottom: some View {
        HStack {
            Text("\(picked.count) / \(visible.count) 项").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Button {
                shelf.selected = picked.count == visible.count ? [] : Set(visible.map(\.id))
            } label: {
                Text(picked.count == visible.count && !visible.isEmpty ? "取消全选" : "全选")
            }.disabled(visible.isEmpty)
            Spacer()
            Button("预览") { shelf.preview = urls.first }.disabled(!valid).keyboardShortcut(.space, modifiers: [])
            Button(valid ? recommendation : "转换") { shelf.route(urls, 0) }.disabled(!valid).help("在转换工具中检查推荐操作与可用引擎")
            Button { shelf.route(urls, 1) } label: {
                Image(systemName: "arrow.triangle.branch")
            }.disabled(!valid).help("运行工作流…").accessibilityLabel("运行工作流")
            Button("复制") { shelf.copy(urls) }.disabled(!valid).help("复制文件，到聊天窗口按 ⌘V")
            StationTrashButton(rows: picked)
            Menu {
                ForEach(channels, id: \.self) { name in
                    Button(name) { shelf.share(urls, service: name) }
                }
                Divider()
                Picker("置顶渠道", selection: $shelf.favoriteService) {
                    ForEach(channels, id: \.self) { Text($0) }
                }
                Button("已自行完成分享…") { manualConfirm = true }
            } label: {
                Label(shelf.favoriteService, systemImage: "square.and.arrow.up")
            } primaryAction: {
                shelf.share(urls, service: shelf.favoriteService)
            }
            .fixedSize().disabled(!valid)
            Menu {
                commands(picked)
            } label: {
                Image(systemName: "ellipsis.circle")
            }.fixedSize().disabled(picked.isEmpty)
        }
    }

    private func retentionPicker(_ selection: Binding<Int>) -> some View {
        Picker("保管期限", selection: selection) {
            Text("手动清理").tag(0)
            Text("10 分钟").tag(10)
            Text("1 小时").tag(60)
            Text("24 小时").tag(1440)
            if ![0, 10, 60, 1440].contains(selection.wrappedValue) {
                Text("\(selection.wrappedValue) 分钟").tag(selection.wrappedValue)
            }
        }.labelsHidden().frame(width: 132)
    }
    private var timePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("临时副本保管时间").font(.title2.bold())
            retentionPicker($custom)
            HStack {
                Text("自定义分钟数")
                TextField("0 为手动", value: $custom, format: .number).frame(width: 100)
                Stepper("", value: $custom, in: 0...525600).labelsHidden()
            }
            Text("计时从现在开始。收藏、固定和共享中的副本不会过期。").foregroundStyle(.secondary).font(.caption)
            HStack {
                Button("取消") { showTimes = false }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("设为接收默认值") {
                    shelf.defaultMinutes = custom
                    showTimes = false
                }
                .disabled(custom < 0 || custom > 525600)
                Button("应用于所选") {
                    shelf.setRetention(ids, minutes: custom)
                    showTimes = false
                }.buttonStyle(.borderedProminent)
                    .disabled(
                        custom < 0 || custom > 525600
                            || !picked.contains(where: { $0.kind == .temporary && !$0.protected }) || shelf.busy)
            }
        }.padding(24)
    }
    private var sharePrompt: some View {
        HStack {
            Text("这 \(shelf.pending.count) 项还需要我帮你留着吗？").font(.headline)
            Spacer()
            Button("保留") { shelf.resolveShare("保留") }
            Menu("更多") {
                Button("另存至…") { shelf.resolveShare("保存") }
                Button("仅清理临时副本，保留结果…") { shelf.resolveShare("清理") }.disabled(shelf.busy)
                if shelf.pending.count == 1,
                    shelf.items.contains(where: { $0.url == shelf.pending.first && $0.kind == .file && !$0.protected })
                {
                    Button("原文件移入废纸篓…") { shelf.resolveShare("废纸篓") }
                }
            }.fixedSize()
            Button("稍后") { shelf.resolveShare("稍后") }
        }.padding(10).background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
    }
}
