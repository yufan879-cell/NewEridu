import ImageIO
import QuickLook
import SwiftUI

struct StationBatch: Identifiable {
    let id: UUID
    var files: [StationItem]
    var ids: Set<UUID> { Set(files.map(\.id)) }
    var urls: [URL] { files.filter { !$0.unavailable }.map(\.url) }
}

extension Station {
    func batches(history: Bool) -> [StationBatch] {
        var rows = [StationBatch]()
        var positions = [UUID: Int]()
        for file in items where (file.inHistory == true) == history {
            let key = file.batchID ?? file.id
            if let i = positions[key] {
                rows[i].files.append(file)
            } else {
                positions[key] = rows.count
                rows.append(StationBatch(id: key, files: [file]))
            }
        }
        return rows
    }
    func toggleSelection(_ ids: Set<UUID>) {
        if ids.isSubset(of: selected) { selected.subtract(ids) } else { selected.formUnion(ids) }
    }
    func makeBadgeURLs() -> [URL] {
        let picks = items.filter { selected.contains($0.id) && $0.inHistory != true }
        if !picks.isEmpty { return picks.contains(where: \.unavailable) ? [] : picks.map(\.url) }
        guard let first = items.first(where: { !$0.unavailable && $0.inHistory != true }) else { return [] }
        guard let key = first.batchID else { return [first.url] }
        let batch = items.filter { $0.batchID == key && $0.inHistory != true }
        return batch.contains(where: \.unavailable) ? [] : batch.map(\.url)
    }
    var floatVisible: Bool { floating.panel?.isVisible == true }
    /// Only explicit intake routes should switch tabs. Adding a selection
    /// while browsing a folder must leave that browser in place.
    func selectIntakeView() {
        if browsing { browsing = false }
        if floating.browsing { floating.browsing = false }
        if floating.history { floating.history = false }
    }
    func showFloat(near: NSRect? = nil) { floating.show(near: near, expand: true) }
    func toggleFloat(near: NSRect? = nil) {
        if floatVisible { hideFloat() } else { showFloat(near: near) }
    }
    func hideFloat(temporarily: Bool = false) { floating.hide(temporarily: temporarily) }
    func restoreFloat() {
        if floating.settings.open && !floatVisible { floating.show(near: nil, expand: false) }
    }
}

/// Keep the panel's intent separate from its visibility while pets are hidden.
/// Store top-right position so compacting never moves the close control.
struct StationFloatSettings: Codable {
    var open = false
    var compact = false
    var corner: NSPoint?
    static var url: URL { appHome.appendingPathComponent("Station/float.json") }
    static func load() -> StationFloatSettings {
        guard let data = try? Data(contentsOf: url),
            let decoded = try? JSONDecoder().decode(Self.self, from: data)
        else { return Self() }
        return decoded
    }
    func save() throws { try JSONEncoder().encode(self).write(to: Self.url, options: .atomic) }
    mutating func hide(temporarily: Bool) { if !temporarily { open = false } }
    func placement(near target: CGRect?, screens: [CGRect], main: CGRect) -> CGRect {
        let size = compact ? CGSize(width: 266, height: 64) : CGSize(width: 408, height: 490)
        let screen: CGRect
        let origin: CGPoint
        if let target {
            screen = screens.first(where: { $0.contains(CGPoint(x: target.midX, y: target.midY)) }) ?? main
            let x = target.maxX + size.width + 14 <= screen.maxX ? target.maxX + 14 : target.minX - 14 - size.width
            origin = CGPoint(x: x, y: target.midY - size.height / 2)
        } else if let corner,
            let host = screens.first(where: {
                $0.contains(CGPoint(x: corner.x - 1, y: corner.y - 1))
            })
        {
            screen = host
            origin = CGPoint(x: corner.x - size.width, y: corner.y - size.height)
        } else {
            screen = main
            origin = CGPoint(x: main.maxX - size.width - 24, y: main.maxY - size.height - 36)
        }
        let width = min(size.width, screen.width)
        let height = min(size.height, screen.height)
        return CGRect(
            x: min(max(screen.minX, origin.x), screen.maxX - width),
            y: min(max(screen.minY, origin.y), screen.maxY - height),
            width: width, height: height)
    }
}

final class StationFloat: NSObject, ObservableObject, NSWindowDelegate {
    private weak var station: Station?
    fileprivate private(set) var panel: NSPanel?
    @Published private(set) var settings = StationFloatSettings.load()
    @Published fileprivate var hover = false
    @Published fileprivate var history = false
    @Published var browsing = false
    private var moving = false
    private var pendingMove: DispatchWorkItem?
    private var screenObserver: NSObjectProtocol?
    init(station: Station) { self.station = station }
    deinit {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }
    private func save() {
        do { try settings.save() } catch { station?.message = "小窗位置未能保存。" }
    }
    private func remember() {
        guard let frame = panel?.frame else { return }
        let corner = CGPoint(x: frame.maxX, y: frame.maxY)
        if corner != settings.corner { settings.corner = corner }
    }
    func windowDidMove(_ notification: Notification) {
        guard !moving else { return }
        pendingMove?.cancel()
        let task = DispatchWorkItem { [weak self] in
            self?.remember()
            self?.save()
        }
        pendingMove = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: task)
    }
    func receivedFiles() {
        if history && panel?.isVisible == true { history = false }
    }
    private func place(_ near: NSRect?) {
        guard let panel, let main = NSScreen.main?.visibleFrame else { return }
        moving = true
        panel.setFrame(
            settings.placement(near: near, screens: NSScreen.screens.map(\.visibleFrame), main: main),
            display: true)
        moving = false
        remember()
        save()
    }
    fileprivate func resize() {
        pendingMove?.cancel()
        remember()
        settings.compact.toggle()
        place(nil)
    }
    func show(near: NSRect?, expand: Bool) {
        guard let station else { return }
        if panel == nil {
            let window = StationPanelWindow(
                contentRect: NSRect(x: 0, y: 0, width: 376, height: 456),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            window.isFloatingPanel = true
            window.becomesKeyOnlyIfNeeded = true
            window.hidesOnDeactivate = false
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = true
            window.title = "随身中转站"
            window.contentView = StationPanelHost(owner: self, shelf: station)
            panel = window
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in
                if self?.panel?.isVisible == true { self?.place(nil) }
            }
        }
        settings.open = true
        if expand {
            settings.compact = false
            history = false
        }
        place(panel?.isVisible == true ? nil : near)
        panel?.orderFrontRegardless()
    }
    func hide(temporarily: Bool) {
        pendingMove?.cancel()
        remember()
        settings.hide(temporarily: temporarily)
        hover = false
        panel?.orderOut(nil)
        if !temporarily {
            panel?.delegate = nil
            panel?.contentView = nil
            panel = nil
            if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
            screenObserver = nil
        }
        save()
    }
}

final class StationPanelWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if isKeyWindow, (contentView as? StationPanelHost)?.shortcut(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
    override var canBecomeMain: Bool { false }
}

/// Descendants own normal clicks. Their nearest registered ancestor accepts
/// inbound drops even when a file is released on a thumbnail or on a button.
private final class StationPanelHost: NSView {
    private weak var owner: StationFloat?
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {
        if !shortcut(event) { super.keyDown(with: event) }
    }
    func shortcut(_ event: NSEvent) -> Bool {
        guard let shelf, let owner, !owner.browsing, !owner.settings.compact, window?.attachedSheet == nil else { return false }
        let flags = event.modifierFlags.intersection([.command,.control,.option,.shift])
        let rows = shelf.batches(history: owner.history).flatMap(\.files)
        let selection = rows.filter { shelf.selected.contains($0.id) }
        let links = selection.filter { !$0.unavailable }.map(\.url)
        if flags == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a": shelf.selected = Set(rows.map(\.id)); return true
            case "c":
                if !links.isEmpty, links.count == selection.count { shelf.copy(links) }
                return true
            case "v":
                if !event.isARepeat { shelf.receive(.general) }
                return true
            case "z":
                if !event.isARepeat, !shelf.undoTitle.isEmpty { shelf.undoRemoval() }
                return true
            default: break
            }
        }
        if flags.isEmpty && event.keyCode == 53 {
            if selection.isEmpty { shelf.hideFloat() } else { shelf.selected.subtract(selection.map(\.id)) }
            return true
        }
        if (flags.isEmpty || flags == .command) && [51,117].contains(event.keyCode) {
            if !event.isARepeat, !selection.isEmpty { shelf.fileAction(selection) }
            return true
        }
        return false
    }
    private weak var shelf: Station?
    init(owner: StationFloat, shelf: Station) {
        self.owner = owner
        self.shelf = shelf
        super.init(frame: NSRect(x: 0, y: 0, width: 376, height: 456))
        let view = NSHostingView(rootView: StationPanelBody(shelf: shelf, ui: owner))
        view.sizingOptions = []
        view.autoresizingMask = [.width, .height]
        view.frame = bounds
        addSubview(view)
        registerForDraggedTypes(Station.dropTypes)
    }
    required init?(coder: NSCoder) { nil }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if owner?.browsing == true, let table = sender.draggingSource as? StationDirectoryTable.Table,
            table.window === window { return [] }
        let op = Station.offeredOperation(sender)
        owner?.hover = !op.isEmpty
        return op
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { owner?.hover = false }
    override func draggingEnded(_ sender: NSDraggingInfo) { owner?.hover = false }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        owner?.hover = false
        if let owner, owner.browsing, !owner.settings.compact {
            if let table = sender.draggingSource as? StationDirectoryTable.Table, table.window === window { return false }
            return !Station.offeredOperation(sender).isEmpty && shelf?.folderFloat.receive(sender.draggingPasteboard, isDrop: true, sender: sender) == true
        }
        guard !Station.offeredOperation(sender).isEmpty, shelf?.receiveDrop(sender) == true else {
            return false
        }
        owner?.history = false
        if owner?.settings.compact == true { owner?.browsing = false }
        return true
    }
}

private struct StationGrip: NSViewRepresentable {
    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ nsView: Grip, context: Context) {}
    final class Grip: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }
}

struct StationHandle: View {
    let urls: [URL]
    let text: String
    @PanelState private var hovering = false
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "circle.grid.3x3.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(urls.isEmpty ? Color.secondary : Color.accentColor)
            Text(text).lineLimit(1)
        }
        .font(.system(size: 12, weight: .semibold))
        .frame(maxWidth: .infinity, minHeight: 29)
        .foregroundStyle(urls.isEmpty ? Color.secondary : Color.primary)
        .background(
            urls.isEmpty ? Color.secondary.opacity(0.09) : Color.accentColor.opacity(hovering ? 0.33 : 0.17),
            in: RoundedRectangle(cornerRadius: 9)
        )
        .overlay { if !urls.isEmpty { StationDrag(urls: urls) } }
        .onHover { hovering = $0 }
        .help(urls.isEmpty ? "请选中可用文件" : "拖到其他应用可传递文件，拖到程序坞的废纸篓可移走。原件、结果和文件夹会先确认。")
    }
}

private typealias PanelState<Value> = SwiftUI.State<Value>

/// The small transfer panel can stay non-key while another application is
/// active. Keep a stable symbol when the system icon service has no preview.
private struct StationPanelThumbnail: View {
    let item: StationItem
    @PanelState private var image: CGImage?

    private var picture: Bool {
        !item.directory
            && (item.category == "图像"
                || [
                    "png", "jpg", "jpeg", "gif", "heic", "heif", "tiff", "tif", "webp", "bmp", "avif",
                ].contains(item.url.pathExtension.lowercased()))
    }

    private var symbol: String {
        if item.unavailable { return "exclamationmark.triangle" }
        if item.directory { return "folder.fill" }
        if picture { return "photo" }
        switch item.category {
        case "PDF": return "doc.richtext"
        case "压缩包": return "doc.zipper"
        case "音视频": return "play.rectangle"
        default: return "doc.text"
        }
    }

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 2).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            } else {
                Image(systemName: symbol).font(.system(size: 23))
                    .foregroundStyle(item.unavailable ? Color.orange : item.directory ? Color.accentColor : Color.secondary)
            }
        }
        .frame(width: 38, height: 40)
        .task(id: item) {
            image = nil
            guard !item.unavailable, picture, !Task.isCancelled else { return }
            let file = item.url
            let thumbnail = await Task.detached(priority: .utility) { () -> CGImage? in
                guard
                    let source = CGImageSourceCreateWithURL(
                        file as CFURL,
                        [
                            kCGImageSourceShouldCache: false
                        ] as CFDictionary)
                else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(
                    source, 0,
                    [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceShouldCacheImmediately: true,
                        kCGImageSourceThumbnailMaxPixelSize: 96,
                    ] as CFDictionary)
            }.value
            if !Task.isCancelled { image = thumbnail }
        }
    }
}

private struct StationPanelBody: View {
    @ObservedObject var shelf: Station
    @ObservedObject var ui: StationFloat
    @PanelState private var expanded = Set<UUID>()

    var body: some View {
        Group {
            if ui.settings.compact { compact } else { full }
        }
        .padding(ui.settings.compact ? 10 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 19))
        .overlay {
            RoundedRectangle(cornerRadius: 19)
                .strokeBorder(ui.hover ? Color.accentColor : Color.primary.opacity(0.16), lineWidth: ui.hover ? 3 : 1)
                .allowsHitTesting(false)
            if ui.hover {
                ZStack {
                    RoundedRectangle(cornerRadius: 18).fill(Color.accentColor.opacity(0.13))
                    Label(ui.browsing && !ui.settings.compact ? "松开即可接收" : "松开即可暂存", systemImage: "tray.and.arrow.down.fill")
                        .font(.headline).padding(11).background(.thickMaterial, in: Capsule())
                }.allowsHitTesting(false)
            }
        }
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .quickLookPreview($shelf.preview)
    }

    private var grip: some View {
        Image(systemName: "arrow.up.and.down.and.arrow.left.and.right").font(.headline)
            .foregroundStyle(.secondary).frame(width: 25, height: 32)
            .overlay(StationGrip()).help("拖动此处移动小窗")
    }
    private var close: some View {
        Button {
            shelf.hideFloat()
        } label: {
            Image(systemName: "xmark").frame(width: 22, height: 22)
        }.buttonStyle(.plain).help("关闭小窗，文件在文件站保留")
    }
    private var compact: some View {
        let files = shelf.badgeURLs
        let count = shelf.items.filter { $0.inHistory != true }.count
        return HStack(spacing: 7) {
            grip
            Button {
                ui.history = false
                ui.resize()
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Label("中转站", systemImage: "chevron.down").font(.headline)
                    Text(shelf.receivingCount > 0 ? "接收 \(shelf.receivingCount) 项中" :
                        shelf.deniedWeChatFile != nil ? "附件待收" :
                        count == 0 ? "拖放到这里" : (shelf.selected.isEmpty ? "最近一组" : "共 \(count) 项"))
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }.frame(width: 76, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help("展开随身中转站")
            StationHandle(urls: files, text: files.isEmpty ? "等待拖入" : "拖出 \(files.count) 项")
            close
        }
    }

    private var full: some View {
        let groups = shelf.batches(history: ui.history)
        let rows = groups.flatMap(\.files)
        let scope = StationRowSelection(rows, selected: shelf.selected)
        let picks = rows.filter { shelf.selected.contains($0.id) }
        let picked = scope.selected
        let valid = !picks.isEmpty && !picks.contains(where: \.unavailable)
        let links = scope.urls
        return VStack(spacing: 10) {
            HStack(spacing: 8) {
                grip
                Text("随身中转站").font(.system(size: 16, weight: .semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(StationGrip()).help("拖动标题移动小窗")
                StationDragHint()
                Button {
                    if ui.browsing { shelf.folderFloat.receive(.general, isDrop: false) }
                    else { shelf.receive(.general) }
                } label: {
                    Image(systemName: "doc.on.clipboard").frame(width: 21, height: 22)
                }.buttonStyle(.plain).help("粘贴文件、截图或文本")
                Button("文件站") {
                    if ui.browsing { shelf.folderPage.go(shelf.folderFloat.directory) }
                    shelf.browsing = ui.browsing
                    shelf.onRoute([], 2)
                }
                    .controlSize(.small).help("打开完整文件站，管理临时副本与分享")
                Button {
                    ui.resize()
                } label: {
                    Image(systemName: "chevron.up").frame(width: 22, height: 22)
                }.buttonStyle(.plain).help("收成小条，仍可接收和拖出")
                close
            }
            HStack(spacing: 10) {
                Picker("视图", selection: Binding<Int>(
                    get: { ui.browsing ? 2 : ui.history ? 1 : 0 },
                    set: { tab in ui.browsing = tab == 2; ui.history = tab == 1 }
                )) {
                    Text("暂存").tag(0)
                    Text("历史").tag(1)
                    Text("文件夹").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 178)
                Spacer(minLength: 0)
                if ui.browsing {
                    Text("拖入子文件夹可直接保存").font(.caption).foregroundStyle(.secondary)
                } else {
                    Button {
                        shelf.refresh()
                    } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 20, height: 20)
                    }.buttonStyle(.plain).help("检查失效引用并刷新文件大小")
                    Button(picks.count == rows.count && !rows.isEmpty ? "取消全选" : "全选") {
                        if picks.count == rows.count {
                            shelf.selected.subtract(picked)
                        } else {
                            shelf.selected.formUnion(rows.map(\.id))
                        }
                    }.buttonStyle(.link).disabled(rows.isEmpty)
                }
            }
            StationWeChatActions(shelf: shelf, browsing: ui.browsing)
            if ui.browsing {
                StationBrowser(finder: shelf.folderFloat, small: true)
            } else {
                shelfRows(rows, groups: groups, scope: scope, picks: picks, picked: picked, valid: valid, links: links)
            }
        }
    }

    private func shelfRows(_ rows: [StationItem], groups: [StationBatch], scope: StationRowSelection,
                           picks: [StationItem], picked: Set<UUID>, valid: Bool, links: [URL]) -> some View {
        VStack(spacing: 10) {
            if shelf.deniedWeChatFile != nil { StationCacheBar(recovery: shelf.cacheRecovery) }
            if rows.isEmpty {
                let pending = !ui.history && (shelf.receivingCount > 0 || shelf.deniedWeChatFile != nil)
                VStack(spacing: 9) {
                    Image(systemName: ui.history ? "clock.arrow.circlepath" : pending ? "doc.badge.clock" : "tray.and.arrow.down")
                        .font(.system(size: 31, weight: .medium)).foregroundStyle(Color.accentColor)
                    Text(ui.history ? "暂无收起的文件" : pending ? "附件尚未就绪" : "把文件或截图拖到这里").font(.headline)
                    Text(ui.history ? "移至历史后仍能拖出，也可以放回暂存。" :
                         pending ? "收取成功后，文件会显示在这里。" : "微信附件直接拖进小窗，收到后就能拖出。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.accentColor.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.accentColor.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(groups) { batch in
                            card(batch.files, batch: batch.id, scope: scope)
                            if expanded.contains(batch.id) && batch.files.count > 1 {
                                ForEach(batch.files) { row in
                                    card([row], batch: nil, scope: scope).padding(.leading, 19)
                                }
                            }
                        }
                    }.padding(.trailing, 3)
                }.frame(maxHeight: .infinity)
            }
            if !shelf.pending.isEmpty {
                HStack {
                    Text("\(shelf.pending.count) 项分享完成，请核对接收。").lineLimit(1)
                    Spacer()
                    Button("保留") { shelf.resolveShare("保留") }
                    Button("管理") { shelf.onRoute([], 2) }
                }.controlSize(.small).font(.caption)
            }
            Divider()
            HStack(spacing: 8) {
                StationHandle(urls: links, text: picks.isEmpty ? "选中后拖出" : valid ? "拖出所选 \(links.count) 项" : "含失效文件")
                Button { shelf.copy(links) } label: {
                    Label("复制", systemImage: "doc.on.doc")
                }.disabled(!valid).help("复制所选文件，可到目标应用按 ⌘V")
                StationTrashButton(rows: picks, labeled: true)
                Menu {
                    actions(picks)
                    Divider()
                    Button("清除选择") { shelf.selected.subtract(picked) }.disabled(picked.isEmpty)
                    Button("添加文件…") { shelf.choose() }
                    Button("管理临时副本…") { shelf.onRoute([], 2) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }.menuStyle(.borderlessButton).fixedSize()
            }
            HStack(spacing: 8) {
                Text(shelf.message.isEmpty ? "勾选多项后，可以一起拖到其他应用。" : shelf.message)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(shelf.message)
                if !shelf.undoTitle.isEmpty {
                    Button(shelf.undoTitle) { shelf.undoRemoval() }.controlSize(.small)
                }
            }.frame(height: 29)
        }
    }

    @ViewBuilder private func actions(_ files: [StationItem]) -> some View {
        let ids = Set(files.map(\.id))
        let urls = files.map(\.url)
        let valid = !files.contains(where: \.unavailable)
        if let item = files.first {
            if files.count == 1 && item.needsReimport == true && !item.missing {
                Button("重新选取微信文件…") { shelf.reselectWeChat(item) }
            }
            if valid {
                if files.count == 1 {
                    Button("快速查看") { shelf.preview = item.url }
                    if item.kind != .temporary {
                        Button(item.directory ? "浏览文件夹" : "浏览所在文件夹") {
                            if shelf.folderFloat.go(item.directory ? item.url : item.url.deletingLastPathComponent()) {
                                ui.browsing = true
                            }
                        }
                    }
                    Button("打开") {
                        shelf.hold(urls)
                        NSWorkspace.shared.open(item.url)
                    }
                }
                Button("复制文件") { shelf.copy(urls) }
                if files.count == 1 && item.category == "图像" {
                    Button("复制图片") { shelf.copy(urls, picture: true) }
                }
                Button("复制路径") { shelf.copy(urls, paths: true) }
                Button("复制并打开 ChatGPT") { shelf.share(urls, service: "复制并打开 ChatGPT") }
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting(urls) }
                Button("保存副本至…") { shelf.saveCopies(urls) }.disabled(shelf.saving)
                Divider()
                Button("系统分享…") { shelf.share(urls, service: "系统分享", anchor: ui.panel?.contentView) }
                Button("转换与打包…") { shelf.route(urls, 0) }
                Button("运行工作流…") { shelf.route(urls, 1) }
                Divider()
            }
            Button(ui.history ? "放回暂存" : "移至历史") {
                if ui.history {
                    shelf.reactivate(ids)
                    ui.history = false
                } else { shelf.moveToHistory(ids) }
            }
            if !files.allSatisfy(\.unavailable) && files.allSatisfy({ $0.kind != .temporary || $0.unavailable }) {
                Button("仅移出文件站，保留磁盘文件") { shelf.removeReferences(ids) }
            }
            Button(Station.deletionTitle(files), role: .destructive) { shelf.fileAction(files) }
                .disabled(shelf.busy && !files.allSatisfy(\.unavailable))
        }
    }

    @ViewBuilder private func card(_ files: [StationItem], batch: UUID?, scope: StationRowSelection) -> some View {
        if let item = files.first {
            let ids = Set(files.map(\.id))
            let count = ids.intersection(shelf.selected).count
            let all = count == ids.count
            let multi = files.count > 1
            let valid = !files.contains(where: \.unavailable)
            let links = scope.payload(for: files)
            let menuRows = scope.menuRows(for: files)
            let open = batch.map(expanded.contains) ?? false
            let activate: (NSEvent.ModifierFlags) -> Void = { flags in
                if multi, let batch, !flags.contains(.shift), !flags.contains(.command) {
                    if open { expanded.remove(batch) } else { expanded.insert(batch) }
                } else {
                    shelf.chooseRows(ids, in: scope, modifiers: flags, additive: false)
                }
            }
            HStack(spacing: 8) {
                Button {
                    shelf.chooseRows(ids, in: scope, modifiers: NSApp.currentEvent?.modifierFlags ?? [], additive: true)
                } label: {
                    Image(systemName: all ? "checkmark.circle.fill" : count > 0 ? "minus.circle.fill" : "circle")
                        .font(.system(size: 17)).foregroundStyle(count > 0 ? Color.accentColor : Color.secondary)
                        .frame(width: 20, height: 32)
                }.buttonStyle(.plain).help("勾选或取消，按住 Shift 连续选择")
                Button {
                    activate(NSApp.currentEvent?.modifierFlags ?? [])
                } label: {
                    HStack(spacing: 8) {
                        StationPanelThumbnail(item: item)
                            .background {
                                if multi {
                                    RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.14))
                                        .rotationEffect(
                                            .degrees(8))
                                }
                            }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 4) {
                                Text(item.shown).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                                if multi { Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption2) }
                            }
                            Text(
                                multi
                                    ? "已选 \(count)/\(files.count) 项 · \(open ? "收起" : "展开挑选")"
                                    : "\(item.sourceLabel) · \(item.sizeText)"
                            )
                            .font(.caption).lineLimit(1).foregroundStyle(valid ? Color.secondary : Color.orange)
                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay { StationDrag(urls: links, click: activate) }
                .help(multi ? "点击展开。拖动已勾选的卡片可一次带走全部所选文件。" : item.url.path)
                if valid {
                    StationHandle(
                        urls: links, text: links.isEmpty ? "失效" : count > 0 ? "拖 \(links.count) 项" : multi ? "拖整组" : "拖出"
                    ).frame(width: 68)
                } else if !multi && item.needsReimport == true && !item.missing {
                    Button("重新选取") { shelf.reselectWeChat(item) }
                        .buttonStyle(.bordered).controlSize(.small)
                        .help("选择原来的微信文件以保存副本，或从微信重新拖入")
                } else if !multi {
                    Button { shelf.fileAction(files) } label: {
                        Image(systemName: "xmark.circle").frame(width: 24, height: 28)
                    }.buttonStyle(.plain).help("移除失效记录").accessibilityLabel("移除失效记录")
                }
                Menu {
                    actions(menuRows)
                } label: {
                    Image(systemName: "ellipsis.circle").frame(width: 21, height: 24)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help("查看、复制、移至历史或移入废纸篓")
            }
            .padding(8)
            .background(
                count > 0 ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.07),
                in: RoundedRectangle(cornerRadius: 11))
            .contextMenu { actions(menuRows) }
        }
    }
}
