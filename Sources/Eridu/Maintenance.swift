import AVFoundation
import AppKit
import CryptoKit
import ImageIO
import SwiftUI

private typealias RepairState<T> = SwiftUI.State<T>
private struct ArchiveProblem: LocalizedError {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct CompanionSnapshot: Codable {
    var version = 1
    var date = Date()
    var room: RoomSettings
    var voices: Data
    var book: StudyNotebook
    var recipes: [FlowRecipe]
    var history: [FlowRun]
    var references: [StationItem]
    var retention: Int
    var service: String

    static func current(references: Bool) throws -> CompanionSnapshot {
        let shelf = Station.shared
        let book = Study.shared.snapshot()
        let refs =
            references
            ? shelf.items.filter { $0.kind != .temporary && $0.url.isFileURL && ($0.url.host ?? "").isEmpty }
                .map {
                    StationItem(
                        id: $0.id, url: $0.url, kind: $0.kind, added: $0.added, pinned: $0.pinned, favorite: $0.favorite
                    )
                } : []
        let runs = FlowHub.shared.records.prefix(100).map {
            FlowRun(id: $0.id, date: $0.date, title: $0.title, status: $0.status, results: [], details: [])
        }
        return try CompanionSnapshot(
            room: Room.shared.prefs, voices: Voice.shared.snapshot(), book: book,
            recipes: FlowHub.shared.settings.recipes, history: Array(runs),
            references: refs, retention: shelf.defaultMinutes, service: shelf.favoriteService)
    }

    mutating func prepare() throws {
        guard version == 1, room.schema == 1, room.order.count <= 500,
            room.order.allSatisfy(validLeaf), room.options.count <= 500,
            room.options.keys.allSatisfy(validLeaf), room.hotModifiers.allSatisfy({ (0...65535).contains($0) }),
            room.hotLetters.allSatisfy({ $0.count == 1 }), (1...5000).contains(room.rotate),
            (1...240).contains(room.fps)
        else { throw ArchiveProblem("备份版本、角色名或快捷键参数无效。") }
        guard
            room.options.values.allSatisfy({ p in
                p.lastPosition.allSatisfy { abs($0) < 100_000 } && (0...1).contains(p.opacity)
                    && p.levels.allSatisfy { (0...1).contains($0) }
                    && (0...60).contains(p.duration) && (0...10_000_000_000).contains(p.touches)
                    && (0...1).contains(p.chance) && abs(p.foot) <= 100 && (0...10_000_000_000).contains(p.seconds)
                    && p.styles.values.allSatisfy(validLeaf) && p.customReactions.values.allSatisfy(validLeaf)
                    && p.zones.values.allSatisfy { z in [z.x, z.y, z.w, z.h].allSatisfy { abs($0) <= 5 } }
            }), room.minutes.values.allSatisfy({ (0...1_000_000_000).contains($0) }),
            room.melody.count <= 128, room.melody.allSatisfy({ abs($0) < 86400 })
        else { throw ArchiveProblem("角色区域、时长或素材路径越界。") }
        try Voice.validateSettings(voices)
        room.normalize()
        room.active = room.active.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        guard recipes.count <= 2_000, Set(recipes.map(\.id)).count == recipes.count,
            recipes.allSatisfy({ recipe in
                recipe.version == 1 && recipe.nodes.count <= 200
                    && Set(recipe.nodes.map(\.id)).count == recipe.nodes.count
                    && recipe.name.count < 512 && (0...1024).contains(recipe.color)
            })
        else { throw ArchiveProblem("工作流版本、步骤或编号无效。") }
        for recipe in recipes {
            for node in recipe.nodes {
                guard (0...12000).contains(node.width), (0...100).contains(node.quality),
                    (0...240).contains(node.fps), (0...864000).contains(node.seconds),
                    (0...864000).contains(node.start), (0...1_000_000).contains(node.targetMB),
                    (0...999999).contains(node.kbps), (0...192000).contains(node.audioRate),
                    node.text.count <= 1024, node.pageList.count <= 8192
                else { throw ArchiveProblem("工作流参数超出范围。") }
            }
        }
        guard book.cards.count < 100_000, book.memos.count < 100_000, book.bells.count <= 50,
            book.bells.allSatisfy({ (0...86400).contains($0.value) }),
            book.days.values.allSatisfy({ (0...864000).contains($0) }),
            Set(book.memos.map(\.id)).count == book.memos.count,
            Set(book.cards.map(\.id)).count == book.cards.count,
            Set(book.bells.map(\.id)).count == book.bells.count
        else { throw ArchiveProblem("学习记录含有无效或重复项目。") }
        book.run?.since = nil
        book.pendingRelay = false
        if let run = book.run, run.total <= 0 || run.total > 86400 || run.left <= 0 || run.left > run.total {
            book.run = nil
        }
        history = history.prefix(100).map {
            FlowRun(id: $0.id, date: $0.date, title: $0.title, status: $0.status, results: [], details: [])
        }
        retention = max(0, min(525600, retention))
        guard references.count <= 30_000, Set(references.map(\.id)).count == references.count,
            references.allSatisfy({
                $0.kind != .temporary && $0.url.isFileURL && ($0.url.host ?? "").isEmpty
                    && $0.url.path.hasPrefix("/") && !$0.url.path.hasPrefix("/dev/") && !$0.url.path.contains("\0")
            })
        else { throw ArchiveProblem("文件引用含非本地路径或无效项目。") }
        references = references.map {
            StationItem(
                id: $0.id, url: $0.url, kind: $0.kind, added: $0.added, pinned: $0.pinned, favorite: $0.favorite)
        }
    }
}

/// The archive is a directory with an integrity list. Restoring reads only the allowlisted records.
enum CompanionArchive {
    struct Entry: Codable {
        var path: String
        var bytes: Int64
        var digest: String
    }
    struct Manifest: Codable {
        var version = 1
        var entries: [Entry]
    }
    struct Preview: Identifiable {
        let id = UUID()
        var snapshot: CompanionSnapshot
        var directory: URL
        var files: Int
        var bytes: Int64
    }
    static let rollback = appHome.appendingPathComponent("恢复前备份", isDirectory: true)
    private static let allowedImages = Set(["png", "jpg", "jpeg", "webp", "heic", "tif", "tiff", "gif", "bmp", "avif"])
    private static let top = ["Packs", "VoiceLibrary"]
    private static let config = "配置.json"
    private static let manifest = "备份清单.json"
    private static let maxFile: Int64 = 1_073_741_824
    private static let maxTotal: Int64 = 8_589_934_592
    private static var manager: FileManager { FileManager.default }

    static func valid(_ path: String) -> Bool {
        if path == config { return true }
        let parts = path.components(separatedBy: "/")
        guard parts.count >= 2, parts.count <= 6, parts.allSatisfy(validLeaf), path.utf8.count <= 1000 else {
            return false
        }
        let ext = (path as NSString).pathExtension.lowercased()
        if parts[0] == "VoiceLibrary" { return parts.count == 2 && Voice.audioExtensions.contains(ext) }
        guard parts[0] == "Packs", parts.count >= 3 else { return false }
        if ext == "json" {
            return parts.count == 3 && (Wardrobe.rigFiles.contains(parts[2])
                || ["rig.json", "character.json", "voices.json"].contains(parts[2]))
        }
        return allowedImages.contains(ext) || Voice.audioExtensions.contains(ext)
    }
    static func ensureFolder(_ dir: URL) throws {
        if manager.fileExists(atPath: dir.path) {
            let r = try dir.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
            guard r.isDirectory == true, r.isSymbolicLink != true else { throw ArchiveProblem("输出目录不能是符号链接。") }
        } else {
            try manager.createDirectory(
                at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
    }
    private static func regular(_ file: URL, under root: URL) throws -> Int64 {
        let info = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey])
        let prefix = root.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        let size = Int64(info.fileSize ?? 0)
        guard info.isSymbolicLink != true, info.isRegularFile == true,
            file.standardizedFileURL.resolvingSymlinksInPath().path.hasPrefix(prefix), size > 0, size <= maxFile
        else { throw ArchiveProblem("拒绝链接、空文件、目录越界或超过 1 GB 的单项。\(file.lastPathComponent)") }
        return size
    }
    private static func digest(_ file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try handle.read(upToCount: 1 << 20), !data.isEmpty { hash.update(data: data) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
    private static func validateMedia(_ file: URL) throws {
        if file.lastPathComponent == config { return }
        switch file.pathExtension.lowercased() {
        case "json":
            guard (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 24 * 1024 * 1024 else {
                throw ArchiveProblem("配置过大。")
            }
            let data = try Data(contentsOf: file)
            if file.lastPathComponent == "voices.json" {
                try Voice.validateIndex(data)
                return
            }
            if Wardrobe.rigFiles.contains(file.lastPathComponent) {
                let info = try JSONDecoder().decode([String: [Double]].self, from: data)
                guard info.count <= 16, info.values.allSatisfy({ $0.count <= 16 && $0.allSatisfy({ abs($0) < 4096 }) })
                else {
                    throw ArchiveProblem("皮肤动作配置无效。")
                }
                return
            }
            if file.lastPathComponent == "rig.json" {
                let info = try JSONDecoder().decode([String: [Double]].self, from: data)
                guard info.values.allSatisfy({ $0.count == 11 && $0.allSatisfy { abs($0) <= 100000 } }) else {
                    throw ArchiveProblem("动作锚点无效。")
                }
                return
            }
            let pet = try JSONDecoder().decode(Profile.self, from: data)
            guard validLeaf(pet.portrait), validLeaf(pet.name), (0...1).contains(pet.energy),
                allowedImages.contains((pet.portrait as NSString).pathExtension.lowercased())
            else {
                throw ArchiveProblem("外观配置无效。")
            }
        case let ext where allowedImages.contains(ext):
            guard isImage(file) else { throw ArchiveProblem("无法读取图片 \(file.lastPathComponent)") }
        default:
            guard let player = try? AVAudioPlayer(contentsOf: file), player.duration > 0 else {
                throw ArchiveProblem("录音无法解码。")
            }
        }
    }

    static func isImage(_ file: URL) -> Bool {
        guard let image = CGImageSourceCreateWithURL(file as CFURL, nil), CGImageSourceGetCount(image) > 0 else {
            return false
        }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 96,
        ]
        return CGImageSourceCreateThumbnailAtIndex(image, 0, opts as CFDictionary) != nil
    }

    static func write(_ state: CompanionSnapshot, under parent: URL, media: Bool) throws -> URL {
        try ensureFolder(parent)
        let name =
            "值班室备份-" + state.date.formatted(.iso8601).replacingOccurrences(of: ":", with: "-") + "-"
            + UUID().uuidString.prefix(5)
        let destination = parent.appendingPathComponent(String(name))
        let temp = parent.appendingPathComponent(".备份-" + UUID().uuidString)
        try manager.createDirectory(
            at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var committed = false
        defer { if !committed { try? manager.removeItem(at: temp) } }
        let encoder = JSONEncoder()
        let json = temp.appendingPathComponent(config)
        let raw = try encoder.encode(state)
        guard raw.count <= 64 * 1024 * 1024 else { throw ArchiveProblem("配置文件超过 64 MB。") }
        try raw.write(to: json, options: .withoutOverwriting)
        var bytes = Int64(raw.count)
        var records = [Entry(path: config, bytes: bytes, digest: try digest(json))]
        if media {
            for type in top {
                let dir = appHome.appendingPathComponent(type)
                guard manager.fileExists(atPath: dir.path) else { continue }
                try ensureFolder(dir)
                guard !parent.resolvingSymlinksInPath().path.hasPrefix(dir.resolvingSymlinksInPath().path + "/"),
                    parent.resolvingSymlinksInPath().path != dir.resolvingSymlinksInPath().path
                else {
                    throw ArchiveProblem("请选择角色库以外的备份位置。")
                }
                var error: Error?
                guard
                    let files = manager.enumerator(
                        at: dir, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                        options: [.skipsHiddenFiles],
                        errorHandler: { _, failure in
                            error = failure
                            return false
                        })
                else {
                    throw ArchiveProblem("无法枚举本地资源。")
                }
                for case let source as URL in files {
                    let attrs = try source.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
                    if attrs.isSymbolicLink == true {
                        throw ArchiveProblem("自定义资源含链接，请检查 \(source.lastPathComponent)。")
                    }
                    if attrs.isDirectory == true { continue }
                    let prefix = appHome.standardizedFileURL.resolvingSymlinksInPath().path + "/"
                    let origin = source.standardizedFileURL.resolvingSymlinksInPath().path
                    guard origin.hasPrefix(prefix) else { throw ArchiveProblem("备份源越界。") }
                    let path = String(origin.dropFirst(prefix.count))
                    guard valid(path) else { continue }
                    let count = try regular(source, under: dir)
                    bytes += count
                    guard bytes <= maxTotal, records.count < 20_000 else { throw ArchiveProblem("备份超过 8 GB 或 2 万项。") }
                    let target = temp.appendingPathComponent(path)
                    try ensureFolder(target.deletingLastPathComponent())
                    try manager.copyItem(at: source, to: target)
                    try validateMedia(target)
                    records.append(Entry(path: path, bytes: count, digest: try digest(target)))
                }
                if let error { throw error }
            }
        }
        try encoder.encode(Manifest(entries: records)).write(
            to: temp.appendingPathComponent(manifest), options: .withoutOverwriting)
        try manager.moveItem(at: temp, to: destination)
        committed = true
        return destination
    }

    /// Read and verify the recorded checksums in an isolated staging directory.
    static func inspect(_ source: URL) throws -> Preview {
        let metadata = source.appendingPathComponent(manifest)
        guard try regular(metadata, under: source) <= 16 * 1024 * 1024 else { throw ArchiveProblem("备份清单过大。") }
        let data = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: metadata))
        guard data.version == 1, (1...20_000).contains(data.entries.count),
            data.entries.contains(where: { $0.path == config })
        else { throw ArchiveProblem("没有可恢复的版本 1 配置。") }
        let staging = appHome.appendingPathComponent(".恢复校验-" + UUID().uuidString)
        try manager.createDirectory(
            at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var retain = false
        defer { if !retain { try? manager.removeItem(at: staging) } }
        var seen = Set<String>()
        var total: Int64 = 0
        for item in data.entries {
            let name = item.path
            guard valid(name), seen.insert(name.lowercased().precomposedStringWithCanonicalMapping).inserted else {
                throw ArchiveProblem("清单包含重复项目或不安全的相对路径。")
            }
            let original = source.appendingPathComponent(name)
            guard try regular(original, under: source) == item.bytes, name != config || item.bytes <= 64 * 1024 * 1024
            else {
                throw ArchiveProblem("备份文件长度不符。\(name)")
            }
            total += item.bytes
            guard total <= maxTotal else { throw ArchiveProblem("备份超过 8 GB。") }
            let target = staging.appendingPathComponent(name)
            try ensureFolder(target.deletingLastPathComponent())
            try manager.copyItem(at: original, to: target)
            guard try regular(target, under: staging) == item.bytes, try digest(target) == item.digest else {
                throw ArchiveProblem("内容校验失败，原数据未修改。\(name)")
            }
            try validateMedia(target)
        }
        var state = try JSONDecoder().decode(
            CompanionSnapshot.self, from: Data(contentsOf: staging.appendingPathComponent(config)))
        try state.prepare()
        retain = true
        return Preview(snapshot: state, directory: staging, files: data.entries.count - 1, bytes: total)
    }

    static func discard(_ preview: Preview) {
        let dir = preview.directory
        guard dir.deletingLastPathComponent().standardizedFileURL.path == appHome.standardizedFileURL.path,
            dir.lastPathComponent.hasPrefix(".恢复校验-")
        else { return }
        try? manager.removeItem(at: dir)
    }

    static func canApply() throws {
        guard !Station.shared.busy, Station.shared.pending.isEmpty, !FlowHub.shared.isBusy,
            Study.shared.notebook.run == nil
        else { throw ArchiveProblem("有待处理的分享、转换或计时任务，结束后可恢复。") }
    }

    /// Commit only the validated local copy. Existing files are retained for recovery.
    static func apply(_ preview: Preview, includeReferences: Bool, previous: URL) throws {
        try canApply()
        let state = preview.snapshot
        let manager = self.manager
        let old = previous.appendingPathComponent("替换前原件")
        try ensureFolder(old)
        let stage = preview.directory
        try state.voices.write(to: stage.appendingPathComponent("voice-preferences.json"), options: .withoutOverwriting)
        try JSONEncoder().encode(state.book).write(
            to: stage.appendingPathComponent("study-v1.json"), options: .withoutOverwriting)
        try JSONEncoder().encode(state.room).write(
            to: stage.appendingPathComponent("room.json"), options: .withoutOverwriting)
        var toInstall = ["voice-preferences.json", "study-v1.json", "room.json"]
        for key in top {
            let dir = stage.appendingPathComponent(key)
            if !manager.fileExists(atPath: dir.path) { continue }
            try ensureFolder(appHome.appendingPathComponent(key))
            for leaf in try manager.contentsOfDirectory(atPath: dir.path) {
                guard validLeaf(leaf) else { throw ArchiveProblem("资源名称无效。") }
                let relative = key + "/" + leaf
                let target = appHome.appendingPathComponent(relative)
                if key == "VoiceLibrary", manager.fileExists(atPath: target.path) {
                    guard try digest(target) == digest(stage.appendingPathComponent(relative)) else {
                        throw ArchiveProblem("本地有不同的同名导入录音，已取消恢复。")
                    }
                    continue
                }
                toInstall.append(relative)
            }
        }
        var installed = [String]()
        var preserved = [String]()
        do {
            for path in toInstall {
                let target = appHome.appendingPathComponent(path)
                if manager.fileExists(atPath: target.path) {
                    let safe = old.appendingPathComponent(path)
                    try ensureFolder(safe.deletingLastPathComponent())
                    try manager.moveItem(at: target, to: safe)
                    preserved.append(path)
                }
                try manager.moveItem(at: stage.appendingPathComponent(path), to: target)
                installed.append(path)
            }
            if includeReferences { try Station.shared.mergeReferences(state.references) }
            try FlowHub.shared.restore(recipes: state.recipes, records: state.history)
        } catch {
            for path in installed.reversed() {
                try? manager.moveItem(at: appHome.appendingPathComponent(path), to: stage.appendingPathComponent(path))
            }
            for path in preserved.reversed() {
                try? manager.moveItem(at: old.appendingPathComponent(path), to: appHome.appendingPathComponent(path))
            }
            throw error
        }
        let room = Room.shared
        Voice.shared.reload()
        Study.shared.reload()
        Station.shared.defaultMinutes = state.retention
        Station.shared.favoriteService = state.service
        portraitCache.removeAllObjects()
        room.prefs = state.room
        room.edit = room.primary
        room.save()
        room.controller?.keys.install()
        room.controller?.rebuild()
        journal("已恢复 \(state.room.order.count) 位角色配置和 \(state.recipes.count) 套工作流，未启用自动触发。")
    }
}

private final class ArchiveService: ObservableObject {
    static let shared = ArchiveService()
    @Published var busy = false
    @Published var message = ""
    @Published var last: URL?
    @Published var preview: CompanionArchive.Preview?
    @Published var report = [String]()
    @Published var root = assetsRoot
    @Published var problem = false
    private let worker = DispatchQueue(label: "NewEridu.backups", qos: .utility)

    func note(_ text: String, error: Bool = false) {
        problem = error
        message = text
        busy = false
        if error { journal("维护失败 · " + text) }
    }

    private func run<T>(_ label: String, work: @escaping () throws -> T, finish: @escaping (T) throws -> Void) {
        guard !busy else { return }
        busy = true
        message = label
        problem = false
        worker.async {
            let result = Result { try work() }
            DispatchQueue.main.async {
                do { try finish(result.get()) } catch { self.note(error.localizedDescription, error: true) }
            }
        }
    }

    private func pick(_ label: String, create: Bool = false) -> URL? {
        let panel = NSOpenPanel()
        panel.prompt = label
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = create
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    func backup(media: Bool, references: Bool) {
        guard let at = pick("备份到此处", create: true) else { return }
        do {
            let state = try CompanionSnapshot.current(references: references)
            run(
                "正在保存快照并计算文件校验值…",
                work: {
                    try CompanionArchive.write(state, under: at, media: media)
                },
                finish: { [self] dir in
                    last = dir
                    note("已创建独立备份文件夹 · " + dir.lastPathComponent)
                })
        } catch { note(error.localizedDescription, error: true) }
    }

    func inspect() {
        guard let source = pick("检查所选备份") else { return }
        run(
            "正在逐项校验备份，不会改动现有配置…",
            work: {
                try CompanionArchive.inspect(source)
            },
            finish: { [self] item in
                note("备份完整性检查通过。请核对恢复范围。")
                preview = item
            })
    }

    func recover(_ item: CompanionArchive.Preview, references: Bool) {
        preview = nil
        do {
            try CompanionArchive.canApply()
            let local = try CompanionSnapshot.current(references: true)
            run(
                "正在保留恢复前的数据…",
                work: {
                    do { return try CompanionArchive.write(local, under: CompanionArchive.rollback, media: true) } catch
                    {
                        CompanionArchive.discard(item)
                        throw error
                    }
                },
                finish: { [self] previous in
                    defer { CompanionArchive.discard(item) }
                    last = previous
                    try CompanionArchive.apply(item, includeReferences: references, previous: previous)
                    note("恢复已生效，已保留恢复前的快照。自动工作流需重新设置。")
                })
        } catch {
            CompanionArchive.discard(item)
            note(error.localizedDescription, error: true)
        }
    }

    func connectLibrary() {
        guard let dir = pick("选择含 Packs 的资源目录") else { return }
        let names = LocalLibrary.characters(in: dir)
        guard !names.isEmpty else {
            note("未找到兼容的角色。请选择含 Packs 的 Resources 文件夹。单张立绘请在角色工坊添加。", error: true)
            return
        }
        do {
            try LocalLibrary.connect(dir)
            note("已连接 " + names.joined(separator: "、") + "。请到角色选择换班。")
        } catch { note(error.localizedDescription, error: true) }
    }

    func disconnectLibrary() {
        do {
            try LocalLibrary.connect(nil)
            note("已取消连接。原文件和角色设置均保留。")
        } catch { note(error.localizedDescription, error: true) }
    }

    func chooseAssets() {
        guard let dir = pick("使用此素材根目录") else { return }
        let expected = ["千夏", "星见雅", "仪玄", "叶瞬光", "艾尔妲·挽星", "林赛恩·挽星", "德蕾琪娜·挽星", "蕾米埃尔·丹"]
        let found = expected.filter { FileManager.default.isReadableFile(atPath: dir.appendingPathComponent($0).path) }
        guard !found.isEmpty else {
            note("请选择直接包含千夏、星见雅等原素材子目录的上一级文件夹。", error: true)
            return
        }
        do {
            try dir.path.write(to: appHome.appendingPathComponent("assets.path"), atomically: true, encoding: .utf8)
            root = assetsRoot
            refreshAssets()
            note("素材位置已切换，找到 \(found.count) / 8 个原声角色目录。")
        } catch { note(error.localizedDescription, error: true) }
    }

    func refreshAssets() {
        Voice.shared.flush()
        Voice.shared.reload()
        portraitCache.removeAllObjects()
        Room.shared.controller?.rebuild()
        note("已清空内存中的头像和语音索引缓存，重新载入值班角色。")
    }

    func resetDisplay() {
        let room = Room.shared
        let old = room.prefs
        var fresh = RoomSettings()
        fresh.order = old.order
        fresh.options = old.options
        fresh.main = old.main
        fresh.lastLibraryNames = old.lastLibraryNames
        fresh.active = old.active
        fresh.minutes = old.minutes
        fresh.melody = old.melody
        fresh.feather = old.feather
        fresh.lastVisit = old.lastVisit
        fresh.address = old.address
        fresh.birthday = old.birthday
        fresh.firstLaunch = false
        fresh.modeList = old.modeList
        for n in old.order {
            var o = room.opt(n)
            o.size = PetSize.standard
            o.opacity = 1
            o.lastPosition = []
            o.locked = false
            o.style = "跟随全局"
            fresh.options[n] = o
        }
        fresh.normalize()
        room.prefs = fresh
        room.save()
        room.controller?.keys.install()
        room.controller?.rebuild()
        note("显示、性能和系统快捷键均已恢复默认。收藏、互动与学习记录保留。")
    }

    func diagnostics() {
        Station.shared.refresh()
        let missing = Station.shared.items.filter(\.missing).count
        let conflicts = Room.shared.conflicts.count
        let recipes = FlowHub.shared.settings.recipes
        let cast = Room.shared.prefs.order.map { ($0, packURL($0), Room.shared.opt($0).styles) }
        let library = assetsRoot
        let local = appHome
        run(
            "正在检查角色、动作参数、语音索引和工作流…",
            work: {
                let fm = FileManager.default
                var lines = [
                    "素材目录  " + (fm.isReadableFile(atPath: library.path) ? "可读" : "不可读"),
                    "应用数据  " + (fm.isWritableFile(atPath: local.path) ? "可写" : "不可写"),
                    "权限范围  未申请麦克风、键盘监听或屏幕录制",
                    "快捷键冲突 \(conflicts) 个    ·    失效文件引用 \(missing) 个",
                ]
                for (name, url, styles) in cast {
                    var notes = [String]()
                    let profile: Profile? = loadJSON(url.appendingPathComponent("character.json"))
                    let portrait = profile?.portrait ?? ""
                    if !validLeaf(portrait) || !CompanionArchive.isImage(url.appendingPathComponent(portrait)) {
                        notes.append("检查立绘")
                    }
                    for (style, file) in styles
                    where !validLeaf(file) || !CompanionArchive.isImage(url.appendingPathComponent(file)) {
                        notes.append("检查" + style)
                    }
                    if !CompanionArchive.isImage(url.appendingPathComponent("chibi.png")) { notes.append("缺少独立 Q 版") }
                    let anchors: [String: [Double]]? = loadJSON(url.appendingPathComponent("rig.json"))
                    if anchors?["main"]?.count != 11 { notes.append("无独立动作锚点") }
                    let index = url.appendingPathComponent("voices.json")
                    if fm.fileExists(atPath: index.path) {
                        do {
                            let data = try Data(contentsOf: index, options: .mappedIfSafe)
                            try Voice.validateIndex(data)
                            struct Rows: Decodable { var items: [VoiceLine] }
                            let rows = try JSONDecoder().decode(Rows.self, from: data).items
                            let clips = rows.flatMap { [$0.zh, $0.ja].compactMap { $0 } }
                            let paired = rows.filter { $0.zh != nil && $0.ja != nil }.count
                            notes.append("\(clips.count) 条包内录音索引 · \(paired) 对")
                            let blank = clips.filter { $0.text.isEmpty }.count
                            if blank > 0 { notes.append("\(blank) 条缺字幕") }
                            if let clip = clips.first(where: { !$0.path.hasPrefix("@") }) {
                                let test = library.appendingPathComponent(clip.path).resolvingSymlinksInPath()
                                if !test.path.hasPrefix(library.resolvingSymlinksInPath().path + "/")
                                    || (try? AVAudioFile(forReading: test)) == nil
                                {
                                    notes.append("原声抽查失败")
                                }
                            }
                        } catch { notes.append("索引无法解析") }
                    } else {
                        notes.append("没有内置录音")
                    }
                    lines.append(name + "    " + notes.joined(separator: "   "))
                }
                var problems = [String]()
                for flow in recipes {
                    let enabled = flow.nodes.filter(\.enabled)
                    if enabled.isEmpty { problems.append(flow.name + " · 没有启用的步骤") }
                    for node in enabled {
                        do { try node.validated() } catch {
                            problems.append(flow.name + " · " + node.op.rawValue + " · " + error.localizedDescription)
                        }
                    }
                }
                lines.append("检查了 \(recipes.count) 套工作流，启用步骤中有 \(problems.count) 项需要处理。")
                return lines + problems
            },
            finish: { [self] lines in
                report = lines
                note("自检完成。语音仅抽查原声；逐条检查请在语音收藏馆运行。")
            })
    }

    func exportLog() {
        guard let dir = pick("保存诊断日志", create: true) else { return }
        let file = dir.appendingPathComponent("值班室诊断-" + UUID().uuidString.prefix(8) + ".txt")
        let events = (try? String(contentsOf: appHome.appendingPathComponent("events.log"), encoding: .utf8)) ?? ""
        var log = ["新艾利都值班室", Date().formatted(), ProcessInfo.processInfo.operatingSystemVersionString]
        log += report + ["", "应用日志", events]
        do {
            try Data(log.joined(separator: "\n").utf8).write(to: file, options: .withoutOverwriting)
            last = file
            note("已导出本地日志。分享前请检查路径与个人信息。")
        } catch { note(error.localizedDescription, error: true) }
    }
}

struct MaintenancePage: View {
    @ObservedObject private var service = ArchiveService.shared
    @ObservedObject private var room = Room.shared
    @RepairState private var includeMedia = true
    @RepairState private var references = false
    @RepairState private var confirmReset = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !service.message.isEmpty {
                    HStack {
                        if service.busy {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(
                                systemName: service.problem ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
                            )
                            .foregroundStyle(service.problem ? Color.orange : Color.accentColor)
                        }
                        Text(service.message).font(.callout).textSelection(.enabled)
                        Spacer(minLength: 4)
                    }.padding(12).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
                }
                card("本地备份", symbol: "externaldrive.badge.timemachine") {
                    Text("保存角色与互动设置、语音收藏、工作流和学习记录。仅在你选择的位置创建新目录。")
                        .foregroundStyle(.secondary)
                    Toggle("包含自定义角色包与导入的录音", isOn: $includeMedia)
                    Toggle("包含文件站的本机文件路径与收藏标记", isOn: $references)
                    Text("不含原素材、原文件、临时副本、转换结果和自动触发权限。备份含私人便签与设置，请妥善保管。")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button("新建备份…") { service.backup(media: includeMedia, references: references) }.buttonStyle(
                            .borderedProminent)
                        Button("检查并恢复…") { service.inspect() }
                        if let dest = service.last {
                            Button("显示最近保存项") { NSWorkspace.shared.activateFileViewerSelecting([dest]) }
                        }
                    }
                }
                card("桌宠维护", symbol: "wrench.and.screwdriver") {
                    HStack {
                        Button("召回并恢复控制") { room.controller?.recall() }
                        Button("重设大小") {
                            for actor in room.prefs.active { room.resizePet(actor, to: PetSize.standard) }
                        }
                        Button("关闭穿透") {
                            room.prefs.pass = false
                            room.controller?.refresh()
                        }.disabled(!room.prefs.pass)
                        Button("清空缓存并重载") { service.refreshAssets() }
                    }
                    HStack {
                        Button("恢复默认显示与快捷键…") { confirmReset = true }
                        Button("查看应用数据") { NSWorkspace.shared.open(appHome) }
                        Button("管理临时文件") { room.open(.storage) }
                    }
                }
                card("本地角色库", symbol: "person.2") {
                    Text("双击 .eridupack 或点「导入八人包」即可换班。已有兼容目录可选择含 Packs 的 Resources 文件夹。仅使用可信且有权使用的素材。")
                        .foregroundStyle(.secondary)
                    Text(LocalLibrary.active?.root.path ?? "当前使用随附的示例包").font(.callout.monospaced()).textSelection(.enabled)
                    HStack {
                        CastButton()
                        Button("连接本地角色库…") { service.connectLibrary() }
                        Button("取消连接") { service.disconnectLibrary() }
                    }
                }
                card("原声素材位置", symbol: "folder.badge.gearshape") {
                    Text(service.root.path).font(.callout.monospaced()).textSelection(.enabled).foregroundStyle(
                        .secondary)
                    HStack {
                        VoiceButton()
                        Button("重新指定素材根目录…") { service.chooseAssets() }
                        Button("在访达中查看") { NSWorkspace.shared.open(service.root) }
                    }
                }
                card("诊断记录", symbol: "stethoscope") {
                    HStack {
                        Button("运行自检") { service.diagnostics() }
                        Button("导出诊断日志…") { service.exportLog() }
                        Button("检查转换引擎") { room.open(.engines) }
                        Button("逐条检查录音") { room.open(.sound) }
                    }
                    if !service.report.isEmpty {
                        Divider()
                        Text(service.report.joined(separator: "\n")).font(.callout).lineSpacing(5)
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.bottom, 18)
            .disabled(service.busy)
        }
        .sheet(item: $service.preview) { preview in
            RecoveryReview(item: preview).interactiveDismissDisabled()
        }
        .confirmationDialog("恢复默认显示与系统快捷键？", isPresented: $confirmReset) {
            Button("恢复默认设置") { service.resetDisplay() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("重置位置、大小、透明度、常驻画风、显示模式和快捷键。其他角色设置、互动记录、专注数据与文件站保持不变。")
        }
    }

    private func card<Body: View>(_ title: String, symbol: String, @ViewBuilder content: () -> Body) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: symbol).font(.headline)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(17)
        .background(Color.secondary.opacity(0.065), in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color.secondary.opacity(0.17)))
    }
}

private struct RecoveryReview: View {
    let item: CompanionArchive.Preview
    @RepairState private var allow = false
    @ObservedObject private var service = ArchiveService.shared
    var body: some View {
        let state = item.snapshot
        VStack(alignment: .leading, spacing: 14) {
            Text("确认恢复范围").font(.title2.bold())
            Text(state.date.formatted(date: .long, time: .shortened)).foregroundStyle(.secondary)
            Text(
                "\(state.room.order.count) 位角色   ·   \(state.recipes.count) 套工作流   ·   \(state.book.memos.count) 条便签及待办"
            )
            Text("\(item.files) 个资源文件，合计 \(Station.size(item.bytes))。请只恢复来自可信位置的备份。")
            Text("先自动保存当前快照，再替换同名角色包与配置。学习计时暂停，文件夹监控、定时触发和工作流快捷键需重新设置。")
                .fixedSize(horizontal: false, vertical: true)
            if !state.references.isEmpty {
                Divider()
                Toggle("合并以下 \(state.references.count) 条本机文件引用", isOn: $allow)
                List(state.references) { row in Text(row.url.path).font(.caption.monospaced()).textSelection(.enabled) }
                    .frame(height: 140)
                Text("同路径、缺失及临时项将跳过。不会移动或删除文件。").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("取消") {
                    service.preview = nil
                    CompanionArchive.discard(item)
                    service.note("已取消恢复。")
                }
                .keyboardShortcut(.cancelAction)
                Button("保存快照并恢复") { service.recover(item, references: allow) }.buttonStyle(.borderedProminent)
            }
        }.frame(width: 500).padding(24)
    }
}
