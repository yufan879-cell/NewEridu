import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Metadata only. File references and conversion results are never put on an
/// expiration schedule. A temporary item must still match its creation record.
struct StationItem: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case file = "原件引用"
        case temporary = "临时副本"
        case result = "处理结果"
    }
    var id = UUID()
    var url: URL
    var kind: Kind
    var added = Date()
    var pinned = false
    var favorite = false
    var expires: Date?
    var holdReason: String?
    var bytes: Int64 = 0
    var directory = false
    var missing = false
    var inode: UInt64?
    var volume: UInt64?
    var indirect: Bool?
    var modified: Date?
    var bookmark: Data?
    // Optional keys let pre-station shelves decode in place.
    var batchID: UUID?
    var inHistory: Bool?
    var originApp: String?
    var imageRendition: Bool?
    // File metadata can remain visible after the drag's read grant expires.
    // Keep the record so the user can select it again without losing tags.
    var needsReimport: Bool?
    var unavailable: Bool { missing || needsReimport == true }
    var sourceLabel: String {
        if missing { return "文件已失效" }
        if needsReimport == true { return "微信 · 需要重新选取" }
        if imageRendition == true { return "微信图片副本 · 原图未核实" }
        if kind == .temporary { return originApp.map { $0 + "副本" } ?? "站内副本" }
        return kind.rawValue
    }
    var shown: String { url.lastPathComponent }
    var suffix: String { directory ? "文件夹" : (url.pathExtension.isEmpty ? "文件" : url.pathExtension.uppercased()) }
    var category: String {
        guard !directory else { return "文件夹" }
        guard let type = UTType(filenameExtension: url.pathExtension) else { return "其他" }
        for (uti, name) in [
            (UTType.image, "图像"), (.audiovisualContent, "音视频"), (.pdf, "PDF"), (.text, "文本"), (.archive, "压缩包"),
        ] {
            if type.conforms(to: uti) { return name }
        }
        return "文档与其他"
    }
    var sizeText: String { directory ? "文件夹" : Station.size(bytes) }
    var protected: Bool { pinned || favorite || holdReason != nil }

    mutating func updateStats() {
        guard let stats = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            missing = true
            return
        }
        missing = false
        bytes = (stats[.size] as? NSNumber)?.int64Value ?? 0
        directory = (stats[.type] as? FileAttributeType) == .typeDirectory
        if stats[.type] as? FileAttributeType == .typeSymbolicLink { indirect = true }
        if kind != .temporary || inode == nil {
            inode = (stats[.systemFileNumber] as? NSNumber)?.uint64Value
            volume = (stats[.systemNumber] as? NSNumber)?.uint64Value
            modified = stats[.modificationDate] as? Date
        }
    }
    func detail(now: Date = Date()) -> String {
        if missing { return "引用失效" }
        if needsReimport == true { return "无读取权限" }
        if let holdReason { return holdReason }
        if favorite || pinned { return favorite ? "永久收藏" : "已固定" }
        guard kind == .temporary else { return kind.rawValue }
        guard let expires else { return "手动清理" }
        let minutes = Int(ceil(expires.timeIntervalSince(now) / 60))
        return minutes > 0 ? "还剩 \(minutes) 分钟" : "等待安全清理"
    }
}

/// One immutable set of NSURL writers per AppKit session. Only an explicit
/// .delete from an exported, safe batch can request a trip to the Trash.
final class StationExport {
    private let entries: [NSDraggingItem]
    private let trashable: Bool
    private var sequence: Int?
    private var end: ((NSDragOperation) -> Void)?
    var count: Int { entries.count }

    fileprivate init(_ entries: [NSDraggingItem], trashable: Bool, end: @escaping (NSDragOperation) -> Void) {
        self.entries = entries
        self.trashable = trashable
        self.end = end
    }
    @MainActor func start(source: NSView & NSDraggingSource, event: NSEvent) {
        guard sequence == nil, end != nil else { return }
        let session = source.beginDraggingSession(with: entries, event: event, source: source)
        sequence = session.draggingSequenceNumber
        session.draggingFormation = .stack
        session.animatesToStartingPositionsOnCancelOrFail = true
    }
    func matches(_ session: NSDraggingSession) -> Bool { sequence == session.draggingSequenceNumber && end != nil }
    // Only explicit station sources opt into the app's own bin.
    func mask(_ context: NSDraggingContext, allowStationBin: Bool = false) -> NSDragOperation {
        guard end != nil else { return [] }
        return (context == .outsideApplication || allowStationBin) && trashable ? [.copy, .delete] : .copy
    }
    func finish(_ operation: NSDragOperation) {
        let callback = end
        end = nil
        callback?(operation)
    }
}

/// Never turn a link, an alias, or an unrelated replacement at the same
/// path into an authorization to discard the target. Use fresh resource
/// values, since URL caches them. /var and /tmp are macOS spelling aliases.
struct StationTrashTarget {
    let item: StationItem
    let disk, inode: UInt64
    let birth: Date
    let parent: StationDrop

    // The old URL may no longer exist after a rename. Normalize these
    // macOS spelling aliases without consulting the filesystem.
    static func native(_ name: String) -> String {
        name.hasPrefix("/var/") || name.hasPrefix("/tmp/") ? "/private" + name : name
    }

    static func direct(_ url: URL) -> Bool {
        guard StationDrop.local(url), url.query == nil, url.fragment == nil else { return false }
        let path = url.path
        let raw = URL(fileURLWithPath: path, isDirectory: false)
        let canonical = raw.resolvingSymlinksInPath().path
        guard native(canonical) == native(path) else { return false }
        return (try? raw.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile) == false
    }

    init?(_ item: StationItem, cache: URL) {
        let file = item.url
        let folder = file.deletingLastPathComponent()
        let path = file.resolvingSymlinksInPath().path.lowercased()
        let station = cache.deletingLastPathComponent().resolvingSymlinksInPath().path.lowercased()
        let user = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path.lowercased()
        let fresh = URL(fileURLWithPath: file.path, isDirectory: item.directory)
        guard !item.unavailable, !(item.kind == .file && StationDrop.weChat(file)),
            item.indirect != true, Self.direct(file),
            let flags = try? fresh.resourceValues(forKeys: [
                .isVolumeKey, .isSystemImmutableKey, .isUserImmutableKey, .volumeIsReadOnlyKey,
            ]),
            flags.isVolume == false, flags.isSystemImmutable != true,
            flags.isUserImmutable != true, flags.volumeIsReadOnly != true,
            !file.pathComponents.contains(where: { [".trash", ".trashes"].contains($0.lowercased()) }),
            path != "/", path != user, !user.hasPrefix(path + "/"),
            path != station, !station.hasPrefix(path + "/"),
            !["/system", "/usr", "/bin", "/sbin", "/library", "/dev", "/private/etc", "/opt"]
                .contains(where: { path == $0 || path.hasPrefix($0 + "/") }),
            !["/applications", "/users", "/volumes", "/private", "/private/tmp", "/private/var"].contains(path),
            folder.resolvingSymlinksInPath().path.lowercased() != "/volumes",
            !["desktop", "documents", "downloads", "library", "music", "movies", "pictures", "public", "applications"]
                .contains(where: { path == user + "/" + $0 }),
            let parent = try? StationDrop(folder),
            let stat = try? FileManager.default.attributesOfItem(atPath: file.path),
            (stat[.ownerAccountID] as? NSNumber)?.uint32Value == geteuid(),
            let disk = (stat[.systemNumber] as? NSNumber)?.uint64Value,
            let inode = (stat[.systemFileNumber] as? NSNumber)?.uint64Value,
            disk == item.volume, inode == item.inode,
            let date = stat[.modificationDate] as? Date, date == item.modified,
            let birth = stat[.creationDate] as? Date,
            (stat[.size] as? NSNumber)?.int64Value == item.bytes,
            let type = stat[.type] as? FileAttributeType
        else { return nil }
        if item.directory {
            guard type == .typeDirectory,
                let info = try? FileManager.default.attributesOfItem(atPath: folder.path),
                (info[.systemNumber] as? NSNumber)?.uint64Value == disk
            else { return nil }  // never a volume root
        } else {
            guard type == .typeRegular, (stat[.referenceCount] as? NSNumber)?.intValue == 1 else { return nil }
        }
        if item.kind == .temporary {
            guard UUID(uuidString: folder.lastPathComponent) != nil,
                folder.deletingLastPathComponent().standardizedFileURL.path == cache.standardizedFileURL.path,
                folder.resolvingSymlinksInPath().deletingLastPathComponent().path.lowercased() == station + "/temporary"
            else { return nil }
        } else if path.hasPrefix(station + "/") { return nil }
        self.item = item
        self.inode = inode
        self.disk = disk
        self.birth = birth
        self.parent = parent
    }
    func unchanged(cache: URL) -> Bool {
        guard parent.owns(item.url.deletingLastPathComponent()), let current = Self(item, cache: cache)
        else { return false }
        return current.disk == disk && current.inode == inode && current.birth == birth
    }
}

/// Resolve a drag against the current visible order, not the unfiltered
/// index. A partially selected stack may contain files the user did not pick.
struct StationRowSelection {
    let order: [UUID]
    let selected: Set<UUID>
    let picked: [StationItem]
    let urls: [URL]

    init(_ rows: [StationItem], selected: Set<UUID>) {
        let picks = rows.filter { selected.contains($0.id) }
        picked = picks
        order = rows.map(\.id)
        self.selected = Set(picks.map(\.id))
        urls = picks.contains(where: \.unavailable) ? [] : picks.map(\.url)
    }

    func menuRows(for row: [StationItem]) -> [StationItem] {
        row.contains(where: { selected.contains($0.id) }) ? picked : row
    }

    func payload(for row: [StationItem]) -> [URL] {
        if row.contains(where: { selected.contains($0.id) }) { return urls }
        return row.contains(where: \.unavailable) ? [] : row.map(\.url)
    }

    func click(
        _ ids: Set<UUID>, anchor: inout UUID?, modifiers: NSEvent.ModifierFlags,
        additive: Bool
    ) -> Set<UUID> {
        guard let first = order.firstIndex(where: ids.contains), let last = order.lastIndex(where: ids.contains)
        else { return selected }
        if modifiers.contains(.shift),
            let start = anchor.flatMap({ selected.contains($0) ? order.firstIndex(of: $0) : nil })
                ?? order.firstIndex(where: selected.contains)
        {
            anchor = order[start]
            let span = Set(order[min(start, first)...max(start, last)])
            return modifiers.contains(.command) ? selected.union(span) : span
        }
        anchor = order[first]
        let target = Set(order[first...last].filter(ids.contains))
        if additive || modifiers.contains(.command) {
            return target.isSubset(of: selected) ? selected.subtracting(target) : selected.union(target)
        }
        return target
    }
}

final class Station: NSObject, ObservableObject {
    static let shared = Station()
    static var dropTypes: [NSPasteboard.PasteboardType] {
        StationImport.dropTypes
    }
    static func size(_ bytes: Int64) -> String {
        if bytes < 1000 { return "\(bytes) 字节" }
        var amount = Double(bytes)
        let units = ["KB", "MB", "GB", "TB", "PB", "EB"]
        var i = -1
        while amount >= 1000 && i < units.count - 1 {
            amount /= 1000
            i += 1
        }
        return String(format: amount >= 100 ? "%.0f %@" : "%.1f %@", amount, units[i])
    }
    static let messagingApps = [
        "复制并打开 ChatGPT": ["com.openai.chat", "com.openai.codex"],
        "复制并打开微信": ["com.tencent.xinWeChat"],
        "复制并打开 QQ": ["com.tencent.qq", "com.tencent.qqbeta"],
    ]
    private static func application(for service: String) -> URL? {
        for id in messagingApps[service] ?? [] {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return url }
        }
        return nil
    }
    static var services: [String] {
        ["系统分享", "AirDrop", "邮件", "信息"] + messagingApps.keys.filter { application(for: $0) != nil }.sorted()
    }
    var onRoute: ([URL], Int) -> Void = { _, _ in }
    var onReceive: (Int, String) -> Void = { _, _ in }
    @Published var isBusy = false
    private var selectionAnchor: UUID?
    func chooseRows(
        _ ids: Set<UUID>, in scope: StationRowSelection,
        modifiers: NSEvent.ModifierFlags, additive: Bool
    ) {
        selected = scope.click(ids, anchor: &selectionAnchor, modifiers: modifiers, additive: additive)
    }
    // The desktop pet can hit-test its badge on every animation frame.
    // Recompute its payload only after a shelf or selection change.
    private var badgeCache: [URL]?
    @Published private(set) var items: [StationItem] = [] { didSet { badgeCache = nil } }
    @Published var selected = Set<UUID>() { didSet { badgeCache = nil } }
    var badgeURLs: [URL] {
        if let badgeCache { return badgeCache }
        let links = makeBadgeURLs()
        badgeCache = links
        return links
    }
    @Published var browsing = false
    lazy var folderPage = StationFinder(shelf: self)
    lazy var folderFloat = StationFinder(shelf: self)
    @Published var message = ""
    let cacheConnection = StationCacheConnection()
    var onRecoveryNeeded: () -> Void = {}
    @Published private(set) var deniedWeChatFile: URL?
    lazy var cacheRecovery = StationCacheRecovery(cacheConnection) { [weak self] file in
        self?.deniedWeChatFile = file
        if file == nil && self?.message == StationCacheRecovery.waiting { self?.message = "" }
    }
    private(set) var trashNotice = ""
    @Published var preview: URL?
    @Published private(set) var saving = false
    @Published var pending: [URL] = []
    @Published var defaultMinutes = 0 { didSet { persist() } }
    @Published var favoriteService = "系统分享" { didSet { persist() } }
    lazy var floating = StationFloat(station: self)
    @Published private(set) var undoTitle = ""
    private var removed = [(offset: Int, element: StationItem)]()
    private var archived = Set<UUID>()
    var count: Int { items.count }
    var temporaryCount: Int { items.filter { $0.kind == .temporary }.count }
    var lastFile: URL? { items.first(where: { !$0.unavailable })?.url }
    var temporaryBytes: Int64 { items.filter { $0.kind == .temporary && !$0.missing }.reduce(0) { $0 + $1.bytes } }
    var cleanable: [StationItem] { items.filter(canClean) }
    var busy: Bool { isBusy || saving }
    var capacity: Int64? {
        (try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage
    }
    private var watchdog: Timer?
    private var warned = Set<UUID>()
    private let fm = FileManager.default
    private let promiseQueue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 2
        q.qualityOfService = .utility
        return q
    }()
    private var senders: [UUID: StationShare] = [:]
    // Injectable sink keeps automated tests away from the user's Trash.
    #if STATION_VERIFY
        var discard: (URL) throws -> Void = { _ in throw CocoaError(.fileWriteNoPermission) }
        var approveTrash: ([StationItem]) -> Bool = { _ in false }
    #else
        var discard: (URL) throws -> Void = { url in try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
    #endif
    private var exportID: UUID?
    private static let dragHold = "已拖出 · 暂停清理"
    private static let copyHold = "已复制 · 暂停清理"
    private let root = appHome.appendingPathComponent("Station", isDirectory: true)
    private var cache: URL { root.appendingPathComponent("Temporary", isDirectory: true) }
    private var index: URL { root.appendingPathComponent("index-v1.json") }
    private struct Shelf: Codable {
        var items: [StationItem]
        var defaultMinutes: Int
        var favoriteService: String
    }
    private var loading = true
    override init() {
        super.init()
        do {
            try fm.createDirectory(at: cache, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if fm.fileExists(atPath: index.path) {
                let model = try JSONDecoder().decode(Shelf.self, from: Data(contentsOf: index))
                var seen = Set<UUID>()
                items = model.items.filter { $0.url.isFileURL && seen.insert($0.id).inserted }
                defaultMinutes = min(525600, max(0, model.defaultMinutes))
                favoriteService = model.favoriteService
            }
        } catch {
            message = "文件站索引读取失败，保留旧索引。\(error.localizedDescription)"
            try? fm.copyItem(at: index, to: root.appendingPathComponent("index-\(UUID().uuidString).json"))
        }
        loading = false
        _ = StationWeChatAssist.shared
        refresh()
        rescueWeChatReferences()
        let timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.sweep() }
        timer.tolerance = 8
        watchdog = timer
    }
    deinit { watchdog?.invalidate() }

    /// Upgrade only readable legacy WeChat file references. Keep all IDs and
    /// memberships, never pass a path back to WeChat for deletion, and keep
    /// the original reference on a failed copy. No scan of chat directories.
    func reselectWeChat(_ row: StationItem) {
        guard row.needsReimport == true, items.contains(row), !busy else { return }
        let panel = NSOpenPanel()
        panel.title = "重新选取微信文件"
        panel.message = "选中「" + row.shown + "」以保存站内副本。也可以取消后直接从微信重新拖入。"
        panel.prompt = "保存副本"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = row.url.deletingLastPathComponent()
        panel.nameFieldStringValue = row.shown
        guard panel.runModal() == .OK, let url = panel.url else { return }
        repairWeChat(row, with: url)
    }

    func repairWeChat(_ row: StationItem, with url: URL) {
        guard row.kind == .file, row.needsReimport == true, !busy, items.contains(row),
            Self.isWeChatSource(row.url), StationDrop.local(url),
            url.standardizedFileURL.path == row.url.standardizedFileURL.path
        else {
            message = "没有更改原记录。要添加其他文件，请直接拖入。"
            return
        }
        rescueWeChatReferences(selected: (row.id, url))
    }

    private func rescueWeChatReferences(selected: (UUID, URL)? = nil) {
        var replaced = 0, errors = 0
        var migrated = items
        for i in migrated.indices {
            let row = migrated[i]
            guard row.kind == .file, !row.directory, Self.isWeChatSource(row.url),
                selected == nil || selected?.0 == row.id else { continue }
            if selected == nil && (row.missing || row.needsReimport == true) {
                migrated[i].needsReimport = true
                continue
            }
            do {
                let copy = try importCopy(selected?.1 ?? row.url)
                var fresh = StationItem(url: copy, kind: .temporary)
                fresh.id = row.id
                fresh.added = row.added
                fresh.batchID = row.batchID
                fresh.inHistory = row.inHistory
                fresh.favorite = row.favorite
                fresh.pinned = row.pinned
                fresh.originApp = "微信"
                fresh.updateStats()
                guard !fresh.missing else { throw CocoaError(.fileReadUnknown) }
                migrated[i] = fresh
                replaced += 1
            } catch {
                migrated[i].needsReimport = true
                errors += 1
            }
        }
        if replaced > 0 {
            message = "已为 \(replaced) 项微信文件保留独立副本，原件不变。"
        }
        if errors > 0 { message = "\(errors) 项微信文件暂时无法读取，请点「重新选取」或从微信重新拖入。" }
        if items != migrated {
            items = migrated
            persist()
        }
    }

    private func persist() {
        guard !loading else { return }
        do {
            let shelf = Shelf(items: items, defaultMinutes: defaultMinutes, favoriteService: favoriteService)
            try JSONEncoder().encode(shelf).write(to: index, options: .atomic)
        } catch { message = "索引保存失败，请检查磁盘空间。\(error.localizedDescription)" }
    }

    /// Invoked only by the restore dialog after consent. The imported file
    /// cannot import its own bookmarks, expiration dates, ownership or leases.
    func mergeReferences(_ rows: [StationItem]) throws {
        var ids = Set(items.map(\.id))
        var paths = Set(items.map { $0.url.standardizedFileURL.path })
        let localCache = cache.resolvingSymlinksInPath().path + "/"
        var imported = [StationItem]()
        for row in rows where row.kind != .temporary && row.url.isFileURL && (row.url.host ?? "").isEmpty {
            let url = row.url.standardizedFileURL
            guard !ids.contains(row.id), !paths.contains(url.path),
                !url.resolvingSymlinksInPath().path.hasPrefix(localCache),
                fm.fileExists(atPath: url.path)
            else { continue }
            var item = StationItem(
                id: row.id, url: url, kind: row.kind, added: row.added, pinned: row.pinned, favorite: row.favorite)
            item.updateStats()
            guard !item.missing else { continue }
            if StationTrashTarget.direct(row.url) { item.bookmark = Self.makeBookmark(url) }
            else { item.indirect = true }
            imported.append(item)
            ids.insert(row.id)
            paths.insert(url.path)
        }
        guard !imported.isEmpty else { return }
        let combined = Shelf(items: items + imported, defaultMinutes: defaultMinutes, favoriteService: favoriteService)
        try JSONEncoder().encode(combined).write(to: index, options: .atomic)
        items = combined.items
    }

    func refresh() {
        var updated = items
        for i in updated.indices {
            var item = updated[i]
            if item.kind != .temporary, item.indirect != true, let data = item.bookmark,
                !fm.fileExists(atPath: item.url.path) || StationTrashTarget.direct(item.url) {
                var stale = false
                if let location = try? URL(
                    resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting], relativeTo: nil,
                    bookmarkDataIsStale: &stale)
                {
                    // Bookmark resolution may spell /var as /private/var.
                    // Keep the original URL when both names still identify the
                    // same path, so a fresh drop is merged into its old entry.
                    if item.url.path != location.path,
                        item.url.resolvingSymlinksInPath().path != location.resolvingSymlinksInPath().path
                    {
                        item.url = location
                    }
                    if stale { item.bookmark = Self.makeBookmark(location) }
                }
            }
            item.updateStats()
            updated[i] = item
        }
        if updated != items {
            items = updated
            persist()
        }
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "加入文件站"
        guard panel.runModal() == .OK else { return }
        add(panel.urls, kind: .file)
    }

    /// Each pasteboard item contributes at most one representation (a path list
    /// may name several files). File promises are callable only during a drop.
    enum StationImport {
        typealias TypeID = NSPasteboard.PasteboardType
        typealias Request = (URL, OperationQueue, @escaping (URL, Error?) -> Void) -> Void
        case file(URL)
        case fileOrPromise(URL, Request)
        case payload(Data, String, String)
        case promise(Request)
        case unavailable

        private static let filenames = TypeID("NSFilenamesPboardType")
        private static let legacyURL = TypeID("Apple URL pasteboard type")
        // Public NSFilesPromisePboardType. AppKit translates it to the
        // dynamic UTI included in NSFilePromiseReceiver.readableDraggedTypes.
        private static let legacyPromise = TypeID("Apple files promise pasteboard type")
        private static let promisedURL = TypeID("com.apple.pasteboard.promised-file-url")
        private static let images: [(TypeID, String)] = [
            (.png, "png"), (TypeID(UTType.jpeg.identifier), "jpg"), (TypeID(UTType.heic.identifier), "heic"),
            (TypeID(UTType.heif.identifier), "heif"), (TypeID(UTType.gif.identifier), "gif"),
            (TypeID(UTType.webP.identifier), "webp"), (TypeID(UTType.bmp.identifier), "bmp"), (.tiff, "tiff"),
        ]
        // Compare only the supported encodings. A filename UTI lookup can
        // return a dynamic tag when the system type registry is unavailable.
        private static func imageType(_ ext: String) -> TypeID? {
            let lower = ext.lowercased()
            let suffix = ["jpeg": "jpg", "jpe": "jpg", "tif": "tiff"][lower] ?? lower
            return images.first { $0.1 == suffix }?.0
        }
        private static let promised = NSFilePromiseReceiver.readableDraggedTypes.map { TypeID($0) }
        static let dropTypes: [TypeID] = promised
            + [promisedURL, legacyPromise, .fileURL, filenames, .URL, legacyURL, .string] + images.map(\.0)

        static func needsLocation(_ board: NSPasteboard) -> Bool {
            let fileTypes = [.fileURL, filenames, .URL, legacyURL, legacyPromise, promisedURL] + promised
            // Query names only. Even readObjects(NSURL.self) can synchronously
            // call the owner's data provider and cache a failed first result.
            return board.types?.contains(where: fileTypes.contains) == true
        }

        static func prepare(_ board: NSPasteboard, in stage: StationDrop) -> Pasteboard? {
            var handle: Pasteboard?
            guard stage.owns(stage.folder), PasteboardCreate(board.name.rawValue as CFString, &handle) == noErr,
                let handle else { return nil }
            PasteboardSynchronize(handle)
            guard PasteboardSetPasteLocation(handle, stage.folder as CFURL) == noErr else { return nil }
            return handle
        }

        // Some older senders advertise NSFilesPromisePboardType without an
        // NSFilePromiseReceiver. Only ask this live drag once, and never let a
        // returned name select a path outside this gesture's private folder.
        private static func legacyFiles(in stage: StationDrop, request: (URL) -> [String]?) -> [URL] {
            guard stage.owns(stage.folder), let names = request(stage.folder),
                  !names.isEmpty, stage.owns(stage.folder) else { return [] }
            var seen = Set<String>()
            var files = [URL]()
            for name in names {
                guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains("\0"),
                    name.utf8.count <= 255, seen.insert(name).inserted else { continue }
                let file = stage.folder.appendingPathComponent(name, isDirectory: false)
                guard file.lastPathComponent == name, stage.containsDelivery(file) else { continue }
                files.append(file)
            }
            return files
        }

        enum LegacyIntake {
            case none, deferred
            case named([Int: Request])
        }

        // A single old-style promise must be called in before asking its
        // owner for a URL or thumbnail. The names are not proof of delivery.
        // A group may mix ordinary files and promises, so inspect it first.
        static func legacyIntake(_ types: [TypeID], items: [NSPasteboardItem], existing: [Int: Request],
                                 in stage: StationDrop, request: (URL) -> [String]?) -> LegacyIntake {
            guard existing.isEmpty, needsLegacyRequest(types),
                  !items.contains(where: { $0.types.contains(promisedURL) }) else { return .none }
            guard items.count == 1 else { return .deferred }
            let files = legacyFiles(in: stage, request: request)
            guard !files.isEmpty else { return .none }
            var requests = [Int: Request]()
            for (index, file) in files.enumerated() { requests[index] = stagedRequest(file, in: stage) }
            return .named(requests)
        }

        static func legacyDeliveries(_ entries: [Self], in stage: StationDrop,
                                     request: (URL) -> [String]?) -> [Self] {
            guard entries.allSatisfy({ entry in
                switch entry {
                case .fileOrPromise(let url, _): return !readable(url)
                case .unavailable: return true
                default: return false
                }
            }) else { return entries }
            var deliveries = [Self]()
            for file in legacyFiles(in: stage, request: request) {
                if let existing = entries.first(where: {
                    if case .fileOrPromise(let source, _) = $0 {
                        return source.lastPathComponent == file.lastPathComponent && weChatContainer(source)
                    }
                    return false
                }) {
                    // Its delayed reader already observes this exact delivery
                    // and retains any usable image if the writer fails.
                    deliveries.append(existing)
                } else {
                    deliveries.append(.promise(stagedRequest(file, in: stage)))
                }
            }
            return deliveries.isEmpty ? entries : deliveries
        }

        static func needsLegacyRequest(_ types: [TypeID]) -> Bool {
            types.contains(legacyPromise) && !types.contains(promisedURL)
        }

        /// Keep the native URLs themselves through stat, snapshot and
        /// bookmark creation. A string reconstructed from a path has no grant.
        static func accessing<T>(_ urls: [URL], _ perform: () throws -> T) rethrows -> T {
            let opened = urls.filter { $0.startAccessingSecurityScopedResource() }
            defer { for url in opened { url.stopAccessingSecurityScopedResource() } }
            return try perform()
        }

        /// Pasteboard.h file promise handshake for providers advertising
        /// only kPasteboardTypeFileURLPromise, without a content-type marker.
        /// Request this flavor only on a drop and only after setting the
        /// destination. The provider never gets to choose a source path.
        private static func fileURLRequest(_ board: NSPasteboard, item: NSPasteboardItem) -> Request {
            let change = board.changeCount
            return { folder, queue, reply in
                guard board.changeCount == change, let target = try? StationDrop(folder),
                    let handle = prepare(board, in: target),
                    let data = withExtendedLifetime(handle, { item.data(forType: promisedURL) }),
                    let raw = String(data: data, encoding: .utf8),
                    let file = URL(string: raw.trimmingCharacters(in: CharacterSet(charactersIn: "\0\r\n \t"))),
                    target.containsDelivery(file)
                else { return reply(folder, CocoaError(.fileReadNoPermission)) }
                stagedRequest(file, in: target)(folder, queue, reply)
            }
        }

        /// Some providers use public.file-url for a delivery into the location
        /// supplied above. It is never an external reference, even if the path
        /// is already readable. Recheck ownership while the writer finishes.
        private static func stagedRequest(_ file: URL, in target: StationDrop) -> Request {
            { folder, queue, reply in
                guard target.owns(folder), target.containsDelivery(file)
                else { return reply(folder, CocoaError(.fileReadNoPermission)) }
                let deadline = DispatchTime.now() + 60
                @Sendable func poll(_ previous: StationDrop.Receipt?) {
                    guard target.owns(folder), DispatchTime.now() < deadline else {
                        return reply(folder, CocoaError(.fileReadUnknown))
                    }
                    let current = target.receipt(file)
                    if let current, current == previous, current.url.hasDirectoryPath || completeImageIfNeeded(current.url) {
                        return reply(current.url, nil)
                    }
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.4) {
                        queue.addOperation { poll(current) }
                    }
                }
                queue.addOperation { poll(nil) }
            }
        }

        static func weChatContainer(_ file: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
            guard StationDrop.local(file), file.query == nil, file.fragment == nil, !file.hasDirectoryPath else {
                return false
            }
            let containers = home.appendingPathComponent("Library/Containers", isDirectory: true).path.lowercased() + "/"
            let path = file.standardizedFileURL.path.lowercased()
            return ["com.tencent.xinwechat", "com.tencent.wechat"].contains {
                path.hasPrefix(containers + $0 + "/data/")
            }
        }

        /// Ask only this item's owner for its advertised image representations,
        /// while the drag is live. Never use the drag icon or a document preview.
        private static func representations(_ item: NSPasteboardItem?, for source: URL, home: URL) -> [(Data, String)] {
            guard let item, let preferred = imageType(source.pathExtension) else { return [] }
            let weChat = weChatContainer(source, home: home)
            var remaining = 64 * 1024 * 1024
            var values = [(Data, String)]()
            for (type, ext) in images.filter({ $0.0 == preferred }) + images.filter({ $0.0 != preferred }) {
                guard weChat || type == preferred, item.types.contains(type), remaining > 0,
                    let data = item.data(forType: type), !data.isEmpty, data.count <= remaining else { continue }
                remaining -= data.count
                values.append((data, ext))
            }
            return values
        }

        // The primary JPEG can end before the file does. In particular,
        // WeChat can append a short trailer after the last scan. Walk marker
        // boundaries so an EXIF thumbnail's EOI cannot finish the main image.
        private static func hasJPEGEnd(_ data: Data) -> Bool {
            data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
                let n = raw.count
                guard n >= 4, raw[0] == 0xff, raw[1] == 0xd8, let base = raw.baseAddress else { return false }
                var pos = 2, scanning = false, sawScan = false
                while pos < n {
                    if scanning {
                        guard let marker = memchr(base.advanced(by: pos), 0xff, n - pos) else { return false }
                        pos = base.distance(to: marker)
                    }
                    guard raw[pos] == 0xff else { return false }
                    repeat { pos += 1 } while pos < n && raw[pos] == 0xff
                    guard pos < n else { return false }
                    let code = raw[pos]
                    pos += 1
                    // Stuffed FF and restart markers belong to scan data.
                    if scanning && (code == 0 || (0xd0...0xd7).contains(code)) { continue }
                    if code == 0xd9 { return sawScan && n - pos <= 64 * 1024 }
                    guard code >= 0xc0, !(0xd0...0xd8).contains(code), n - pos >= 2 else { return false }
                    let length = Int(raw[pos]) * 256 + Int(raw[pos + 1])
                    guard length >= 2, length <= n - pos else { return false }
                    pos += length
                    scanning = code == 0xda
                    sawScan = sawScan || scanning
                }
                return false
            }
        }

        private static func endMarker(_ type: String) -> [UInt8] {
            switch type {
            case UTType.jpeg.identifier: return [0xff, 0xd9]
            case UTType.png.identifier: return [0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82]
            case UTType.gif.identifier: return [0x3b]
            default: return []
            }
        }

        // Materialize the pixels before checking the final status. ImageIO
        // can otherwise report a truncated scan as complete. This does not
        // alter the bytes subsequently delivered to the station.
        static func decodedImage(_ data: Data, ext: String) -> Int? {
            guard let type = imageType(ext) else { return nil }
            if type.rawValue == UTType.jpeg.identifier {
                guard hasJPEGEnd(data) else { return nil }
            } else {
                let marker = endMarker(type.rawValue)
                guard data.suffix(marker.count).elementsEqual(marker) else { return nil }
            }
            guard let decoder = CGImageSourceCreateWithData(data as CFData, nil),
                CGImageSourceGetType(decoder) as String? == type.rawValue,
                CGImageSourceGetCount(decoder) > 0, CGImageSourceGetStatus(decoder) == .statusComplete,
                let info = CGImageSourceCopyPropertiesAtIndex(decoder, 0, nil) as? [CFString: Any],
                let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
                width > 0, height > 0, width <= 32768, height <= 32768, width * height <= 40_000_000,
                let frame = CGImageSourceCreateImageAtIndex(decoder, 0,
                    [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
            // On macOS, reading metadata first may defer JPEG decoding even
            // with ShouldCacheImmediately. Force the pixel provider to finish.
            if type.rawValue == UTType.jpeg.identifier {
                guard let pixels = frame.dataProvider?.data, CFDataGetLength(pixels) > 0 else { return nil }
            }
            guard CGImageSourceGetStatusAtIndex(decoder, 0) == .statusComplete else { return nil }
            return width * height
        }

        /// A usable image supplied by WeChat may be a resized rendition.
        /// Its name and shelf label must never imply that it is the original.
        private static func imageDelivery(_ values: [(Data, String)], source: URL, knownSize: Int64?,
                                          allowCopy: Bool, to target: StationDrop) throws -> URL? {
            var choice: (bytes: Data, ext: String, area: Int)?
            var exact = false
            for (bytes, ext) in values {
                guard let pixels = autoreleasepool(invoking: { decodedImage(bytes, ext: ext) }) else { continue }
                if knownSize == Int64(bytes.count), imageType(source.pathExtension) == imageType(ext) {
                    choice = (bytes, ext, pixels)
                    exact = true
                    break
                }
                // Small thumbnails and icons are not useful as attachments.
                if allowCopy, pixels >= 90_000, pixels > (choice?.area ?? 0) { choice = (bytes, ext, pixels) }
            }
            guard let choice, target.owns(target.folder) else { return nil }
            var stem = source.deletingPathExtension().lastPathComponent
            if stem.utf8.count > 180 { stem = String(UUID().uuidString.prefix(12)) }
            let name = exact ? source.lastPathComponent : stem + "-微信图片副本." + choice.ext
            let file = target.folder.appendingPathComponent(name, isDirectory: false)
            guard target.containsDelivery(file) else { throw CocoaError(.fileWriteNoPermission) }
            try choice.bytes.write(to: file, options: .withoutOverwriting)
            return file
        }

        /// A placeholder may become nonempty well before the last image scan
        /// is written. Apply this check to late arrivals, not ordinary files.
        static func completeImageIfNeeded(_ url: URL) -> Bool {
            guard imageType(url.pathExtension) != nil else { return true }
            guard let decoder = CGImageSourceCreateWithURL(url as CFURL, nil),
                  CGImageSourceGetStatus(decoder) == .statusComplete,
                  let type = CGImageSourceGetType(decoder) as String?,
                  CGImageSourceGetCount(decoder) > 0,
                  CGImageSourceGetStatusAtIndex(decoder, 0) == .statusComplete else { return false }
            let marker = endMarker(type)
            if marker.isEmpty { return true }
            guard let file = try? FileHandle(forReadingFrom: url) else { return false }
            defer { try? file.close() }
            do {
                let size = try file.seekToEnd()
                guard size >= marker.count else { return false }
                // Keep the original streaming end check for unusually large
                // originals. Never load an unbounded file into memory.
                if type == UTType.jpeg.identifier, size <= 64 * 1024 * 1024,
                   let info = CGImageSourceCopyPropertiesAtIndex(decoder, 0, nil) as? [CFString: Any],
                   let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
                   (1...32768).contains(w), (1...32768).contains(h), w * h <= 40_000_000 {
                    try file.seek(toOffset: 0)
                    guard let data = try file.read(upToCount: Int(size)), data.count == Int(size),
                          try file.seekToEnd() == size else { return false }
                    return autoreleasepool { decodedImage(data, ext: "jpg") != nil }
                }
                try file.seek(toOffset: size - UInt64(marker.count))
                return try file.read(upToCount: marker.count)?.elementsEqual(marker) == true
            } catch { return false }
        }

        /// A sender may complete synchronously, before we even ask it for
        /// public.file-url. Buffer these callbacks until its drop item is bound.
        /// One serial queue preserves the order of multi-file legacy replies.
        private final class LiveReply {
            let serial = DispatchQueue(label: "local.eridu.promise.reply")
            private var early = [(URL, Error?)]()
            private var reader: ((URL, Error?) -> Void)?
            func receive(_ file: URL, _ error: Error?) {
                serial.async {
                    if let reader = self.reader { reader(file, error) }
                    else { self.early.append((file, error)) }
                }
            }
            func bind(_ reader: @escaping (URL, Error?) -> Void) {
                serial.async {
                    self.reader = reader
                    for (url, error) in self.early { reader(url, error) }
                    self.early.removeAll()
                }
            }
        }

        /// Start every promise on the main thread while the drag is live,
        /// before requesting ordinary URLs or previews from the same owner.
        static func startPromises(_ requests: [Int: Request], in stage: StationDrop) -> [Int: Request] {
            guard !requests.isEmpty, stage.owns(stage.folder) else { return [:] }
            let queue = OperationQueue()
            queue.qualityOfService = .userInitiated
            queue.maxConcurrentOperationCount = 2
            var result = [Int: Request]()
            for (index, request) in requests.sorted(by: { $0.key < $1.key }) {
                let pending = LiveReply()
                request(stage.folder, queue, pending.receive)
                result[index] = { folder, _, reader in
                    guard stage.owns(folder) else { return reader(folder, CocoaError(.fileWriteNoPermission)) }
                    pending.bind(reader)
                }
            }
            return result
        }

        // Pasteboard.h: request-only flavors aren't enumerated. Ask only for
        // the public file promise on the exact drop whose location we set.
        // Keep all native pasteboard calls inside performDragOperation.
        struct FileFlavor {
            let flags: PasteboardFlavorFlags
            let read: () -> Data?
        }

        private static func fileFlavor(_ handle: Pasteboard, board: NSPasteboard, change: Int) -> FileFlavor? {
            var count = 0, item: PasteboardItemID?
            var flags: PasteboardFlavorFlags = []
            let type = promisedURL.rawValue as CFString
            guard Thread.isMainThread, board.changeCount == change,
                  PasteboardGetItemCount(handle, &count) == noErr, count == 1,
                  PasteboardGetItemIdentifier(handle, 1, &item) == noErr, let item,
                  PasteboardGetItemFlavorFlags(handle, item, type, &flags) == noErr else { return nil }
            return FileFlavor(flags: flags) {
                var bytes: CFData?
                guard board.changeCount == change,
                      PasteboardCopyItemFlavorData(handle, item, type, &bytes) == noErr, let bytes,
                      board.changeCount == change else { return nil }
                return bytes as Data
            }
        }

        static func hiddenFileRequest(_ items: [NSPasteboardItem], existing: [Int: Request],
                                      in stage: StationDrop, probe: () -> FileFlavor?) -> Request? {
            guard existing.isEmpty, items.count == 1, items[0].types.contains(.fileURL),
                  !items[0].types.contains(promisedURL), stage.owns(stage.folder),
                  let flavor = probe(), flavor.flags.contains([.requestOnly, .promised]),
                  !flavor.flags.contains(.systemTranslated),
                  let bytes = flavor.read(), bytes.count <= 16_384,
                  let raw = String(data: bytes, encoding: .utf8),
                  let file = URL(string: raw.trimmingCharacters(in: CharacterSet(charactersIn: "\0\r\n \t"))),
                  StationDrop.local(file), !file.hasDirectoryPath, !file.lastPathComponent.hasPrefix("."),
                  !file.lastPathComponent.contains("/"),
                  StationTrashTarget.native(file.path) == StationTrashTarget.native(
                      stage.folder.appendingPathComponent(file.lastPathComponent, isDirectory: false).path),
                  stage.containsDelivery(file) else { return nil }
            // Never keep the pasteboard or its owner after this call. Only
            // the validated immediate child of this one stage may be polled.
            return stagedRequest(file, in: stage)
        }

        static func liveRequests(_ sender: NSDraggingInfo, board: NSPasteboard, stage: StationDrop,
                                 handle: Pasteboard?, change: Int) -> [Int: Request] {
            var owners = [Int: NSFilePromiseReceiver]()
            sender.enumerateDraggingItems(options: [], for: nil, classes: [NSFilePromiseReceiver.self],
                                          searchOptions: [:]) { item, index, _ in
                if let receiver = item.item as? NSFilePromiseReceiver { owners[index] = receiver }
            }
            let items = board.pasteboardItems ?? []
            if owners.isEmpty {
                // Some legacy bridges only expose receivers at board level.
                let receivers = board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
                let indices = items.indices.filter { items[$0].types.contains(where: promised.contains) }
                for (offset, receiver) in receivers.enumerated() {
                    let index = indices.indices.contains(offset) ? indices[offset]
                        : (items.count == 1 && receivers.count == 1 ? 0 : items.count + offset)
                    owners[index] = receiver
                }
            }
            var requests: [Int: Request] = owners.mapValues { provider in
                { folder, queue, reader in
                    provider.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: queue, reader: reader)
                }
            }
            for (index, item) in items.enumerated() where requests[index] == nil && item.types.contains(promisedURL) {
                requests[index] = fileURLRequest(board, item: item)
            }
            if let handle, !needsLegacyRequest(board.types ?? []),
               let request = hiddenFileRequest(items, existing: requests, in: stage, probe: {
                   fileFlavor(handle, board: board, change: change)
               }) {
                requests[0] = request
            }
            return startPromises(requests, in: stage)
        }

        /// Keep accepting genuine replies while a sender is downloading.
        /// A local copy and a provider must never both publish the same item.
        private final class PromiseGate {
            private let lock = NSLock()
            private var delivered = Set<String>()
            private var recovered = false
            private var failed = false
            private let deadline = DispatchTime.now() + 60
            var pending: Bool { lock.withLock { !failed && DispatchTime.now() < deadline } }
            var finished: Bool { lock.withLock { !delivered.isEmpty } }
            func fail() { lock.withLock { failed = true } }
            func admit(_ file: URL) -> Bool {
                lock.withLock {
                    !recovered && delivered.insert(file.lastPathComponent).inserted
                }
            }
            func claimFallback() -> Bool {
                lock.withLock {
                    guard !recovered, delivered.isEmpty else { return false }
                    recovered = true
                    return true
                }
            }
        }

        private static func requestWeChat(_ provider: @escaping Request, source: URL,
                                          images: [(Data, String)], home: URL, watchStage: Bool) -> Request {
            { folder, queue, reply in
                guard let target = try? StationDrop(folder) else { return reply(folder, CocoaError(.fileWriteNoPermission)) }
                let gate = PromiseGate()
                provider(folder, queue) { file, error in
                    guard error == nil, target.containsDelivery(file) else { return gate.fail() }
                    guard gate.admit(file) else { return }
                    if let receipt = target.receipt(file), receipt.url.hasDirectoryPath || completeImageIfNeeded(receipt.url) {
                        reply(file, nil)
                    } else {
                        stagedRequest(file, in: target)(folder, queue, reply)
                    }
                }
                delayedFile(source, images: images, home: home, watchStage: watchStage, gate: gate)(folder, queue, reply)
            }
        }

        /// Yield the provider queue between probes so a missing first item
        /// never blocks delivery of the rest of the selection.
        private static func delayedFile(_ source: URL, images: [(Data, String)], home: URL,
                                        watchStage: Bool, gate: PromiseGate? = nil) -> Request {
            { folder, queue, reply in
                guard let target = try? StationDrop(folder), StationDrop.local(source),
                    source.query == nil, source.fragment == nil, !source.hasDirectoryPath,
                    Station.isTransferSource(source) else { return reply(folder, CocoaError(.fileReadUnknown)) }
                let scoped = source.startAccessingSecurityScopedResource()
                let weChat = weChatContainer(source, home: home)
                let existingURL = gate != nil && readable(source) && completeImageIfNeeded(source)
                let delivery = folder.appendingPathComponent(source.lastPathComponent, isDirectory: false)
                let deadline = DispatchTime.now() + 1.6
                @Sendable func release() {
                    if scoped { source.stopAccessingSecurityScopedResource() }
                }
                @Sendable func finish(_ value: URL, _ error: Error?) {
                    release()
                    reply(value, error)
                }
                @Sendable func probe(_ previous: StationWeChatLookup.Match?, _ earlier: StationDrop.Receipt?,
                                     _ stable: Int, _ denied: Int) {
                    if gate?.finished == true { return release() }
                    guard target.owns(folder) else {
                        if gate?.claimFallback() == false { return release() }
                        return finish(folder, CocoaError(.fileWriteNoPermission))
                    }
                    let staged = weChat && watchStage ? target.receipt(delivery) : nil
                    let original = StationWeChatLookup.original(source)
                    let unchanged = original.map { item in
                        previous?.inode == item.inode && previous?.volume == item.volume
                            && previous?.modified == item.modified && previous?.bytes == item.bytes
                    } ?? false
                    let quiet = (staged != nil ? staged == earlier : unchanged) ? stable + 1 : 0
                    var info = stat()
                    let known = lstat(source.path, &info) == 0
                    if known && info.st_mode & S_IFMT != S_IFREG {
                        if gate?.claimFallback() == false { return release() }
                        return finish(folder, CocoaError(.fileReadNoPermission))
                    }
                    let blocked = known && info.st_size > 0 && original == nil && !StationDrop.canReadRegularFile(source)
                        && (errno == EACCES || errno == EPERM) ? denied + 1 : 0
                    if quiet >= 3 {
                        if let staged, !staged.url.hasDirectoryPath, completeImageIfNeeded(staged.url),
                           target.receipt(staged.url) == staged {
                            if gate?.claimFallback() == false { return release() }
                            return finish(staged.url, nil)
                        }
                        if let original, unchanged, (!existingURL || gate?.pending != true),
                           (!weChat || completeImageIfNeeded(source)), original.current() {
                            if gate?.claimFallback() == false { return release() }
                            do { return finish(try target.snapshot(source), nil) }
                            catch { return finish(folder, error) }
                        }
                    }
                    let fast = DispatchTime.now() < deadline
                    if fast || gate?.pending == true {
                        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + (fast ? 0.1 : 0.4)) {
                            queue.addOperation { probe(original, staged, quiet, blocked) }
                        }
                        return
                    }
                    if gate?.claimFallback() == false { return release() }
                    if staged == nil, original == nil {
                        do {
                            if let image = try imageDelivery(images, source: source, knownSize: blocked >= 2 ? info.st_size : nil,
                                                             allowCopy: weChat, to: target) {
                                return finish(image, nil)
                            }
                        } catch { return finish(folder, error) }
                    }
                    if weChat {
                        return finish(folder, StationWeChatReadDenied(source: source, automatic: true, watchStage: watchStage))
                    }
                    finish(folder, CocoaError(.fileReadUnknown))
                }
                queue.addOperation { probe(nil, nil, 0, 0) }
            }
        }

        static func read(
            _ board: NSPasteboard, native: [URL], promises: [Request] = [], isDrop: Bool = false,
            stage: StationDrop? = nil
        ) -> [Self] {
            readItems(board.pasteboardItems ?? [], native: native, promises: promises, isDrop: isDrop,
                      stage: stage, board: board)
        }

        /// Keep attachment interpretation independent of pasteboard ownership.
        /// Only a live board can be asked for legacy names and URL promises.
        static func readItems(
            _ entries: [NSPasteboardItem], native: [URL], promises: [Request] = [], isDrop: Bool = false,
            stage: StationDrop? = nil, board: NSPasteboard? = nil, home: URL = FileManager.default.homeDirectoryForCurrentUser,
            started: [Int: Request] = [:]
        ) -> [Self] {
            let urls = Dictionary(native.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
            func resolve(_ text: String) -> URL? {
                guard let path = StationDrop.path(text) else { return nil }
                return urls[path.path] ?? path
            }
            // A shared paste location gives no provenance for an unannounced
            // file in a multi-item drop. Never match these just by basename.
            let singleItem = entries.count <= 1 && native.count <= 1 && promises.count + started.count <= 1
            func attachment(_ file: URL, provider: Request? = nil, item: NSPasteboardItem? = nil,
                            single: Bool = true, live: Bool = false) -> Self {
                if let stage, stage.containsDelivery(file) {
                    return .promise(provider ?? stagedRequest(file, in: stage))
                }
                if isDrop && weChatContainer(file, home: home) {
                    let hasImage = item.map { holder in images.contains { holder.types.contains($0.0) } } ?? false
                    let values = !hasImage || (readable(file) && completeImageIfNeeded(file))
                        ? [] : representations(item, for: file, home: home)
                    if let provider {
                        let request = requestWeChat(provider, source: file, images: values, home: home,
                                                   watchStage: singleItem && single)
                        return live ? .promise(request) : .fileOrPromise(file, request)
                    }
                    return .fileOrPromise(file, delayedFile(file, images: values, home: home, watchStage: singleItem && single))
                }
                if live, let provider { return .promise(provider) }
                return provider.map { .fileOrPromise(file, $0) } ?? .file(file)
            }
            // Legacy names such as NSFilenamesPboardType aren't UTIs. Read
            // them from the board, never directly from NSPasteboardItem.
            if promises.isEmpty, started.isEmpty, let board, board.types?.contains(filenames) == true,
                !entries.contains(where: { $0.types.contains(promisedURL) }),
                !entries.allSatisfy({ $0.types.contains(.fileURL) }) || entries.isEmpty,
                let names = board.propertyList(forType: filenames) as? [String], !names.isEmpty,
                names.count >= entries.count
            {
                return names.enumerated().map { index, name in
                    let item = entries.count == names.count ? entries[index] : nil
                    return resolve(name).map { attachment($0, item: item, single: names.count == 1) } ?? .unavailable
                }
            }
            var requests = promises[...]
            var result = [Self]()
            for (index, item) in entries.enumerated() {
                let registered = item.types.contains(where: promised.contains)
                let hasURLPromise = item.types.contains(promisedURL)
                let hasPromise = registered || hasURLPromise
                // A legacy bridge can expose the receiver only at board level.
                let single = entries.count == 1 && requests.count == 1
                let live = started[index] != nil
                var request = started[index] ?? ((registered || single) ? requests.popFirst() : nil)
                if isDrop && request == nil && hasURLPromise, let board {
                    request = fileURLRequest(board, item: item)
                }
                let file = item.string(forType: .fileURL)
                var link = item.string(forType: .URL)
                if link == nil, file == nil, entries.count == 1, let board, board.types?.contains(legacyURL) == true {
                    link = (board.propertyList(forType: legacyURL) as? [String])?.first
                }
                // A real file beats an inline thumbnail, title or link. Avoid
                // mistaking a promised filename for a completed file.
                let candidates = [file, link].compactMap { $0.flatMap(resolve) }
                if let stage, let url = candidates.first(where: stage.containsDelivery) {
                    result.append(.promise(request ?? stagedRequest(url, in: stage)))
                    continue
                }
                // Keep the native source as a recovery hint even if the sender
                // also advertises a promise. Never discover paths from its reply.
                if let url = candidates.first(where: readable) {
                    result.append(attachment(url, provider: request, item: item, live: live))
                    continue
                }
                if let request {
                    if isDrop, let url = candidates.first(where: { weChatContainer($0, home: home) }) {
                        result.append(attachment(url, provider: request, item: item, live: live))
                    } else { result.append(.promise(request)) }
                    continue
                }
                if isDrop,
                    let url = [file, link].compactMap({ text -> URL? in
                        guard let text, text.lowercased().hasPrefix("file:") else { return nil }
                        return resolve(text)
                    }).first(where: Station.isTransferSource), !url.hasDirectoryPath,
                    url.query == nil, url.fragment == nil
                {
                    let bytes = representations(item, for: url, home: home)
                    result.append(.fileOrPromise(url, delayedFile(url, images: bytes, home: home, watchStage: singleItem)))
                    continue
                }
                let text = item.string(forType: .string)
                let lines = text?.split(whereSeparator: \.isNewline) ?? []
                let paths = lines.compactMap { resolve(String($0)) }
                let onlyPaths = !paths.isEmpty && paths.count == lines.count
                if onlyPaths && paths.contains(where: readable) {
                    result.append(contentsOf: paths.map(Self.file))
                    continue
                }
                if let (data, ext) = image(item) {
                    result.append(.payload(data, ext == "png" ? "截图" : "图像", ext))
                    continue
                }
                if let link, let url = URL(string: link), ["http", "https"].contains(url.scheme?.lowercased()),
                    url.host != nil,
                    let data = try? PropertyListSerialization.data(
                        fromPropertyList: ["URL": link], format: .xml, options: 0)
                {
                    result.append(.payload(data, "链接", "webloc"))
                    continue
                }
                if let text, !text.isEmpty, !onlyPaths, !hasPromise, file == nil, link == nil,
                    !text.lowercased().hasPrefix("file:")
                {
                    result.append(.payload(Data(text.utf8), "便笺", "txt"))
                    continue
                }
                if !hasPromise || promises.isEmpty { result.append(.unavailable) }
            }
            result.append(contentsOf: requests.map(Self.promise))
            for index in started.keys.sorted() where !entries.indices.contains(index) {
                if let request = started[index] { result.append(.promise(request)) }
            }
            if started.isEmpty, promises.isEmpty, result.allSatisfy(\.unavailableItem), !native.isEmpty {
                return native.map { attachment($0) }
            }
            return result
        }

        private var unavailableItem: Bool {
            if case .unavailable = self { return true }
            return false
        }

        private static func readable(_ url: URL) -> Bool {
            // A temporary attachment may be only a directory entry or
            // zero-length placeholder. Prefer real bytes from its provider.
            if Station.isTransferSource(url) && !url.hasDirectoryPath {
                return StationDrop.canReadRegularFile(url)
            }
            return FileManager.default.isReadableFile(atPath: url.path)
        }

        private static func image(_ item: NSPasteboardItem, matching uti: TypeID? = nil) -> (Data, String)? {
            for (type, ext) in images where item.types.contains(type) {
                if let uti, type != uti { continue }
                if let data = item.data(forType: type), !data.isEmpty { return (data, ext) }
            }
            return nil
        }
    }

    /// Only a real drop may call receivePromisedFiles. Pasting outside a
    /// drag session must never ask a provider to fulfill a promise.
    func receiveDrop(_ sender: NSDraggingInfo) -> Bool {
        receiveBoard(sender.draggingPasteboard, isDrop: true, sender: sender)
    }

    @discardableResult
    func receive(_ board: NSPasteboard) -> Bool {
        receiveBoard(board, isDrop: false)
    }

    func receiveBoard(_ board: NSPasteboard, isDrop: Bool, sender: NSDraggingInfo? = nil) -> Bool {
        let gesture = isDrop ? StationWeChatAssist.shared.capture(sender) : nil
        let external = isDrop && sender != nil && sender?.draggingSource == nil
        let weChat = external && StationInlineDrop.isWeChatFrontmost()
        return Self.withBoard(board, isDrop: isDrop, staging: staging, sender: sender) { entries, stage in
            let origins = external ? StationInlineDrop.sources(board, count: entries.count) : [:]
            return acceptBoard(entries, stage: stage, board: board, gesture: gesture,
                               external: external, sources: origins, fromWeChat: weChat)
        }
    }

    func acceptBoard(_ entries: [StationImport], stage: StationDrop?, board: NSPasteboard,
                     gesture: StationWeChatAssist.Gesture?, external: Bool,
                     sources: [Int: URL], fromWeChat: Bool) -> Bool {
        let id = UUID()
        let weChat = fromWeChat || !sources.isEmpty
        let promised = entries.contains { entry in
            switch entry {
            case .promise, .fileOrPromise: return true
            default: return false
            }
        }
        let accepted: Bool
        if external, let stage, weChat || promised {
            accepted = receiveInline(entries, stage: stage, sources: sources, batchID: id, weChat: weChat)
        } else {
            accepted = storeImports(entries, batchID: id, stage: stage)
        }
        if external, accepted, weChat, awaitingDelivery.isEmpty, entries.count == 1,
           case .fileOrPromise(let file, _) = entries.first, Self.isWeChatSource(file),
           items.contains(where: { $0.batchID == id && $0.originApp == "微信" }) {
            StationWeChatAssist.shared.receivedAddress()
        }
        if external, accepted, weChat, !awaitingDelivery.isEmpty {
            let native: URL?
            let route: String
            if case .fileOrPromise(let address, _) = entries.first { native = address; route = "address" }
            else { native = nil; route = "provider" }
            let file = entries.count == 1 ? StationTrigger.source(board, hints: sources, native: native) : nil
            if fromWeChat, let file, native != nil, cacheConnection.root == nil {
                // Give native delivery and any requested button action priority.
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
                    guard let self, self.latestIntake == id else { return }
                    self.cacheRecovery.offerTemporaryDirectory(for: file)
                }
            }
            StationWeChatAssist.shared.schedule(gesture, file: file, count: entries.count, route: route, stage: stage) { [weak self] file in
                guard let self, self.latestIntake == id else { return false }
                return !self.awaitingDelivery.isEmpty || (self.deniedWeChatFile == file && self.cacheRecovery.listening)
            }
        }
        return accepted
    }

    @discardableResult
    func receiveInline(_ entries: [StationImport], stage: StationDrop, sources: [Int: URL] = [:],
                       batchID: UUID = UUID(), weChat: Bool = true) -> Bool {
        var hints = sources
        for (offset, entry) in entries.enumerated() {
            if case .fileOrPromise(let file, _) = entry { hints[offset] = file }
        }
        let accepted = storeImports(entries, batchID: batchID, stage: stage,
                                    inline: StationInlineDrop(stage), sources: hints, weChat: weChat)
        if accepted && weChat { selectIntakeView() }
        return accepted
    }

    static func withBoard(_ board: NSPasteboard, isDrop: Bool, perform: ([StationImport]) -> Bool) -> Bool {
        withBoard(board, isDrop: isDrop, staging: createStage) { entries, stage in
            defer { stage?.discardEmptyStage() }
            return perform(entries)
        }
    }

    /// Set the location before resolving even a regular file URL. All
    /// requests in this drop must share the same directory, independent
    /// of the window the user visits after releasing the mouse.
    static func withBoard(
        _ board: NSPasteboard, isDrop: Bool, staging: () throws -> URL, sender: NSDraggingInfo? = nil,
        perform: ([StationImport], StationDrop?) -> Bool
    ) -> Bool {
        let change = isDrop && sender != nil ? board.changeCount : nil
        let stage = isDrop && (sender != nil || StationImport.needsLocation(board)) ? try? StationDrop(staging()) : nil
        let handle = stage.flatMap { StationImport.prepare(board, in: $0) }
        defer { withExtendedLifetime(handle) {} }
        func requestLegacy(_ folder: URL) -> [String]? {
            guard let sender, let change, board.changeCount == change else { return nil }
            let names = sender.namesOfPromisedFilesDropped(atDestination: folder)
            return board.changeCount == change ? names : nil
        }
        var started = [Int: StationImport.Request]()
        var legacyGroup = false
        if isDrop, let sender, let stage, let change {
            started = StationImport.liveRequests(sender, board: board, stage: stage, handle: handle, change: change)
            if started.isEmpty, let types = board.types, StationImport.needsLegacyRequest(types) {
                switch StationImport.legacyIntake(types, items: board.pasteboardItems ?? [], existing: started,
                                                  in: stage, request: requestLegacy) {
                case .none: break
                case .deferred: legacyGroup = true
                case .named(let deliveries): started = deliveries
                }
            }
        }
        let providers = isDrop && (sender == nil || stage == nil)
            ? board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? [] : []
        let native = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            as? [URL] ?? []).filter(StationDrop.local)
        return StationImport.accessing(native) {
            let requests: [StationImport.Request] = providers.map { provider in
                { folder, queue, reader in
                    provider.receivePromisedFiles(
                        atDestination: folder, options: [:], operationQueue: queue, reader: reader)
                }
            }
            var entries = StationImport.readItems(board.pasteboardItems ?? [], native: native,
                promises: requests, isDrop: isDrop, stage: stage, board: board, started: started)
            if legacyGroup, let stage {
                entries = StationImport.legacyDeliveries(entries, in: stage, request: requestLegacy)
            }
            // A native file URL may be a placeholder even when this item
            // advertises complete bytes. Resolve the declared representation
            // synchronously, before the source releases the dragging board.
            if let change, board.changeCount == change, sender?.draggingSource == nil, stage != nil,
               started.isEmpty, providers.isEmpty, !legacyGroup, entries.count == 1,
               case .fileOrPromise(let file, let fallback) = entries[0],
               StationImport.weChatContainer(file), StationTrigger.Source.inspect(file) != .ready,
               StationTrigger.source(board, hints: [0: file]) != nil,
               let provide = StationInlineDrop.contentRequest(board, source: file), board.changeCount == change {
                entries[0] = .promise { folder, queue, reply in
                    provide(folder, queue) { url, error in
                        if error != nil { fallback(folder, queue, reply) }
                        else { reply(url, nil) }
                    }
                }
            }
            return perform(entries, stage)
        }
    }

    @discardableResult
    func receiveFiles(_ urls: [URL]) -> Bool { receiveImports(urls.map(StationImport.file)) }

    static func isWeChatSource(_ url: URL) -> Bool { StationDrop.weChat(url) }

    static func isTransferSource(_ url: URL) -> Bool {
        StationDrop.transfer(url, appHome: appHome)
    }

    func importCopy(_ source: URL) throws -> URL {
        try StationImport.accessing([source]) { try snapshot(source) }
    }

    private func snapshot(_ source: URL) throws -> URL {
        let target = try StationDrop(staging())
        do {
            return try target.snapshot(source)
        } catch {
            target.discardEmptyStage()
            throw error
        }
    }

    private typealias ImportRow = (url: URL, kind: StationItem.Kind)
    private final class Intake {
        let id: UUID
        let started = Date()
        var selection: Set<UUID>
        var order = [String: Int]()
        var weChat = Set<String>()
        var renditions = Set<String>()
        var restored = [String: UUID]()
        var fromWeChat = false
        var observingStage = false
        var waitingOnAddress = Set<Int>()
        var sources = [Int: URL]()
        var waitingRecovery = [Int: URL]()
        var inlineResolved = Set<Int>()
        var promiseFolder: StationDrop?
        lazy var promiseLease = promiseFolder.map(StationDeliveryLease.init)
        var failures = 0
        var duplicate = false
        init(_ id: UUID, _ selection: Set<UUID>) {
            self.id = id
            self.selection = selection
        }
        // A legacy provider can deliver more than one callback. Wait until
        // all readers release the group before dropping an empty directory.
        deinit { promiseFolder?.discardEmptyStage() }
    }
    private var latestIntake: UUID?
    @Published private(set) var receivingCount = 0
    private var awaitingDelivery = Set<Int>() {
        didSet { if receivingCount != awaitingDelivery.count { receivingCount = awaitingDelivery.count } }
    }

    @discardableResult
    func receiveImports(_ entries: [StationImport], batchID: UUID = UUID()) -> Bool {
        let files = entries.compactMap { entry -> URL? in
            switch entry {
            case .file(let url), .fileOrPromise(let url, _): return StationDrop.local(url) ? url : nil
            default: return nil
            }
        }
        return StationImport.accessing(files) { storeImports(entries, batchID: batchID) }
    }

    private func markWeChat(_ source: URL, saved: String, batch: Intake) {
        guard Self.isWeChatSource(source) else { return }
        batch.weChat.insert(saved)
        let path = source.standardizedFileURL.path
        batch.restored[saved] = items.first {
            $0.kind == .file && $0.needsReimport == true && $0.url.standardizedFileURL.path == path
        }?.id
    }

    private func requestDelivery(
        _ request: StationImport.Request, batch: Intake, offset: Int, source: URL? = nil
    ) throws {
        // All providers for this drop must use the same destination. There
        // may be multiple deliveries per request, especially on older apps.
        let target = try batch.promiseFolder ?? StationDrop(staging())
        batch.promiseFolder = target
        awaitingDelivery.insert(offset)
        request(target.folder, promiseQueue) { [weak self] url, error in
            let receipt = error == nil ? target.receipt(url) : nil
            DispatchQueue.main.async {
                guard let self, !batch.inlineResolved.contains(offset) else { return }
                guard let receipt, target.receipt(receipt.url) == receipt else {
                    // Some senders signal failure before finishing the export.
                    // Keep the progress indicator until the stage settles.
                    if batch.observingStage, !(error is StationWeChatReadDenied) { return }
                    if self.latestIntake == batch.id { self.awaitingDelivery.remove(offset) }
                    batch.failures += 1
                    if self.latestIntake == batch.id {
                        self.message = "有 \(batch.failures) 项未收到或文件无效。请先下载完整文件，再拖入或复制后粘贴。"
                        if let denied = error as? StationWeChatReadDenied {
                            self.offerWeChatRetry(denied.source, batch: batch, offset: offset, automatic: denied.automatic, watchStage: denied.watchStage)
                        }
                    }
                    return
                }
                if let source = batch.waitingRecovery[offset] {
                    guard self.latestIntake == batch.id, self.cacheRecovery.finishInline(source) else { return }
                    batch.failures = max(0, batch.failures - 1)
                }
                if self.latestIntake == batch.id { self.awaitingDelivery.remove(offset) }
                let path = receipt.url.standardizedFileURL.path
                guard batch.order[path] == nil else { return }
                batch.order[path] = offset
                if batch.fromWeChat { batch.weChat.insert(path) }
                if let source, source.lastPathComponent == receipt.url.lastPathComponent {
                    self.markWeChat(source, saved: path, batch: batch)
                } else if source.map(Self.isWeChatSource) ?? true,
                          receipt.url.deletingPathExtension().lastPathComponent.hasSuffix("-微信图片副本") {
                    batch.weChat.insert(path)
                    batch.renditions.insert(path)
                }
                self.insert([(receipt.url, .temporary)], into: batch)
            }
        }
    }

    /// Recovered attachments are always independent copies, even when the
    /// selected directory does not have a conventional WeChat path. Keep the
    /// original drop order, group, previous selection and legacy identities.
    private func offerWeChatRetry(_ source: URL, batch: Intake, offset: Int, automatic: Bool = false, watchStage: Bool = false) {
        guard Self.isWeChatSource(source), latestIntake == batch.id else { return }
        batch.waitingRecovery[offset] = source
        batch.sources[offset] = source
        let reveal = cacheRecovery.count == 0
        message = StationCacheRecovery.waiting
        let lease = automatic && watchStage ? batch.promiseLease : nil
        let mode: StationCacheRecovery.Mode = batch.waitingOnAddress.contains(offset) ? .address : .provider
        cacheRecovery.start(source, automatic: automatic, lease: lease, mode: batch.fromWeChat ? mode : .standard) { [weak self] file in
            guard let self, self.latestIntake == batch.id, batch.order[file.standardizedFileURL.path] == nil,
                  let saved = try? self.importCopy(file) else { return false }
            let path = saved.standardizedFileURL.path
            batch.inlineResolved.insert(offset)
            batch.order[path] = offset
            batch.failures = max(0, batch.failures - 1)
            self.markWeChat(source, saved: path, batch: batch)
            self.insert([(saved, .temporary)], into: batch)
            return true
        }
        if reveal { onRecoveryNeeded() }
    }

    #if STATION_VERIFY
    func offerWeChatRetry(_ file: URL) {
        let batch = Intake(UUID(), selected)
        latestIntake = batch.id
        offerWeChatRetry(file, batch: batch, offset: 0)
    }
    #endif

    /// Some drag sources write into the registered paste location but
    /// never send their completion, or choose a new name on export.
    private func observeInline(_ drop: StationInlineDrop, batch: Intake, slots: Set<Int>) {
        drop.observe { [weak self] files, names, expired in
            guard let self, self.latestIntake == batch.id, let stage = batch.promiseFolder else { return false }
            var open = slots.subtracting(batch.order.values)
            for (offset, file) in batch.waitingRecovery where !self.cacheRecovery.isWatching(file) {
                open.remove(offset)
            }
            guard !open.isEmpty else { return false }
            // A skipped item still participates in disambiguation. Its late
            // export must never satisfy another request of the same type.
            let matches = StationInlineDrop.match(slots, sources: batch.sources, names: names)
            var ready = [ImportRow]()
            for receipt in files {
                let url = receipt.url
                guard let offset = matches[url.lastPathComponent], open.contains(offset),
                      batch.order[url.standardizedFileURL.path] == nil, stage.receipt(url) == receipt else { continue }
                if let source = batch.waitingRecovery[offset] {
                    guard self.cacheRecovery.finishInline(source) else { continue }
                    batch.failures = max(0, batch.failures - 1)
                }
                open.remove(offset)
                batch.inlineResolved.insert(offset)
                self.awaitingDelivery.remove(offset)
                let path = url.standardizedFileURL.path
                batch.order[path] = offset
                if batch.fromWeChat { batch.weChat.insert(path) }
                if let source = batch.sources[offset] { self.markWeChat(source, saved: path, batch: batch) }
                ready.append((url, .temporary))
            }
            if !ready.isEmpty { self.insert(ready, into: batch) }
            if expired && !open.isDisjoint(with: self.awaitingDelivery) {
                self.awaitingDelivery.subtract(open)
                self.message = batch.fromWeChat ? "微信尚未交付完整附件，请检查微信中的下载状态。"
                    : "源应用尚未交付完整文件，请检查下载状态。"
            }
            return !open.isEmpty
        }
    }

    private func storeImports(_ entries: [StationImport], batchID: UUID, stage: StationDrop? = nil,
                              inline: StationInlineDrop? = nil, sources: [Int: URL] = [:], weChat: Bool = false) -> Bool {
        let batch = Intake(batchID, selected)
        batch.sources = sources
        batch.fromWeChat = weChat
        batch.observingStage = inline != nil
        batch.promiseFolder = stage
        cacheRecovery.clear()
        latestIntake = batchID
        awaitingDelivery.removeAll()
        var ready = [ImportRow]()
        var seen = Set<String>()
        var outOfSpace = false
        for (offset, entry) in entries.enumerated() {
            do {
                let row: ImportRow
                switch entry {
                case .file(let source), .fileOrPromise(let source, _):
                    guard StationDrop.local(source) else { throw CocoaError(.fileReadNoPermission) }
                    guard seen.insert(source.standardizedFileURL.path).inserted else {
                        batch.duplicate = true
                        continue
                    }
                    do {
                        if Self.isTransferSource(source) {
                            let root = weChat ? cacheConnection.covering(source) : nil
                            let copy = try StationImport.accessing(root.map { [$0.folder] } ?? []) {
                                if let root {
                                    guard root.owns(root.folder), StationWeChatLookup.original(source) != nil else {
                                        throw CocoaError(.fileReadNoPermission)
                                    }
                                }
                                guard source.hasDirectoryPath || StationDrop.canReadRegularFile(source) else {
                                    throw CocoaError(.fileReadNoPermission)
                                }
                                if case .fileOrPromise = entry, !source.hasDirectoryPath, Self.isWeChatSource(source),
                                   !StationImport.completeImageIfNeeded(source) { throw CocoaError(.fileReadCorruptFile) }
                                return try snapshot(source)
                            }
                            row = (copy, .temporary)
                        } else {
                            guard fm.isReadableFile(atPath: source.path) else { throw CocoaError(.fileReadNoPermission) }
                            row = (source, .file)
                        }
                    } catch {
                        // Access may be revoked between inspecting the URL and
                        // copying it. The alternative must be called in-session.
                        if case .fileOrPromise(_, let request) = entry {
                            batch.waitingOnAddress.insert(offset)
                            try requestDelivery(request, batch: batch, offset: offset, source: source)
                            continue
                        }
                        throw error
                    }
                    if row.kind == .temporary {
                        markWeChat(source, saved: row.url.standardizedFileURL.path, batch: batch)
                    }
                case .payload(let data, let name, let ext):
                    row = (try create(data, name: name, ext: ext), .temporary)
                case .promise(let request):
                    try requestDelivery(request, batch: batch, offset: offset, source: batch.sources[offset])
                    continue
                case .unavailable:
                    batch.failures += 1
                    continue
                }
                batch.order[row.url.standardizedFileURL.path] = offset
                ready.append(row)
            } catch {
                batch.failures += 1
                if (error as? CocoaError)?.code == .fileWriteOutOfSpace || (error as? POSIXError)?.code == .ENOSPC {
                    outOfSpace = true
                }
            }
        }
        guard !ready.isEmpty || !awaitingDelivery.isEmpty else {
            message = outOfSpace ? "站内副本空间不足。请清理磁盘空间后重试。"
                : entries.isEmpty ? "源应用没有交付文件或图片。请先下载完整文件，再拖入或复制后粘贴。"
                : "文件不可读或无法保存。请下载完整文件后再拖入，或点「添加文件」选择。"
            return false
        }
        if !ready.isEmpty { insert(ready, into: batch) }
        else { message = "正在接收临时文件…" }
        if !awaitingDelivery.isEmpty {
            if let inline {
                observeInline(inline, batch: batch, slots: awaitingDelivery)
                if weChat { message = "正在接收微信附件，收到后会自动暂存。" }
            }
            // Show a recovery path without discarding a slow valid delivery.
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
                guard let self, self.latestIntake == batchID, !self.awaitingDelivery.isEmpty else { return }
                self.message = weChat ? "仍在等待微信交付，收到后会自动暂存。"
                    : "仍在等待源应用交付文件。可先下载完整文件，再拖入或复制后粘贴。"
            }
        }
        return true
    }

    func staging() throws -> URL { try Self.createStage() }

    private static func createStage() throws -> URL {
        let fm = FileManager.default
        let root = appHome.appendingPathComponent("Station", isDirectory: true)
        let cache = root.appendingPathComponent("Temporary", isDirectory: true)
        let expectedRoot = appHome.resolvingSymlinksInPath().appendingPathComponent("Station")
        guard root.resolvingSymlinksInPath().path == expectedRoot.path else {
            throw CocoaError(.fileWriteNoPermission)
        }
        if !fm.fileExists(atPath: cache.path) {
            try fm.createDirectory(at: cache, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        guard cache.resolvingSymlinksInPath().path == expectedRoot.appendingPathComponent("Temporary").path
        else { throw CocoaError(.fileWriteNoPermission) }
        let parent = try StationDrop(cache)
        let folder = cache.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        guard parent.owns(folder.deletingLastPathComponent()) else { throw CocoaError(.fileWriteNoPermission) }
        return folder
    }

    func create(_ data: Data, name: String, ext: String) throws -> URL {
        let time = DateFormatter()
        time.dateFormat = "yyyyMMdd-HHmmss"
        let target = try StationDrop(staging())
        let file = target.folder.appendingPathComponent("\(name)-\(time.string(from: Date())).\(ext)")
        defer { target.discardEmptyStage() }
        guard !data.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        guard target.owns(file.deletingLastPathComponent()) else { throw CocoaError(.fileWriteNoPermission) }
        try data.write(to: file, options: .withoutOverwriting)
        guard let saved = target.accepted(file) else { throw CocoaError(.fileWriteNoPermission) }
        return saved
    }

    func results(_ urls: [URL]) { add(urls, kind: .result) }

    private static func makeBookmark(_ url: URL) -> Data? {
        #if STATION_VERIFY
            // Local fixtures never need transferable security extensions.
            return try? url.bookmarkData(options: .withoutImplicitSecurityScope)
        #else
            return try? url.bookmarkData()
        #endif
    }

    func add(_ urls: [URL], kind: StationItem.Kind, batchID: UUID = UUID()) {
        if kind == .file {
            receiveImports(urls.map(StationImport.file), batchID: batchID)
            return
        }
        let batch = Intake(batchID, selected)
        cacheRecovery.clear()
        awaitingDelivery.removeAll()
        latestIntake = batchID
        insert(urls.map { ($0, kind) }, into: batch)
    }

    private func insert(_ rows: [ImportRow], into batch: Intake) {
        let batchID = batch.id
        var current = items
        var picks = Set<UUID>()
        var duplicate = batch.duplicate
        var big = false
        var invalid = batch.failures
        var known = Dictionary(
            current.map { ($0.url.standardizedFileURL.path, $0.id) }, uniquingKeysWith: { a, _ in a })
        var incoming = [StationItem]()
        for (url, kind) in rows where url.isFileURL {
            let direct = StationTrashTarget.direct(url)
            let url = url.standardizedFileURL
            if let id = known[url.path] {
                duplicate = true
                picks.insert(id)
                if !direct {
                    if let i = current.firstIndex(where: { $0.id == id }) { current[i].indirect = true }
                    if let i = incoming.firstIndex(where: { $0.id == id }) { incoming[i].indirect = true }
                }
                continue
            }
            var item = StationItem(url: url, kind: kind, added: batch.started, batchID: batchID)
            if batch.weChat.contains(url.path) { item.originApp = "微信" }
            if batch.renditions.contains(url.path) { item.imageRendition = true }
            if !direct { item.indirect = true }
            item.updateStats()
            guard !item.missing else {
                invalid += 1
                continue
            }
            if kind == .temporary {
                // Only retire a denied legacy reference after a verified
                // snapshot. Never carry its URL, bookmark or inode forward.
                if let id = batch.restored[url.path], !item.directory, item.bytes > 0,
                    let i = current.firstIndex(where: { $0.id == id && $0.kind == .file && $0.needsReimport == true })
                {
                    let old = current.remove(at: i)
                    item.id = old.id
                    item.favorite = old.favorite
                    item.pinned = old.pinned
                }
                if !item.protected && defaultMinutes > 0 {
                    item.expires = Date().addingTimeInterval(Double(defaultMinutes) * 60)
                }
            } else if direct {
                item.bookmark = Self.makeBookmark(url)
            }
            big = big || item.bytes > 1_000_000_000
            picks.insert(item.id)
            known[url.path] = item.id
            incoming.append(item)
        }
        // Re-dropping an existing path reuses its ID, ownership, and
        // protection metadata while moving the reference to the new batch.
        if duplicate {
            for var row in current where picks.contains(row.id) {
                row.inHistory = nil
                row.batchID = batchID
                row.added = batch.started
                row.updateStats()
                incoming.append(row)
            }
            current.removeAll { picks.contains($0.id) }
        }
        // Older callbacks must not take over the latest selection or split
        // another drop. Keep already delivered members in drag order.
        let active = latestIntake == batchID && selected == batch.selection
        let offset = current.firstIndex { $0.batchID == batchID }
            ?? (active ? 0 : current.firstIndex { $0.added < batch.started } ?? current.count)
        let earlier = current.filter { $0.batchID == batchID }
        if !earlier.isEmpty {
            // One legacy promise can fulfill several files at the same
            // offset. Preserve callback order for equal sort keys.
            incoming.insert(contentsOf: earlier, at: 0)
            current.removeAll { $0.batchID == batchID }
            picks.formUnion(earlier.filter { $0.inHistory != true }.map(\.id))
        }
        let order = batch.order.isEmpty
            ? Dictionary(rows.enumerated().map { ($0.element.url.standardizedFileURL.path, $0.offset) },
                         uniquingKeysWith: min) : batch.order
        incoming.sort { (order[$0.url.path] ?? .max) < (order[$1.url.path] ?? .max) }
        current.insert(contentsOf: incoming, at: offset)
        items = current
        guard active else {
            persist()
            return
        }
        selectionAnchor = nil
        batch.selection = picks
        selected = picks
        if !picks.isEmpty { floating.receivedFiles() }
        message =
            "已收 \(incoming.count) 项" + (duplicate ? " · 重复引用已合并" : "") + (invalid > 0 ? " · \(invalid) 项不可访问" : "")
        if invalid > 0, cacheRecovery.requested == nil { message += "，请重新拖入或点「添加文件」。" }
        if !batch.renditions.isEmpty { message += " · 微信图片副本可能经过压缩" }
        if !awaitingDelivery.isEmpty { message += " · 等待源应用交付" }
        if let capacity, capacity < 2_000_000_000 { message += " · 磁盘可用空间不足 2 GB" }
        persist()
        if !picks.isEmpty && rows.contains(where: { $0.kind != .result }) {
            onReceive(picks.count, duplicate ? "重复" : (picks.count > 10 ? "大量" : big ? "超大" : "收到"))
        }
    }

    func update(_ ids: Set<UUID>, _ change: (inout StationItem) -> Void) {
        var new = items
        for i in new.indices where ids.contains(new[i].id) { change(&new[i]) }
        if new != items {
            items = new
            persist()
        }
    }

    private func ids(_ urls: [URL]) -> Set<UUID> {
        let paths = Set(urls.map { $0.standardizedFileURL.path })
        return Set(items.filter { paths.contains($0.url.standardizedFileURL.path) }.map(\.id))
    }
    /// The floating badge and drawer publish the same file-URL payload.
    func dragItems(_ urls: [URL], frame: NSRect, icon: (URL) -> NSImage = { NSWorkspace.shared.icon(forFile: $0.path) })
        -> [NSDraggingItem]
    {
        let ready = StationDrop.dragURLs(urls).filter { fm.isReadableFile(atPath: $0.path) }
        guard !ready.isEmpty, ready.count == urls.count else {
            message = "有文件不可读，未拖出。请刷新或从源应用重新拖入。"
            return []
        }
        update(ids(ready)) { item in
            guard item.kind == .temporary, item.holdReason == nil else { return }
            item.holdReason = Self.dragHold
            item.expires = nil
        }
        // AppKit draws a short stack. Avoid icon lookups for hundreds of
        // covered entries, but keep one genuine NSURL writer per item.
        let images = ready.prefix(6).map(icon)
        return ready.enumerated().map { index, url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            item.setDraggingFrame(
                frame.offsetBy(dx: CGFloat(min(index, 5)) * 4, dy: 0), contents: images[min(index, 5)])
            return item
        }
    }

    func dragEnded(_ op: NSDragOperation, count: Int) {
        message = op == .copy
            ? "已拖出 \(count) 项，站内仍保留。"
            : "已取消或目标未接收。也可复制文件，在目标窗口按 ⌘V。"
    }

    func exportDrag(
        _ urls: [URL], frame: NSRect, icon: (URL) -> NSImage = { NSWorkspace.shared.icon(forFile: $0.path) }
    ) -> StationExport? {
        let token = UUID()
        exportID = token
        let paths = Set(urls.map(\.path))
        let expiry = items.lazy.filter { paths.contains($0.url.path) }.compactMap(\.expires).min()
        let entries = dragItems(urls, frame: frame, icon: icon)
        guard !entries.isEmpty else { exportID = nil; return nil }
        let rows = items.filter { paths.contains($0.url.path) }
        let targets = rows.compactMap { eligible($0) ? StationTrashTarget($0, cache: cache) : nil }
        let safe = targets.count == urls.count && rows.count == urls.count
            && Set(targets.map { $0.item.url.path }) == paths && paths.count == urls.count
            && Set(targets.map { [$0.disk, $0.inode] }).count == urls.count
            && (expiry ?? .distantFuture) > Date()
        let count = entries.count
        return StationExport(entries, trashable: safe) { [weak self] op in
            guard let self, self.exportID == token else { return }
            guard op == .delete, safe else {
                self.exportID = nil
                self.dragEnded(op, count: count)
                return
            }
            // AppKit's session must unwind before entering NSAlert's modal loop.
            #if STATION_VERIFY
                self.moveToTrash(targets, token: token, expiry: expiry)
            #else
                DispatchQueue.main.async { [weak self] in self?.moveToTrash(targets, token: token, expiry: expiry) }
            #endif
        }
    }

    // A sheet can re-enter the run loop. Do not start another removal or
    // expire a selected copy while the user is deciding what to do.
    private var trashInProgress = false

    private func eligible(_ item: StationItem, fromStation: Bool = false) -> Bool {
        guard !busy, !item.unavailable, !item.pinned, !item.favorite else { return false }
        if let reason = item.holdReason {
            // A completed drag retains its existing Dock behavior. A past
            // use or share may be released only by the in-station dialog.
            guard item.kind == .temporary, reason == Self.dragHold || reason == Self.copyHold ||
                (fromStation && ["使用中 · 暂停清理", "分享待确认", "分享未确认 · 已保留"].contains(reason))
            else { return false }
        }
        if !pending.isEmpty || preview != nil || !senders.isEmpty {
            // An in-flight directory can still need every file under it.
            // Compare resolved paths as well as the URLs shown by the shelf.
            let path = item.url.resolvingSymlinksInPath().path.lowercased()
            func overlaps(_ url: URL) -> Bool {
                let other = url.resolvingSymlinksInPath().path.lowercased()
                return path == other || path.hasPrefix(other + "/") || (item.directory && other.hasPrefix(path + "/"))
            }
            if pending.contains(where: overlaps) || preview.map(overlaps) == true
                || senders.values.contains(where: { $0.files.contains(where: overlaps) }) { return false }
        }
        if item.directory {
            // A directory drop must not silently carry another shelf entry
            // or an active transfer, even if its reference was removed.
            let prefix = item.url.path.lowercased() + "/"
            let location = item.url.resolvingSymlinksInPath().path.lowercased() + "/"
            func contains(_ url: URL) -> Bool {
                url.path.lowercased().hasPrefix(prefix)
                    || url.resolvingSymlinksInPath().path.lowercased().hasPrefix(location)
            }
            if items.contains(where: { $0.id != item.id && contains($0.url) }) { return false }
        }
        return true
    }

    // Check the directory entry itself. A broken symlink or a permission
    // error does not prove that a station-owned copy has disappeared.
    private func absent(_ item: StationItem) -> Bool {
        var info = stat()
        guard lstat(item.url.path, &info) != 0 else { return false }
        return errno == ENOENT || errno == ENOTDIR
    }

    func canRemoveReference(_ item: StationItem) -> Bool {
        if item.kind == .temporary { return absent(item) }
        return !sending(item.url) || absent(item)
    }

    private var removalAvailable: Bool {
        guard !trashInProgress else { return false }
        if exportID != nil {
            message = "请先结束当前拖动。"
            return false
        }
        return true
    }

    /// Resolve just the visible IDs supplied by the caller. An unavailable
    /// record never turns into authority to move a replacement at its path.
    func trashItems(_ ids: Set<UUID>) {
        guard removalAvailable else { return }
        let rows = items.filter { ids.contains($0.id) }
        guard !rows.isEmpty, rows.count == ids.count else {
            message = "所选记录已变化，请重新选择。"
            return
        }
        var targets = [StationTrashTarget](), missing = [StationItem]()
        for item in rows {
            if absent(item) {
                missing.append(item)
                continue
            }
            guard eligible(item, fromStation: true) else {
                if item.pinned || item.favorite {
                    message = "请先取消所选文件的固定和收藏，未移入废纸篓。"
                } else if item.missing {
                    message = "失效路径上已出现文件，请刷新后核对。"
                } else {
                    message = "所选文件正在使用、受保护或包含其他站内文件。未移入废纸篓。"
                }
                return
            }
            guard let target = StationTrashTarget(item, cache: cache) else {
                message = "文件已变动、路径受保护或是链接，未移入废纸篓。可以保留磁盘文件，只整理站内记录。"
                return
            }
            targets.append(target)
        }
        if targets.isEmpty {
            removeReferences(ids)
            return
        }
        let token = UUID()
        exportID = token
        moveToTrash(targets, token: token, fromStation: true, missing: missing)
    }

    private func approve(_ rows: [StationItem], fromStation: Bool, missing: [StationItem]) -> Bool {
        let originals = rows.filter { $0.kind == .file }.count
        let results = rows.filter { $0.kind == .result }.count
        let directories = rows.filter(\.directory).count
        let held = rows.contains { $0.holdReason == Self.copyHold || (fromStation && $0.holdReason != nil) }
        guard originals > 0 || results > 0 || directories > 0 || held else { return true }
        #if STATION_VERIFY
            return approveTrash(rows + missing)
        #else
            var title = "将 \(rows.count) 项移入废纸篓？"
            if originals > 0 { title += "\n这会移走磁盘上的 \(originals) 个原件。" }
            if results > 0 { title += "\n这会移走磁盘上的 \(results) 个处理结果。" }
            if directories > 0 { title += "\n包括 \(directories) 个文件夹及其全部内容。" }
            if held { title += "\n请先确认暂时保留的副本已不再需要，其他应用可能仍在使用。" }
            if !missing.isEmpty { title += "\n另有 \(missing.count) 条失效记录，仅从中转站移除。" }
            let paths = rows.map { item in
                let kind = item.kind == .file ? "原件" : item.kind.rawValue
                return "【" + kind + (item.directory ? " · 文件夹" : "") + "】" + item.url.path.debugDescription
            } + missing.map { "【仅移除失效记录】" + $0.url.path.debugDescription }
            return confirm(title, paths.joined(separator: "\n"), button: "移入废纸篓")
        #endif
    }

    // A directory listing is independent of the shelf. If a listing refers to
    // an indexed file, honor its full protection state and remove that exact
    // reference on success. Never silently add a file just to operate on it.
    func diskRow(_ entry: StationItem) -> StationItem? {
        guard entry.kind == .file, !entry.unavailable, entry.inode != nil, entry.volume != nil,
            !StationDrop.weChat(entry.url) else { return nil }
        #if !STATION_VERIFY
        let home = appHome.resolvingSymlinksInPath().path.lowercased()
        let source = entry.url.resolvingSymlinksInPath().path.lowercased()
        if source.hasPrefix(home + "/") && !source.hasPrefix(home + "/转换结果/") { return nil }
        #endif
        let matches = items.filter {
            StationTrashTarget.native($0.url.path) == StationTrashTarget.native(entry.url.path) ||
                ($0.inode == entry.inode && $0.volume == entry.volume)
        }
        if matches.isEmpty { return entry }
        guard matches.count == 1, let row = matches.first, !row.unavailable, row.kind != .temporary,
            StationTrashTarget.native(row.url.path) == StationTrashTarget.native(entry.url.path),
            row.inode == entry.inode, row.volume == entry.volume,
            row.bytes == entry.bytes, row.modified == entry.modified else { return nil }
        return row
    }

    func canRelocate(_ entry: StationItem) -> Bool {
        guard removalAvailable, let row = diskRow(entry), eligible(row), row.holdReason == nil else { return false }
        return StationTrashTarget(row, cache: cache) != nil
    }

    func relocated(_ entry: StationItem, to target: URL) {
        let affected = Set(items.filter { StationTrashTarget.native($0.url.path) == StationTrashTarget.native(entry.url.path) && $0.inode == entry.inode
            && $0.volume == entry.volume && $0.kind != .temporary }.map(\.id))
        if !affected.isEmpty {
            update(affected) { row in
                row.url = target.standardizedFileURL
                row.bookmark = Self.makeBookmark(target)
                row.updateStats()
            }
        }
    }

    func trashDiskRows(_ entries: [StationItem]) {
        guard removalAvailable, !entries.isEmpty else { return }
        let rows = entries.compactMap(diskRow)
        let targets = rows.compactMap { StationTrashTarget($0, cache: cache) }
        guard entries.count == targets.count, rows.allSatisfy({ eligible($0) }) else {
            message = "文件已变化、受保护或正在使用，请刷新后核对。"
            return
        }
        let unmatched = Set(rows.map(\.id)).subtracting(items.map(\.id))
        let token = UUID()
        exportID = token
        moveToTrash(targets, token: token, unlisted: unmatched)
    }

    private func moveToTrash(
        _ batch: [StationTrashTarget], token: UUID, expiry: Date? = nil,
        fromStation: Bool = false, missing: [StationItem] = [], unlisted: Set<UUID> = []
    ) {
        guard exportID == token, !trashInProgress else { return }
        trashInProgress = true
        let initialSelection = selected
        let sourceIDs = Set(batch.map { $0.item.id })
        let identities = Set(batch.map { [$0.disk, $0.inode] })
        var moved = Set<UUID>(), failure: String?
        defer {
            trashInProgress = false
            if exportID == token {
                exportID = nil
                onReceive(moved.count, "废纸篓")
            }
        }
        func valid(_ target: StationTrashTarget) -> Bool {
            exportID == token && (expiry ?? .distantFuture) > Date()
                && (unlisted.contains(target.item.id) ? diskRow(target.item) == target.item : items.contains(target.item))
                && eligible(target.item, fromStation: fromStation)
                && target.unchanged(cache: cache)
        }
        func current() -> Bool {
            // Bookmarks can converge on a single object after a move. A
            // second, unselected reference must not be removed implicitly.
            let duplicate = items.contains { item in
                guard !sourceIDs.contains(item.id), !item.missing,
                    let disk = item.volume, let inode = item.inode else { return false }
                return identities.contains([disk, inode])
            }
            return !duplicate && (!fromStation || initialSelection == selected)
                && missing.allSatisfy { items.contains($0) && absent($0) }
                && batch.allSatisfy(valid)
        }
        trashNotice = "文件或保管状态已变，未移入废纸篓。请刷新后再试。"
        guard !batch.isEmpty, identities.count == batch.count, current()
        else { message = trashNotice; return }
        guard approve(batch.map(\.item), fromStation: fromStation, missing: missing) else {
            trashNotice = "已取消，所有文件和选择均保留。"
            message = trashNotice
            return
        }
        // Confirmations may re-enter the main run loop. Re-check the entire
        // batch before touching any file, then each path directly before use.
        guard current() else { message = trashNotice; return }
        for target in batch {
            guard valid(target) else { failure = "部分项目状态已变。"; break }
            do {
                try discard(target.item.url)
                moved.insert(target.item.id)
            } catch {
                if failure == nil { failure = target.item.shown + " · " + error.localizedDescription }
            }
        }
        let references = Set(missing.filter { items.contains($0) && absent($0) }.map(\.id))
        let kept = batch.count + missing.count - moved.count - references.count
        trashNotice = "已移入废纸篓 \(moved.count) 项。"
        if !references.isEmpty { trashNotice += "已移除 \(references.count) 条失效记录。" }
        if kept > 0 { trashNotice += "保留 \(kept) 项。" }
        message = trashNotice + (failure ?? "")
        guard !moved.isEmpty || !references.isEmpty else { return }
        let discarded = batch.map(\.item).filter { moved.contains($0.id) }
        forget(moved.subtracting(unlisted), references: references, discarded: discarded)
    }

    func hold(_ urls: [URL]) { protect(urls, "使用中 · 暂停清理") }
    private func protect(_ urls: [URL], _ reason: String) {
        update(ids(urls)) { item in
            if item.kind == .temporary {
                item.holdReason = reason
                item.expires = nil
            }
        }
    }
    private func sending(_ file: URL) -> Bool {
        senders.values.contains { sender in
            sender.files.contains { $0.standardizedFileURL.path == file.standardizedFileURL.path }
        }
    }
    func setRetention(_ ids: Set<UUID>, minutes: Int) {
        guard !busy else {
            message = "等待任务结束后再调整保管时间。"
            return
        }
        update(ids) { item in
            guard item.kind == .temporary, !sending(item.url), item.url != preview else { return }
            item.holdReason = nil
            item.expires = minutes > 0 ? Date().addingTimeInterval(Double(min(525600, minutes)) * 60) : nil
        }
    }
    func route(_ urls: [URL], _ section: Int) {
        hold(urls)
        onRoute(urls, section)
    }

    /// Cleanup is opt-in and fails closed. Never recurse into a folder delivered
    /// by a third-party app. Refuse substitutions, symlinks and edited copies.
    func canClean(_ item: StationItem) -> Bool {
        item.kind == .temporary && !item.protected && !item.directory
            && eligible(item) && StationTrashTarget(item, cache: cache) != nil
    }
    func sweep(now: Date = Date()) {
        guard !busy, !trashInProgress, exportID == nil else { return }
        let expired = items.filter { $0.expires.map { $0 <= now } == true && canClean($0) }
        if !expired.isEmpty { clean(expired, automatic: true) }
        if let item = items.first(where: {
            !$0.unavailable && !$0.protected && now.timeIntervalSince($0.added) >= 3600 && !warned.contains($0.id)
        }) {
            warned.formUnion(items.filter { now.timeIntervalSince($0.added) >= 3600 }.map(\.id))
            onReceive(1, "久放")
            warned.insert(item.id)
        }
    }
    #if STATION_VERIFY
        func verifyReceipt(_ files: [URL], result: [URL]?) {
            let session = StationShare(files: files, owner: self)
            senders[session.id] = session
            protect(files, "分享待确认")
            if let result { session.received(result) } else { finished(session, success: false, reason: "模拟分享取消") }
        }
    #endif
    // Keep the station undo stack separate from Finder's Trash. Compute
    // restoration offsets after subtracting successful physical moves.
    private func forget(
        _ moved: Set<UUID>, references: Set<UUID> = [], discarded: [StationItem] = []
    ) {
        if !references.isEmpty {
            removed = items.filter { !moved.contains($0.id) }.enumerated().filter { references.contains($0.element.id) }
            // No pending action may outlive a missing record and attach
            // itself to a different file later placed at that path.
            let stale = Set(removed.map(\.element).filter(absent).map { $0.url.standardizedFileURL.path })
            if !stale.isEmpty {
                pending.removeAll { stale.contains($0.standardizedFileURL.path) }
                if let preview, stale.contains(preview.standardizedFileURL.path) { self.preview = nil }
            }
            archived = []
            undoTitle = "撤销移除"
        } else if !discarded.isEmpty {
            removed.removeAll { record in
                let path = record.element.url.standardizedFileURL.path
                return discarded.contains { item in
                    let base = item.url.standardizedFileURL.path
                    return path == base || (item.directory && path.hasPrefix(base + "/"))
                }
            }
            archived.subtract(moved)
            if archived.isEmpty && removed.isEmpty { undoTitle = "" }
        }
        let gone = moved.union(references)
        items.removeAll { gone.contains($0.id) }
        selected.subtract(gone)
        warned.subtract(gone)
        if let anchor = selectionAnchor, gone.contains(anchor) { selectionAnchor = nil }
        persist()
    }
    func removeReferences(_ ids: Set<UUID>) {
        guard removalAvailable else { return }
        let removable = Set(items.filter { ids.contains($0.id) && canRemoveReference($0) }.map(\.id))
        guard !removable.isEmpty else {
            message = "临时副本和分享中的文件已保留。"
            return
        }
        message = "移除 \(removable.count) 条引用，磁盘原件保持不变。"
        if ids.count > removable.count { message += "保留 \(ids.count - removable.count) 项。" }
        forget([], references: removable)
        onReceive(removable.count, "取走")
    }

    func moveToHistory(_ ids: Set<UUID>) {
        let active = Set(items.filter { ids.contains($0.id) && $0.inHistory != true }.map(\.id))
        guard !active.isEmpty else { return }
        removed = []
        archived = active
        undoTitle = "撤销收起"
        update(active) { $0.inHistory = true }
        selected.subtract(active)
        message = "\(active.count) 项已移入历史，保管期限沿用原设置。"
    }

    func reactivate(_ ids: Set<UUID>) {
        update(ids) { $0.inHistory = nil }
        selected = ids.intersection(items.map(\.id))
        archived.subtract(ids)
        if archived.isEmpty && removed.isEmpty { undoTitle = "" }
        message = "已恢复 \(selected.count) 项。"
    }

    func undoRemoval() {
        guard removalAvailable else { return }
        defer {
            removed = []
            archived = []
            undoTitle = ""
        }
        if !archived.isEmpty {
            reactivate(archived)
            return
        }
        var restored = items
        var seen = Set(items.map { $0.url.standardizedFileURL.path })
        var identifiers = Set(items.map(\.id))
        var picks = Set<UUID>()
        for (offset, var item) in removed {
            guard identifiers.insert(item.id).inserted, seen.insert(item.url.standardizedFileURL.path).inserted
            else { continue }
            item.updateStats()
            restored.insert(item, at: min(offset, restored.count))
            picks.insert(item.id)
        }
        selected = picks
        items = restored
        message = "已恢复 \(picks.count) 条引用，重复项已跳过。"
        persist()
    }

    func clean(_ requested: [StationItem], automatic: Bool = false) {
        guard removalAvailable else { return }
        let ids = Set(requested.map(\.id))
        let files = items.filter { ids.contains($0.id) && canClean($0) }
        guard !files.isEmpty else {
            message = "没有可安全清理的临时副本。"
            return
        }
        if !automatic {
            let list = files.map { $0.url.path }.joined(separator: "\n")
            guard confirm("清理 \(files.count) 份临时副本？", list, button: "移入废纸篓") else { return }
        }
        var removed = Set<UUID>()
        var failure = ""
        for item in files {
            guard let live = items.first(where: { $0.id == item.id }), live == item, canClean(live) else { continue }
            do {
                try discard(item.url)
                removed.insert(item.id)
                // rmdir is deliberately non-recursive and fails on non-empty folders.
                _ = rmdir(item.url.deletingLastPathComponent().path)
            } catch { failure = " · " + error.localizedDescription }
        }
        message = "已清理 \(removed.count) 份临时副本" + failure
        forget(removed, discarded: files.filter { removed.contains($0.id) })
        if !automatic && !removed.isEmpty { onReceive(removed.count, "取走") }
    }

    private func confirm(_ title: String, _ detail: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = "请检查以下路径。你可以从废纸篓找回文件。"
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 125))
        scroll.hasVerticalScroller = true
        let text = NSTextView(frame: scroll.bounds)
        text.isEditable = false
        text.string = detail
        text.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        text.isVerticallyResizable = true
        text.textContainer?.widthTracksTextView = true
        scroll.documentView = text
        alert.accessoryView = scroll
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: button).hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }
    func trashOriginal(_ item: StationItem) {
        guard item.kind == .file, items.contains(item) else {
            message = "文件受保护或路径已变，未移入废纸篓。"
            return
        }
        trashItems([item.id])
    }

    @discardableResult
    func copy(_ urls: [URL], paths: Bool = false, picture: Bool = false, to board: NSPasteboard = .general) -> Bool {
        guard !urls.isEmpty, urls.allSatisfy({ $0.isFileURL && fm.isReadableFile(atPath: $0.path) }) else {
            message = "文件不可读，请先刷新，或从原应用重新拖入。"
            return false
        }
        var written = false
        if picture {
            guard let file = urls.first, let image = NSImage(contentsOf: file) else {
                message = "无法作为图片复制。"
                return false
            }
            board.clearContents()
            written = board.writeObjects([image])
        } else if paths {
            board.clearContents()
            written = board.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
        } else {
            board.clearContents()
            written = board.writeObjects(urls as [NSURL])
        }
        if written && !picture {
            update(ids(urls)) { item in
                guard item.kind == .temporary, item.holdReason == nil || item.holdReason == Self.dragHold else { return }
                item.holdReason = Self.copyHold
                item.expires = nil
            }
        }
        message = written ? "已复制。需要转发时请在目标应用粘贴并确认。" : "剪贴板写入失败。"
        return written
    }
    func saveCopies(_ urls: [URL], rename: Bool = false) {
        guard !saving, !urls.isEmpty else { return }
        var destinations = [(URL, URL)]()
        if rename, let first = urls.first, urls.count == 1 {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = first.lastPathComponent
            panel.prompt = "保存新副本"
            panel.message = "选择新的名称或位置。已存在的文件不会被覆盖。"
            guard panel.runModal() == .OK, let destination = panel.url else { return }
            guard !fm.fileExists(atPath: destination.path) else {
                message = "该名称已被占用，请选择其他名称。"
                return
            }
            destinations.append((first, destination))
        } else {
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.prompt = "将副本保存至此"
            guard panel.runModal() == .OK, let directory = panel.url else { return }
            var reserved = Set<String>()
            for file in urls {
                let original = directory.appendingPathComponent(file.lastPathComponent)
                var destination = original
                var number = 2
                while reserved.contains(destination.path.lowercased()) || fm.fileExists(atPath: destination.path) {
                    destination = directory.appendingPathComponent(
                        original.deletingPathExtension().lastPathComponent + " \(number)")
                    if !original.pathExtension.isEmpty { destination.appendPathExtension(original.pathExtension) }
                    number += 1
                }
                reserved.insert(destination.path.lowercased())
                destinations.append((file, destination))
            }
        }
        for (input, output) in destinations {
            if output.resolvingSymlinksInPath().path.hasPrefix(input.resolvingSymlinksInPath().path + "/") {
                message = "无法将文件夹保存到它的子目录。"
                return
            }
        }
        saving = true
        message = "正在保存 \(destinations.count) 个副本…"
        let jobs = destinations
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var errors = [String]()
            for (input, output) in jobs {
                do { try FileManager.default.copyItem(at: input, to: output) } catch {
                    errors.append("\(input.lastPathComponent) · \(error.localizedDescription)")
                }
            }
            let summary = "成功保存 \(jobs.count - errors.count) 个副本。" + errors.joined(separator: "  ")
            DispatchQueue.main.async {
                self?.saving = false
                self?.message = summary
            }
        }
    }

    func share(_ urls: [URL]) { share(urls, service: "系统分享") }
    func share(_ urls: [URL], service: String, anchor explicit: NSView? = nil) {
        guard !urls.isEmpty, urls.allSatisfy({ fm.fileExists(atPath: $0.path) }) else {
            message = "部分文件不可用，已保留全部记录。"
            return
        }
        // Only this explicit command opens the chosen messaging app. No file
        // paths, recipients, key events or chat contents are sent to it.
        if Self.messagingApps[service] != nil {
            guard let app = Self.application(for: service) else {
                message = "未找到该应用，请使用系统分享或拖出副本。"
                return
            }
            guard copy(urls) else { return }
            message = "已复制文件。请在目标输入框按 ⌘V，确认后再发送。"
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) {
                [weak self] _, error in
                guard let error else { return }
                DispatchQueue.main.async { self?.message = "文件已复制，应用打开失败。\(error.localizedDescription)" }
            }
            return
        }
        let session = StationShare(files: urls, owner: self)
        guard
            let anchor = explicit
                ?? (NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeKey }))?
                .contentView
        else {
            message = "请在文件站窗口内打开分享菜单。"
            return
        }
        protect(urls, "分享待确认")
        senders[session.id] = session
        message = "请在分享面板中选择收件人、检查内容并确认。"
        session.start(anchor: anchor, service: service)
    }
    fileprivate func finished(_ session: StationShare, success: Bool, reason: String) {
        guard senders.removeValue(forKey: session.id) != nil else { return }
        message = reason
        if success {
            pending = session.files
            onReceive(session.files.count, "分享完成")
        } else {
            protect(session.files, "分享未确认 · 已保留")
        }
    }
    func confirmShared(_ files: [URL]) {
        guard !files.isEmpty else { return }
        let paths = Set(files.map { $0.standardizedFileURL.path })
        let matching = senders.values.filter { session in
            session.files.contains { paths.contains($0.standardizedFileURL.path) }
        }
        guard
            matching.allSatisfy({ session in
                session.current != nil && session.files.allSatisfy { paths.contains($0.standardizedFileURL.path) }
            })
        else {
            message = "请先关闭分享面板，并核对同批分享的全部文件。"
            return
        }
        for session in matching { senders.removeValue(forKey: session.id) }
        pending = files
        onReceive(files.count, "分享完成")
    }
    func resolveShare(_ action: String) {
        let files = pending
        pending = []
        let selected = ids(files)
        switch action {
        case "保留":
            update(selected) {
                if $0.kind == .temporary {
                    $0.expires = nil
                    $0.holdReason = nil
                }
            }
            message = "文件已保留，临时副本改为手动清理。"
        case "保存": saveCopies(files)
        case "清理":
            setRetention(selected, minutes: 0)
            clean(items.filter { selected.contains($0.id) })
        case "废纸篓":
            if selected.count == 1, let first = items.first(where: { selected.contains($0.id) }) {
                trashOriginal(first)
            }
        default: message = "已保留文件，稍后可在文件站确认。"
        }
    }
}

/// One retained object per picker. Only an explicit service callback can
/// report success. A dismissed picker, missing extension or copied file never
/// initiates cleanup.
private final class StationShare: NSObject, NSSharingServicePickerDelegate, NSSharingServiceDelegate {
    let id = UUID()
    let files: [URL]
    weak var owner: Station?
    var picker: NSSharingServicePicker?
    var current: NSSharingService?
    init(files: [URL], owner: Station) {
        self.files = files
        self.owner = owner
    }
    func start(anchor: NSView, service: String) {
        let names: [String: NSSharingService.Name] = [
            "AirDrop": .sendViaAirDrop, "邮件": .composeEmail, "信息": .composeMessage,
        ]
        if let name = names[service], let selected = NSSharingService(named: name),
            selected.canPerform(withItems: files)
        {
            current = selected
            selected.delegate = self
            selected.perform(withItems: files)
            return
        }
        let picker = NSSharingServicePicker(items: files)
        self.picker = picker
        picker.delegate = self
        let rect = NSRect(x: anchor.bounds.midX, y: anchor.bounds.midY, width: 1, height: 1)
        picker.show(relativeTo: rect, of: anchor, preferredEdge: .minY)
    }
    func sharingServicePicker(
        _ sharingServicePicker: NSSharingServicePicker, delegateFor sharingService: NSSharingService
    ) -> NSSharingServiceDelegate? { self }
    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        current = service
        if service == nil { owner?.finished(self, success: false, reason: "分享已取消或结果未知，已保留所有文件。") }
    }
    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        owner?.finished(self, success: false, reason: "分享未完成，已保留所有文件。\(error.localizedDescription)")
    }
    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        received(items)
    }
    func received(_ items: [Any]) {
        let complete =
            (items as? [URL]).map {
                $0.count == files.count && Set($0.map(\.standardizedFileURL)) == Set(files.map(\.standardizedFileURL))
            } ?? false
        owner?.finished(self, success: complete, reason: complete ? "分享服务已返回完成，请核对接收情况。" : "无法确认所有文件均已送达，已保留。")
    }
}
