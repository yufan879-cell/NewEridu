import AppKit
import Foundation

/// Each window has its own location and selection. Listing a folder does not
/// register its contents in the shelf, touch the clipboard or read file data.
final class StationFinder: ObservableObject {
    enum Sort: String, CaseIterable { case name = "名称", date = "修改日期", size = "大小", type = "种类" }
    private unowned let shelf: Station
    let inbox: URL
    @Published private(set) var directory: URL
    @Published private(set) var rows = [StationItem]() { didSet { listing = nil } }
    @Published private(set) var loading = false
    @Published var selection = Set<UUID>()
    @Published var status = ""
    @Published private(set) var deniedWeChatFile: URL?
    lazy var cacheRecovery = StationCacheRecovery(shelf.cacheConnection) { [weak self] file in
        self?.deniedWeChatFile = file
        if file == nil && self?.status == StationCacheRecovery.waiting { self?.status = "" }
        if file == nil { self?.deniedDestination = nil }
    }
    private var deniedDestination: StationDrop?
    private var intake = UUID()
    private var waitingForWriter = false
    var inInbox: Bool { directory.standardizedFileURL.path == inbox.standardizedFileURL.path }
    @Published var search = "" { didSet { if search != oldValue { listing = nil; selection.removeAll() } } }
    @Published var sort = Sort.name { didSet { listing = nil } }
    @Published var reversed = false { didSet { listing = nil } }
    private var listing: [StationItem]?
    @Published var hidden = false { didSet { reload() } }
    private var past = [URL](), future = [URL]()
    private let worker = DispatchQueue(label: "local.eridu.folder", qos: .userInitiated)
    private var watch: DispatchSourceFileSystemObject?
    private var location: StationDrop?
    private var pending: DispatchWorkItem?
    private var revision = 0
    private let fm = FileManager.default

    init(shelf: Station, inbox: URL? = nil) {
        self.shelf = shelf
        #if STATION_VERIFY
        let home = appHome
        #else
        let home = isAudit ? appHome : FileManager.default.homeDirectoryForCurrentUser
        #endif
        self.inbox = inbox ?? home.appendingPathComponent("新艾利都中转站", isDirectory: true)
        directory = self.inbox
    }
    deinit { watch?.cancel(); pending?.cancel() }

    var canBack: Bool { !past.isEmpty }
    var canForward: Bool { !future.isEmpty }
    var picked: [StationItem] { visible.filter { selection.contains($0.id) } }
    var visible: [StationItem] {
        if let listing { return listing }
        let matching = search.isEmpty ? rows : rows.filter { $0.shown.localizedCaseInsensitiveContains(search) }
        let sorted = matching.sorted { lhs, rhs in
            if lhs.directory != rhs.directory { return lhs.directory }
            let a = reversed ? rhs : lhs, b = reversed ? lhs : rhs
            switch sort {
            case .date where a.modified != b.modified: return (a.modified ?? .distantPast) > (b.modified ?? .distantPast)
            case .size where a.bytes != b.bytes: return a.bytes > b.bytes
            case .type where a.suffix != b.suffix: return a.suffix < b.suffix
            default: return a.shown.localizedStandardCompare(b.shown) == .orderedAscending
            }
        }
        listing = sorted
        return sorted
    }
    func resume() { if watch == nil { go(directory) } else { reload() } }
    func stop() {
        intake = UUID()
        cacheRecovery.clear()
        deniedDestination = nil
        pending?.cancel()
        watch?.cancel()
        watch = nil
        revision += 1
        loading = false
    }
    @discardableResult func go(_ url: URL, recording: Bool = true) -> Bool {
        do {
            guard StationDrop.local(url) || url.path == "/" && url.isFileURL else { throw CocoaError(.fileReadNoPermission) }
            let next = url.standardizedFileURL
            if next.path == inbox.path && !fm.fileExists(atPath: next.path) {
                try fm.createDirectory(at: next, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            }
            let guardFolder = try StationDrop(next)
            let fd = Darwin.open(next.path, O_EVTONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC)
            guard fd >= 0 else { throw CocoaError(.fileReadNoPermission) }
            stop()
            if directory.path != next.path {
                if recording, location != nil { past.append(directory); future.removeAll() }
                directory = next
                rows = []
                selection = []
                search = ""
            }
            status = ""
            location = guardFolder
            let observer = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename, .revoke, .attrib], queue: .main)
            observer.setCancelHandler { Darwin.close(fd) }
            observer.setEventHandler { [weak self] in
                guard let self else { return }
                self.pending?.cancel()
                let request = DispatchWorkItem { [weak self] in self?.reload() }
                self.pending = request
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: request)
            }
            watch = observer
            observer.resume()
            reload()
            return true
        } catch {
            status = "无法打开「\(url.lastPathComponent)」，请点「打开文件夹」重新选择。"
            return false
        }
    }
    func back() {
        guard let last = past.last else { return }
        let current = directory
        if go(last, recording: false) { past.removeLast(); future.append(current); objectWillChange.send() }
    }
    func forward() {
        guard let next = future.last else { return }
        let current = directory
        if go(next, recording: false) { future.removeLast(); past.append(current); objectWillChange.send() }
    }
    func up() { if directory.path != "/" { go(directory.deletingLastPathComponent()) } }
    func reload() {
        guard let location else { return }
        guard location.owns(directory) else {
            stop()
            rows = []; selection = []; self.location = nil
            status = "此文件夹已被移动或替换，请重新选择。"
            return
        }
        revision += 1
        let version = revision, showHidden = hidden
        loading = true
        worker.async { [weak self] in
            let snapshot = Result { () throws -> [StationItem] in
                let files = try FileManager.default.contentsOfDirectory(at: location.folder,
                    includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey],
                    options: showHidden ? [] : [.skipsHiddenFiles])
                return files.compactMap { file in
                    var item = StationItem(url: file, kind: .file)
                    item.updateStats()
                    return item.missing ? nil : item
                }
            }
            DispatchQueue.main.async {
                guard let self, self.revision == version else { return }
                self.loading = false
                guard location.owns(self.directory) else { self.reload(); return }
                switch snapshot {
                case .failure:
                    self.rows = []; self.selection = []
                    self.status = "无法读取，请点「打开文件夹」选择有访问权限的目录。"
                case .success(var entries):
                    let previous = Dictionary(self.rows.map { ($0.url.path, $0) }, uniquingKeysWith: { a, _ in a })
                    for i in entries.indices {
                        if let old = previous[entries[i].url.path], old.inode == entries[i].inode,
                            old.volume == entries[i].volume {
                            entries[i].id = old.id
                            entries[i].added = old.added
                        }
                    }
                    self.rows = entries
                    self.selection.formIntersection(entries.map(\.id))
                }
            }
        }
    }

    func showInbox() {
        if inInbox, watch != nil, location?.owns(directory) == true {
            search = ""
            reload()
        } else if go(inbox) { search = ""; status = "" }
    }

    @discardableResult func retryWeChat(_ file: URL) -> Bool {
        cacheRecovery.retry(file)
    }

    @discardableResult private func importRecovered(_ file: URL, requested: URL) -> Bool {
        guard file.lastPathComponent == requested.lastPathComponent,
              let dest = deniedDestination, location?.owns(directory) == true, dest.owns(dest.folder) else { return false }
        do {
            let result = try Station.StationImport.accessing([file]) {
                guard StationDrop.canReadRegularFile(file) else { throw CocoaError(.fileReadNoPermission) }
                return try StationFileOps.copy(file, to: dest.folder)
            }
            status = "已从微信复制「\(result.lastPathComponent)」"
            search = ""
            reload()
            return true
        } catch {
            status = "仍无法读取，请在微信里下载完整文件后重试。"
            return false
        }
    }
    private func choose(_ prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = directory
        panel.prompt = prompt
        return panel.runModal() == .OK ? panel.url : nil
    }
    func chooseFolder() { if let url = choose("打开文件夹") { go(url) } }
    func open(_ item: StationItem) {
        if item.directory, (try? item.url.resourceValues(forKeys: [.isPackageKey]).isPackage) != true {
            go(item.url)
        } else if !NSWorkspace.shared.open(item.url) { status = "无法打开这份文件。" }
    }
    func preview(_ item: StationItem) { shelf.preview = item.url }
    func add(_ entries: [StationItem]) {
        if shelf.receiveFiles(entries.map(\.url)) { status = "已加入暂存，可切回暂存一起拖出。" }
        else { status = shelf.message }
    }
    func copy(_ entries: [StationItem], paths: Bool = false) {
        _ = shelf.copy(entries.map(\.url), paths: paths)
        status = shelf.message
    }
    func trash(_ entries: [StationItem]) {
        guard !entries.isEmpty, let location, location.owns(directory),
            entries.allSatisfy({ location.containsDelivery($0.url) && rows.contains($0) })
        else { status = "文件已变化，请重新选择。"; return }
        shelf.trashDiskRows(entries)
        status = shelf.message
        reload()
    }
    func nameDialog(_ item: StationItem? = nil) {
        let alert = NSAlert()
        alert.messageText = item == nil ? "新建文件夹" : "重命名"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.stringValue = item?.shown ?? "未命名文件夹"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: item == nil ? "新建" : "重命名")
        alert.addButton(withTitle: "取消")
        let target = location
        guard alert.runModal() == .alertFirstButtonReturn, target?.owns(directory) == true else { return }
        if let item { relocate([item], to: directory, name: field.stringValue); return }
        do {
            let file = try StationFileOps.makeFolder(in: directory, name: field.stringValue)
            status = "已新建「\(file.lastPathComponent)」"
            reload()
        } catch { status = error.localizedDescription }
    }
    func move(_ entries: [StationItem]) {
        if let target = choose("移动到这里") { relocate(entries, to: target) }
    }
    @discardableResult func relocate(_ entries: [StationItem], to target: URL, name: String? = nil) -> Bool {
        guard !entries.isEmpty, location?.owns(directory) == true,
            entries.allSatisfy({ rows.contains($0) && shelf.canRelocate($0) })
        else { status = "有文件已变化、受保护或正在使用，未移动。"; return false }
        var count = 0
        do {
            for entry in entries {
                let file = try StationFileOps.relocate(entry, to: target, name: name)
                shelf.relocated(entry, to: file)
                count += 1
            }
            status = name == nil ? "已移动 \(count) 项" : "已重命名"
        } catch { status = (count == 0 ? "" : "完成 \(count) 项 · ") + error.localizedDescription }
        reload()
        return count == entries.count
    }

    func child(_ row: StationItem) -> StationDrop? {
        guard row.directory, rows.contains(row), location?.containsDelivery(row.url) == true,
            (try? row.url.resourceValues(forKeys: [.isPackageKey]).isPackage) == false else { return nil }
        var current = row
        current.updateStats()
        guard current.inode == row.inode, current.volume == row.volume, !current.missing else { return nil }
        return try? StationDrop(row.url)
    }
}

extension StationFinder {
    /// Every provider in one drag shares a destination. The source may
    /// fulfill multiple files through a single reader, even after navigation.
    /// Keep its private stage until the last reader and copy operation finish.
    private final class DeliveryGroup {
        let lease: StationDeliveryLease
        var stage: StationDrop { lease.stage }
        let queue = OperationQueue()
        let destination: StationDrop
        private let work = DispatchQueue(label: "local.eridu.delivery", qos: .userInitiated)
        private var waiting = Set<UUID>()
        private var names = Set<String>()
        private var prior = [String: StationDrop.Receipt]()
        private var quiet = [String: Int]()
        private var delivered = Set<String>()
        private let publish: (Result<URL, Error>) -> Void
        init(_ stage: StationDrop, destination: StationDrop, publish: @escaping (Result<URL, Error>) -> Void) {
            self.lease = StationDeliveryLease(stage)
            self.destination = destination
            self.publish = publish
            queue.maxConcurrentOperationCount = 1
            queue.qualityOfService = .userInitiated
        }


        func start(_ request: Station.StationImport.Request) {
            let id = UUID()
            work.async { self.waiting.insert(id) }
            request(stage.folder, queue) { [self] url, error in
                let receipt = error == nil ? stage.receipt(url) : nil
                work.async {
                    let outstanding = self.waiting.remove(id) != nil
                    // The silent-writer observer may have already published it.
                    if !outstanding && error != nil { return }
                    if var denied = error as? StationWeChatReadDenied, denied.automatic, denied.watchStage {
                        denied.lease = self.lease
                        self.publish(.failure(denied))
                        return
                    }
                    if let error { self.publish(.failure(error)); return }
                    guard self.stage.containsDelivery(url) else {
                        self.publish(.failure(CocoaError(.fileReadNoPermission)))
                        return
                    }
                    let name = url.lastPathComponent
                    guard !self.delivered.contains(name) else { return }
                    if let receipt {
                        guard self.stage.receipt(url) == receipt else {
                            // An already completed file was replaced. Never
                            // reinterpret the new object as delayed delivery.
                            self.delivered.insert(name)
                            self.names.remove(name)
                            self.publish(.failure(CocoaError(.fileReadCorruptFile)))
                            return
                        }
                        self.save(receipt)
                    } else {
                        // A callback can precede file creation. A late callback
                        // must still identify a direct child of this exact stage.
                        self.names.insert(name)
                    }
                }
            }
        }

        func observe() {
            work.asyncAfter(deadline: .now() + 0.25) { self.check(0) }
        }

        // Some sources only materialize their files in the advertised folder
        // and never reply. Inspect just this newly allocated private stage.
        // Only admit stable, regular, visible files. Never inspect WeChat here.
        private func check(_ tick: Int) {
            guard !waiting.isEmpty || !names.isEmpty else { return }
            guard tick < 240, stage.owns(stage.folder), destination.owns(destination.folder) else {
                publish(.failure(CocoaError(.fileReadUnknown)))
                return
            }
            let list = (try? FileManager.default.contentsOfDirectory(at: stage.folder,
                includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
            for file in list {
                let name = file.lastPathComponent
                let announced = names.contains(name)
                guard announced || !waiting.isEmpty, !delivered.contains(name),
                    !["tmp", "download", "crdownload", "partial", "part", "icloud"].contains(file.pathExtension.lowercased()),
                    let receipt = stage.receipt(file), !receipt.url.hasDirectoryPath else { continue }
                quiet[name] = prior[name] == receipt ? (quiet[name] ?? 0) + 1 : 0
                prior[name] = receipt
                guard (quiet[name] ?? 0) >= (announced ? 2 : 5),
                      Station.StationImport.completeImageIfNeeded(receipt.url) else { continue }
                if !announced { _ = waiting.popFirst() }
                save(receipt)
            }
            if !waiting.isEmpty || !names.isEmpty {
                work.asyncAfter(deadline: .now() + 0.25) { self.check(tick + 1) }
            }
        }

        private func save(_ receipt: StationDrop.Receipt) {
            let name = receipt.url.lastPathComponent
            names.remove(name)
            guard delivered.insert(name).inserted else { return }
            publish(Result {
                guard stage.receipt(receipt.url) == receipt, destination.owns(destination.folder)
                    else { throw CocoaError(.fileReadNoPermission) }
                let file = try StationFileOps.copy(receipt.url, to: destination.folder)
                guard destination.containsDelivery(file) else { throw CocoaError(.fileWriteNoPermission) }
                StationFinder.discardStaged(receipt, from: stage)
                return file
            })
        }
    }

    static func discardStaged(_ receipt: StationDrop.Receipt, from stage: StationDrop) {
        guard UUID(uuidString: stage.folder.lastPathComponent) != nil,
            stage.folder.deletingLastPathComponent().lastPathComponent == "Temporary",
            stage.receipt(receipt.url) == receipt else { return }
        try? FileManager.default.removeItem(at: receipt.url)
    }

    @discardableResult
    func receive(_ board: NSPasteboard, isDrop: Bool, into folder: StationItem? = nil, sender: NSDraggingInfo? = nil) -> Bool {
        let gesture = isDrop ? StationWeChatAssist.shared.capture(sender) : nil
        let external = isDrop && sender != nil && sender?.draggingSource == nil
        let active = external && StationInlineDrop.isWeChatFrontmost()
        return Station.withBoard(board, isDrop: isDrop, staging: shelf.staging, sender: sender) { entries, stage in
            let origins = external ? StationInlineDrop.sources(board, count: entries.count) : [:]
            if StationInlineDrop.routeToShelf(frontmost: active, external: external, toChild: folder != nil,
                                              isDrop: isDrop, origins: origins, count: entries.count) {
                return shelf.acceptBoard(entries, stage: stage, board: board, gesture: gesture,
                                         external: external, sources: origins, fromWeChat: true)
            }
            let accepted = receiveEntries(entries, into: folder, stage: stage)
            let id = intake
            if external, accepted, waitingForWriter, active || !origins.isEmpty {
                let file = entries.count == 1 ? StationTrigger.source(board, hints: origins) : nil
                StationWeChatAssist.shared.schedule(gesture, file: file, count: entries.count, route: "folder", stage: stage) { [weak self] file in
                    guard let self, self.intake == id else { return false }
                    return self.waitingForWriter || (self.deniedWeChatFile == file && self.cacheRecovery.listening)
                }
            }
            return accepted
        }
    }

    /// A folder drop materializes files here. Never let a delayed provider
    /// use a newly selected folder, or write directly into a user's folder.
    @discardableResult
    func receiveEntries(_ entries: [Station.StationImport], into folder: StationItem? = nil, stage: StationDrop? = nil) -> Bool {
        var shared: DeliveryGroup?
        defer { if shared == nil { stage?.discardEmptyStage() } }
        let session = UUID()
        intake = session
        waitingForWriter = false
        cacheRecovery.clear()
        deniedDestination = nil
        let destination = folder == nil ? location : folder.flatMap(child)
        guard let dest = destination, location?.owns(directory) == true, dest.owns(dest.folder) else { status = "请重新打开目标文件夹。"; return false }
        var copied = 0, waiting = 0, failed = 0
        var reason = ""
        func save(_ file: URL) throws {
            guard dest.owns(dest.folder) else { throw CocoaError(.fileWriteNoPermission) }
            guard !StationDrop.weChat(file) || file.hasDirectoryPath || StationDrop.canReadRegularFile(file)
                else { throw CocoaError(.fileReadNoPermission) }
            let receipt = stage?.receipt(file)
            _ = try StationFileOps.copy(file, to: dest.folder)
            if let stage, let receipt { Self.discardStaged(receipt, from: stage) }
            copied += 1
        }
        func request(_ send: Station.StationImport.Request) throws {
            if shared == nil {
                let target = try stage ?? StationDrop(shelf.staging())
                shared = DeliveryGroup(target, destination: dest) { [weak self] result in
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.intake == session, dest.owns(dest.folder) else { return }
                        self.waitingForWriter = false
                        switch result {
                        case .success(let file):
                            self.status = "已接收「\(file.lastPathComponent)」"
                            self.search = ""
                        case .failure(let denied as StationWeChatReadDenied):
                            guard StationDrop.weChat(denied.source) else { return }
                            self.deniedDestination = dest
                            self.status = StationCacheRecovery.waiting
                            let source = denied.source
                            self.cacheRecovery.start(source, automatic: denied.automatic, lease: denied.lease) { [weak self] file in
                                guard let self, self.intake == session else { return false }
                                return self.importRecovered(file, requested: source)
                            }
                        case .failure:
                            self.status = "未收到完整文件。请在微信里下载原件，或复制后点「粘贴」。"
                        }
                        self.reload()
                    }
                }
            }
            waiting += 1
            waitingForWriter = true
            shared?.start(send)
        }
        for entry in entries {
            do {
                switch entry {
                case .file(let url): try save(url)
                case .fileOrPromise(let url, let provider):
                    if Station.isTransferSource(url) && !url.hasDirectoryPath &&
                        (!StationDrop.canReadRegularFile(url) || (StationDrop.weChat(url) && !Station.StationImport.completeImageIfNeeded(url))) {
                        try request(provider)
                    } else {
                        do { try save(url) } catch { try request(provider) }
                    }
                case .promise(let provider): try request(provider)
                case .payload(let data, let name, let ext):
                    let temp = try shelf.create(data, name: name, ext: ext)
                    let stage = try StationDrop(temp.deletingLastPathComponent())
                    guard let receipt = stage.receipt(temp) else { throw CocoaError(.fileReadUnknown) }
                    defer {
                        Self.discardStaged(receipt, from: stage)
                        stage.discardEmptyStage()
                    }
                    try save(temp)
                case .unavailable: failed += 1
                }
            } catch {
                failed += 1
                reason = error.localizedDescription
            }
        }
        shared?.observe()
        if copied > 0 { search = ""; reload() }
        status = [
            copied > 0 ? "已复制 \(copied) 项" : "",
            waiting > 0 ? "等待源应用交付 \(waiting) 项" : "",
            failed > 0 ? "\(failed) 项未复制" : "", reason
        ].filter { !$0.isEmpty }.joined(separator: " · ")
        if let folder, copied + waiting > 0 { status += " → " + folder.shown }
        if copied + waiting == 0 {
            if status.isEmpty { status = "未收到可用文件" }
            status += "。请先在微信里下载原件，或复制后点「粘贴」。"
        }
        return copied + waiting > 0
    }
}

/// Keep a late writer's private drop directory alive only for this intake.
final class StationDeliveryLease {
    let stage: StationDrop
    init(_ stage: StationDrop) { self.stage = stage }
    deinit { stage.discardEmptyStage() }
}

/// Only propagate the native file URL accompanying the failed gesture.
struct StationWeChatReadDenied: LocalizedError {
    let source: URL
    var automatic = false
    var watchStage = false
    var lease: StationDeliveryLease?
    var errorDescription: String? { "微信暂未交付可读原件。" }
}
