import SwiftUI
import AppKit

/// The two browsers and the shelf share an explicit, session-only grant.
/// No chat paths, directory bookmarks or lists of attachments are persisted.
final class StationCacheConnection: ObservableObject {
    private(set) var root: StationDrop?
    private var offered = false
    func suppressOffer() { offered = true }
    func offerOnce() -> Bool {
        guard !offered, root == nil else { return false }
        offered = true
        return true
    }
    func covering(_ source: URL) -> StationDrop? {
        guard let root, StationWeChatLookup.covers(source, under: root.folder) else { return nil }
        return root
    }
    private let observers = NSHashTable<StationCacheRecovery>.weakObjects()
    func observe(_ recovery: StationCacheRecovery) { observers.add(recovery) }

    func set(_ directory: StationDrop?) {
        offered = true
        objectWillChange.send()
        let revoke = root != nil
        root = directory
        for recovery in observers.allObjects { recovery.connectionChanged(disconnected: revoke) }
    }
}

/// One queue per destination. The callbacks belong to the original gesture.
/// Changing directory, starting another drop or disconnecting invalidates
/// pending search results, including when the next request has the same URL.
final class StationCacheRecovery: ObservableObject {
    typealias Match = StationWeChatLookup.Match
    let connection: StationCacheConnection
    private let changed: (URL?) -> Void
    private struct Request {
        let source: URL
        let save: (URL) -> Bool
    }
    @Published private var pending = [Request]()
    @Published private(set) var matches = [Match]()
    @Published private(set) var note = ""
    @Published private(set) var searching = false
    private var revision = UUID()
    static let waiting = "微信附件待接收。"
    var requested: URL? { pending.first?.source }
    var count: Int { pending.count }
    var connected: Bool { connection.root != nil }

    /// Only suggest the common temporary folder for layouts actually seen on
    /// a native drop. Never derive a picker location from text or a file name.
    static func temporaryDirectory(for file: URL) -> URL? {
        #if STATION_VERIFY
        return temporaryDirectory(for: file, home: appHome)
        #else
        return temporaryDirectory(for: file, home: FileManager.default.homeDirectoryForCurrentUser)
        #endif
    }
    static func temporaryDirectory(for file: URL, home: URL) -> URL? {
        guard Station.StationImport.weChatContainer(file, home: home),
              file.pathComponents.starts(with: home.pathComponents) else { return nil }
        let parts = Array(file.pathComponents.dropFirst(home.pathComponents.count))
        guard (parts.count == 10 || parts.count == 12), parts[0] == "Library", parts[1] == "Containers",
              ["com.tencent.xinwechat", "com.tencent.wechat"].contains(parts[2].lowercased()),
              parts[3...5].elementsEqual(["Data", "Documents", "xwechat_files"]),
              parts[7] == "temp", !parts.contains(where: { $0.isEmpty || $0.hasPrefix(".") || $0.contains("/") }),
              (parts.count == 10 && parts[8] == "drag") ||
              (parts.count == 12 && parts[8] == "RWTemp" && StationWeChatLookup.month(parts[9])) else { return nil }
        let folder = parts.prefix(8).reduce(home) { $0.appendingPathComponent($1, isDirectory: true) }
        return StationWeChatLookup.covers(file, under: folder) ? folder : nil
    }

    init(_ connection: StationCacheConnection, changed: @escaping (URL?) -> Void) {
        self.connection = connection
        self.changed = changed
        connection.observe(self)
    }

    /// A native URL supplied by this drop can become readable after the
    /// initial handoff. Only probe that exact URL and its private destination.
    /// No pasteboard, directory enumeration or chat history in this loop.
    enum Mode {
        case standard, address, provider
        var status: String {
            switch self {
            case .address: return "微信给了临时地址，尚未收到原件。"
            case .provider: return "已向微信请求原件，收到后会自动暂存。"
            case .standard: return "正在等待微信交付文件，收到后会自动暂存。"
            }
        }
    }
    private final class Watch {
        let mode: Mode
        let source: URL
        let lease: StationDeliveryLease?
        let deadline: DispatchTime
        let directory: StationDrop?
        private let scoped: Bool
        init(_ source: URL, _ lease: StationDeliveryLease?, _ mode: Mode,
             directory: StationDrop?, deadline: DispatchTime = .now() + 60) {
            self.mode = mode
            self.source = source
            self.lease = lease
            self.directory = directory
            self.deadline = deadline
            scoped = source.startAccessingSecurityScopedResource()
        }
        deinit {
            if scoped { source.stopAccessingSecurityScopedResource() }
        }
        func inScope<T>(_ body: () -> T?) -> T? {
            guard let directory else { return body() }
            return Station.StationImport.accessing([directory.folder]) {
                guard directory.owns(directory.folder) else { return nil }
                return body()
            }
        }
        func inspect() -> Match? {
            if let stage = lease?.stage, stage.owns(stage.folder),
               let copy = stage.receipt(stage.folder.appendingPathComponent(source.lastPathComponent)),
               !copy.url.hasDirectoryPath, let item = StationWeChatLookup.original(copy.url) {
                return item
            }
            return StationWeChatLookup.original(source)
        }
        func stable(after previous: Match?) -> (Match?, Bool) {
            inScope { () -> (Match?, Bool)? in
                guard let item = inspect() else { return nil }
                let ready = item.url == previous?.url && item.inode == previous?.inode && item.volume == previous?.volume
                    && item.modified == previous?.modified && item.bytes == previous?.bytes
                    && Station.StationImport.completeImageIfNeeded(item.url)
                return (item, ready)
            } ?? (nil, false)
        }
    }

    private var watches = [URL: Watch]()
    private var waitingNote: String {
        if isBlocked { return "微信临时地址不可读。连接目录后会自动重试。" }
        return (requested.flatMap { watches[$0]?.mode } ?? .standard).status
    }
    private var isBlocked = false
    var suggestedDirectory: URL? {
        guard let file = requested, let temp = Self.temporaryDirectory(for: file) else { return nil }
        if connection.root?.folder.path != temp.path { return temp }
        return isBlocked ? file.deletingLastPathComponent() : nil
    }

    /// A genuine single WeChat drag may need one user-selected folder.
    /// Never present this panel on launch, paste, batch import, cancellation,
    /// an absent (still downloading) file, or after switching to another app.
    func offerTemporaryDirectory(for file: URL) {
        #if !STATION_VERIFY
        guard !isAudit, !connected, Self.temporaryDirectory(for: file) != nil,
              count == 1, requested == file, isBlocked, listening, matches.isEmpty, !searching,
              NSApp.modalWindow == nil, NSApp.isActive || StationInlineDrop.isWeChatFrontmost(),
              StationTrigger.Source.inspect(file) == .blocked, connection.offerOnce() else { return }
        chooseSuggestedDirectory()
        #endif
    }

    func chooseSuggestedDirectory() {
        guard let target = suggestedDirectory, let file = requested, NSApp.modalWindow == nil else { return }
        connection.suppressOffer()
        let token = revision
        let temporary = target.lastPathComponent == "temp"
        let panel = NSOpenPanel()
        panel.title = temporary ? "连接微信临时目录" : "连接原件所在目录"
        panel.prompt = "连接并重试"
        panel.message = temporary
            ? "微信给了地址，但暂时读不到文件。请确认当前目录是 temp。本次运行中，文件站将按你拖入的附件查找原件。"
            : "临时目录里仍读不到这份附件。请确认连接原件所在文件夹。本次运行有效。"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.resolvesAliases = false
        panel.directoryURL = target
        panel.level = .modalPanel
        guard panel.runModal() == .OK, let url = panel.url, token == revision, requested == file else { return }
        guard StationTrashTarget.native(url.path) == StationTrashTarget.native(target.path) else {
            note = "选择的位置与拖入附件不符，未更换连接。"
            return
        }
        connect(url)
    }
    private static let timedOut = "暂未收到可读原件。请检查文件夹连接或微信的下载状态。"
    var listening: Bool { requested.map { watches[$0] != nil } ?? false }

    var showsTimer: Bool { listening && note == waitingNote && matches.isEmpty }
    var secondsRemaining: Int {
        guard let request = requested, let watch = watches[request] else { return 0 }
        let now = DispatchTime.now()
        guard now < watch.deadline else { return 0 }
        return Int(ceil(Double(watch.deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1_000_000_000))
    }

    private func probe(_ watch: Watch, previous: Match? = nil) {
        let file = watch.source
        guard watches[file] === watch else { return }
        if DispatchTime.now() >= watch.deadline {
            watches[file] = nil
            if requested == file && matches.isEmpty { note = Self.timedOut }
            return
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.65) { [weak self, weak watch] in
            guard let watch else { return }
            let (item, ready) = watch.stable(after: previous)
            DispatchQueue.main.async {
                guard let self, self.watches[file] === watch else { return }
                if ready, let item, DispatchTime.now() < watch.deadline,
                   let index = self.pending.firstIndex(where: { $0.source == file }) {
                    let handled: Bool? = watch.inScope {
                        guard item.current() else { return nil }
                        let staged = item.url != file
                        let folder = watch.lease?.stage
                        let receipt = staged ? folder?.receipt(item.url) : nil
                        guard !staged || receipt != nil else { return nil }
                        self.watches[file] = nil
                        if self.deliver(item.url, at: index), let folder, let receipt {
                            StationFinder.discardStaged(receipt, from: folder)
                        }
                        return true
                    }
                    if handled == true { return }
                }
                self.probe(watch, previous: item)
            }
        }
    }

    func connectionChanged(disconnected: Bool) {
        // Replace the watch to invalidate in-flight callbacks, but retain
        // the original deadline and stage for a newly covered exact URL.
        let prior = watches
        watches.removeAll()
        for (source, old) in prior {
            let directory = connection.covering(source)
            guard !disconnected || directory != nil else { continue }
            let next = Watch(source, old.lease, old.mode, directory: directory, deadline: old.deadline)
            watches[source] = next
            probe(next)
        }
        refresh()
    }

    func start(_ file: URL, automatic: Bool = false, lease: StationDeliveryLease? = nil,
               mode: Mode = .standard, save: @escaping (URL) -> Bool) {
        guard StationDrop.weChat(file), !pending.contains(where: { $0.source == file }) else { return }
        pending.append(Request(source: file, save: save))
        if automatic {
            let watch = Watch(file, lease, mode, directory: connection.covering(file))
            watches[file] = watch
            probe(watch)
        }
        if count == 1 { changed(file); refresh() }
    }

    func isWatching(_ source: URL) -> Bool { watches[source] != nil }

    /// Retire only the corresponding original-path probe when our own
    /// destination has already received the file under a different name.
    func finishInline(_ source: URL) -> Bool {
        guard isWatching(source), let index = pending.firstIndex(where: { $0.source == source }) else { return false }
        if index == 0 { skip() }
        else {
            watches[source] = nil
            pending.remove(at: index)
        }
        return true
    }

    func clear() {
        guard !pending.isEmpty else { return }
        watches.removeAll()
        pending.removeAll()
        changed(nil)
        refresh()
    }

    func skip() {
        guard !pending.isEmpty else { return }
        watches[pending[0].source] = nil
        pending.removeFirst()
        changed(requested)
        refresh()
    }

    @discardableResult func connect(_ url: URL) -> Bool {
        let folder = Station.StationImport.accessing([url]) { () -> StationDrop? in
            guard StationDrop.local(url), url.path != "/", url.query == nil, url.fragment == nil,
                  StationTrashTarget.direct(url), FileManager.default.isReadableFile(atPath: url.path)
            else { return nil }
            return try? StationDrop(url)
        }
        guard let folder else {
            note = "无法读取这个目录，请重新选择微信文件夹。"
            return false
        }
        connection.set(folder)
        return true
    }
    func disconnect() { connection.set(nil) }

    func refresh() {
        revision = UUID()
        matches = []
        searching = false
        note = ""
        isBlocked = false
        guard let file = requested else { return }
        if Self.temporaryDirectory(for: file) != nil {
            isBlocked = StationTrigger.Source.inspect(file) == .blocked
        }
        guard let root = connection.root else {
            note = listening ? waitingNote : "原件暂不可读，请连接目录或选取原件。"
            return
        }
        let token = revision
        let needsCompleteImage = listening || Self.temporaryDirectory(for: file) != nil
        searching = true
        note = "正在查找同名附件…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try Station.StationImport.accessing([root.folder]) {
                guard root.owns(root.folder) else { throw CocoaError(.fileReadNoPermission) }
                let found = try StationWeChatLookup.find(file, under: root.folder)
                // Do not automatically publish a file still being written.
                if let original = found.first, original.exact {
                    Thread.sleep(forTimeInterval: 0.35)
                    if !original.current() || (needsCompleteImage && !Station.StationImport.completeImageIfNeeded(original.url)) {
                        return found.filter { !$0.exact }
                    }
                }
                return found
            }}
            DispatchQueue.main.async {
                guard let self, self.revision == token, self.requested == file else { return }
                self.searching = false
                switch result {
                case .failure: self.note = "目录已变化或无权限，请重新连接。"
                case .success(let found):
                    self.matches = found
                    self.note = !found.isEmpty ? "请核对版本后接收。"
                        : self.listening || self.isBlocked ? self.waitingNote : Self.timedOut
                    if let original = found.first, original.exact { self.accept(original) }
                }
            }
        }
    }

    /// Even a single file matching only by name needs explicit selection.
    @discardableResult func accept(_ item: Match) -> Bool {
        guard let root = connection.root, !searching,
              matches.contains(where: { $0.id == item.id })
        else { return false }
        return Station.StationImport.accessing([root.folder]) {
            guard root.owns(root.folder), item.current() else {
                matches = []
                note = "附件或目录已变化，请重新查找。"
                return false
            }
            return deliver(item.url)
        }
    }

    @discardableResult func retry(_ file: URL) -> Bool {
        guard let source = requested, StationDrop.local(file), file.query == nil, file.fragment == nil,
              StationTrashTarget.native(source.path) == StationTrashTarget.native(file.path)
        else { note = "请选择拖入时的原件，或连接目录查找同名附件。"; return false }
        return Station.StationImport.accessing([file]) {
            guard StationWeChatLookup.original(file) != nil else {
                matches = []
                note = "原件仍不可读，请先在微信里下载。"
                return false
            }
            return deliver(file)
        }
    }

    private func deliver(_ file: URL, at index: Int = 0) -> Bool {
        guard pending.indices.contains(index) else { return false }
        let request = pending[index]
        guard file.lastPathComponent == request.source.lastPathComponent, request.save(file) else {
            if index == 0 {
                matches = []
                note = "保存未完成，请检查原件和目标文件夹。"
            }
            return false
        }
        if index == 0 { skip() }
        else {
            watches[request.source] = nil
            pending.remove(at: index)
        }
        return true
    }

    func chooseDirectory() {
        connection.suppressOffer()
        // Let the menu close first so it doesn't consume the panel's focus.
        let token = revision
        DispatchQueue.main.async { [weak self] in
            guard let self, self.revision == token, NSApp.modalWindow == nil else { return }
            self.presentDirectory()
        }
    }

    private func presentDirectory() {
        let token = revision
        let panel = NSOpenPanel()
        panel.title = "连接微信文件夹"
        panel.prompt = "连接"
        panel.message = "选择 xwechat_files、对应账号或文件所在目录。仅本次运行有效，只在收件失败时查找同名附件。"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.resolvesAliases = false
        panel.directoryURL = suggestedDirectory ?? connection.root?.folder ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/com.tencent.xinWeChat/Data/Documents", isDirectory: true)
        panel.level = .modalPanel
        guard panel.runModal() == .OK, let url = panel.url, token == revision else { return }
        if !connect(url) && requested == nil {
            let alert = NSAlert()
            alert.messageText = note
            alert.runModal()
        }
    }

    func chooseOriginal() {
        guard let file = requested else { return }
        connection.suppressOffer()
        let token = revision
        let panel = NSOpenPanel()
        panel.title = "选取微信原件"
        panel.prompt = "接收副本"
        panel.message = "选回「\(file.lastPathComponent)」。如果拖放临时文件已失效，请连接微信文件夹。"
        panel.directoryURL = file.deletingLastPathComponent()
        panel.resolvesAliases = false
        panel.level = .modalPanel
        guard panel.runModal() == .OK, let url = panel.url, revision == token else { return }
        retry(url)
    }
}

struct StationInboxStrip: View {
    let finder: StationFinder
    @ObservedObject private var connection: StationCacheConnection
    init(finder: StationFinder) {
        self.finder = finder
        connection = finder.cacheRecovery.connection
    }
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "tray.and.arrow.down.fill").foregroundStyle(Color.accentColor)
            Text("普通文件拖入会复制到此处").lineLimit(1)
            Spacer(minLength: 2)
            if let folder = connection.root {
                Menu("已连接微信文件夹") {
                    Text(folder.folder.lastPathComponent)
                    Button("更换文件夹…", action: finder.cacheRecovery.chooseDirectory)
                    Button("断开连接", action: finder.cacheRecovery.disconnect)
                }.fixedSize().help("只在本次运行期间查找未收到的同名附件")
            } else {
                Button("连接微信文件夹", action: finder.cacheRecovery.chooseDirectory)
                    .help("可选。原件暂不可读时，在你选定的目录里查找同名附件。")
            }
        }.controlSize(.small).font(.caption).foregroundStyle(.secondary)
    }
}

struct StationCacheBar: View {
    @ObservedObject var recovery: StationCacheRecovery
    private func detail(_ item: StationWeChatLookup.Match) -> String {
        let path = item.url.deletingLastPathComponent().pathComponents.suffix(4).joined(separator: "/")
        let size = ByteCountFormatter.string(fromByteCount: item.bytes, countStyle: .file)
        let date = item.modified.formatted(date: .numeric, time: .shortened)
        return "\(path)  ·  \(size)  ·  \(date)"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: recovery.listening ? "arrow.down.circle" : "doc.badge.clock").foregroundStyle(Color.accentColor)
                Text(recovery.requested?.lastPathComponent ?? "").fontWeight(.medium)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 1)
                if recovery.count > 1 { Text("待收 \(recovery.count) 项").foregroundStyle(.secondary) }
                Button("跳过", action: recovery.skip).buttonStyle(.link).help("跳过这一项，原件不变")
            }
            if recovery.matches.isEmpty {
                if recovery.showsTimer {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        Text("等待文件 · 还剩 \(recovery.secondsRemaining) 秒").monospacedDigit()
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Text(recovery.note).foregroundStyle(.secondary).lineLimit(2)
            } else {
                Menu("选择要接收的版本（\(recovery.matches.count)）") {
                    ForEach(recovery.matches, id: \.id) { match in
                        Button(detail(match)) { recovery.accept(match) }
                    }
                }.help("同名文件不会自动接收，请对照目录、大小和时间选择")
            }
            HStack(spacing: 6) {
                if let suggestion = recovery.suggestedDirectory {
                    Button(suggestion.lastPathComponent == "temp" ? "连接临时目录…" : "连接原件目录…",
                           action: recovery.chooseSuggestedDirectory)
                        .help("仅本次运行有效，连接后自动重试这份附件")
                }
                if recovery.connected {
                    Menu("已连接") {
                        Button("重新查找", action: recovery.refresh).disabled(recovery.searching)
                        Button("更换微信文件夹…", action: recovery.chooseDirectory)
                        Button("断开连接", action: recovery.disconnect)
                    }.fixedSize()
                    if recovery.suggestedDirectory == nil {
                        Button("重新查找", action: recovery.refresh).disabled(recovery.searching)
                    }
                } else if recovery.suggestedDirectory == nil {
                    Button("连接微信文件夹", action: recovery.chooseDirectory)
                    Button("重试") { if let file = recovery.requested { recovery.retry(file) } }
                } else {
                    Menu("更多") {
                        Button("连接其他目录…", action: recovery.chooseDirectory)
                        Button("重试") { if let file = recovery.requested { recovery.retry(file) } }
                    }.fixedSize()
                }
                Button("选取原件…", action: recovery.chooseOriginal)
            }
        }.controlSize(.small).font(.caption).padding(8).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
    }
}
