import AppKit
import Darwin

/// The app advertises a fresh private paste location for each drag. Some
/// senders never reply, or write a different name than their transient URL.
/// Observe only this drag's stage. No Finder, clipboard, or global inbox.
final class StationInlineDrop {
    typealias Receipt = StationDrop.Receipt
    private let queue = DispatchQueue(label: "local.eridu.inline-stage", qos: .utility)
    private let stage: StationDrop
    private let deadline = DispatchTime.now() + 65
    private var seen = [String: (receipt: Receipt, since: DispatchTime)]()

    init?(_ stage: StationDrop) {
        let root = appHome.appendingPathComponent("Station/Temporary", isDirectory: true)
        guard UUID(uuidString: stage.folder.lastPathComponent) != nil,
              StationTrashTarget.native(stage.folder.deletingLastPathComponent().path) == StationTrashTarget.native(root.path),
              StationTrashTarget.direct(stage.folder), stage.owns(stage.folder) else { return nil }
        self.stage = stage
    }

    static func isWeChatFrontmost() -> Bool {
        #if STATION_VERIFY
        return false
        #else
        guard !isAudit, let name = NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased()
        else { return false }
        return ["com.tencent.xinwechat", "com.tencent.wechat"].contains(name)
        #endif
    }

    /// Only a real file flavor is an origin. Never treat message text as
    /// authority to look up a particular attachment in WeChat.
    static func sources(_ board: NSPasteboard, count: Int) -> [Int: URL] {
        let items = board.pasteboardItems ?? []
        var result = [Int: URL]()
        if items.count == count {
            for (index, item) in items.enumerated() {
                for type in [NSPasteboard.PasteboardType.fileURL, .URL] where item.types.contains(type) {
                    guard let text = item.string(forType: type), text.lowercased().hasPrefix("file:"),
                          let url = URL(string: text), Station.StationImport.weChatContainer(url) else { continue }
                    result[index] = url
                    break
                }
            }
        }
        let legacy = NSPasteboard.PasteboardType("NSFilenamesPboardType")
        if result.isEmpty, board.types?.contains(legacy) == true,
           let names = board.propertyList(forType: legacy) as? [String], names.count == count {
            for (index, path) in names.enumerated() {
                if let url = StationDrop.path(path), Station.StationImport.weChatContainer(url) { result[index] = url }
            }
        }
        return result
    }

    static func routeToShelf(frontmost: Bool, external: Bool, toChild: Bool, isDrop: Bool,
                             origins: [Int: URL], count: Int) -> Bool {
        isDrop && external && !toChild && frontmost && count > 0 && origins.count == count
    }

    /// Only unambiguous matches from the private destination are eligible.
    /// Never associate a document's icon with the document it represents.
    static func compatible(_ expected: String, _ name: String) -> Bool {
        if expected.isEmpty || expected == name { return true }
        let suffix = (expected as NSString).pathExtension.lowercased()
        let actual = (name as NSString).pathExtension.lowercased()
        let images = ["jpg", "jpeg", "png", "heic", "heif", "webp", "bmp", "gif", "tiff", "tif"]
        return (!suffix.isEmpty && suffix == actual) || (images.contains(suffix) && images.contains(actual))
    }

    static func match(_ slots: Set<Int>, sources: [Int: URL], names: Set<String>) -> [String: Int] {
        var result = [String: Int]()
        var open = slots, candidates = names
        for name in names {
            let exact = slots.filter { sources[$0]?.lastPathComponent == name }
            guard exact.count == 1, let offset = exact.first else { continue }
            result[name] = offset
            open.remove(offset)
            candidates.remove(name)
        }
        // A single renamed export must be a unique match in both directions.
        // Include unstable names in this decision so a slower file can't be
        // displaced by a faster file of the same type.
        for offset in open {
            let usable = candidates.filter { compatible(sources[offset]?.lastPathComponent ?? "", $0) }
            guard usable.count == 1, let name = usable.first,
                  !open.contains(where: { $0 != offset && compatible(sources[$0]?.lastPathComponent ?? "", name) })
            else { continue }
            result[name] = offset
        }
        if open.count > 1, open.count == candidates.count, open.allSatisfy({ sources[$0] == nil }) {
            for (name, offset) in zip(candidates.sorted(), open.sorted()) { result[name] = offset }
        }
        return result
    }

    private func inspect() -> (stable: [Receipt], all: Set<String>)? {
        guard stage.owns(stage.folder), StationTrashTarget.direct(stage.folder),
              let files = try? FileManager.default.contentsOfDirectory(at: stage.folder,
                  includingPropertiesForKeys: [.isAliasFileKey,.isHiddenKey], options: .skipsHiddenFiles),
              files.count < 1024 else { return nil }
        let now = DispatchTime.now()
        var stable = [Receipt](), names = Set<String>()
        for file in files {
            let name = file.lastPathComponent
            guard !name.hasPrefix("."), !name.hasPrefix("~$"), !name.hasSuffix("~"),
                  !["tmp","temp","part","partial","download","crdownload","downloading","icloud","filepart",
                    "db","sqlite","sqlite3","dat"].contains(file.pathExtension.lowercased()),
                  let flags = try? file.resourceValues(forKeys: [.isAliasFileKey,.isHiddenKey]),
                  flags.isAliasFile == false, flags.isHidden == false,
                  let receipt = stage.receipt(file), !receipt.url.hasDirectoryPath,
                  StationTrashTarget.direct(receipt.url) else { continue }
            names.insert(name)
            if let previous = seen[name], previous.receipt == receipt {
                guard now >= previous.since + 1.05, Station.StationImport.completeImageIfNeeded(receipt.url),
                      stage.receipt(receipt.url) == receipt else { continue }
                stable.append(receipt)
            } else {
                seen[name] = (receipt, now)
            }
        }
        seen = seen.filter { names.contains($0.key) }
        return stage.owns(stage.folder) ? (stable, names) : nil
    }

    /// Dispatch only small verified receipts to the main thread. The owner
    /// decides whether the original batch still has an outstanding request.
    func observe(_ consume: @escaping ([Receipt], Set<String>, Bool) -> Bool) {
        queue.asyncAfter(deadline: .now() + 0.25) {
            let scan = self.inspect()
            let finished = scan == nil || DispatchTime.now() >= self.deadline
            DispatchQueue.main.async {
                let more = consume(scan?.stable ?? [], scan?.all ?? [], finished)
                if !finished && more { self.observe(consume) }
            }
        }
    }
}

import ImageIO
import UniformTypeIdentifiers

extension StationInlineDrop {
    /// Resolve an explicit file-contents flavor while the original drag is
    /// still alive. A promise callback captures only checked bytes and a leaf.
    static func contentRequest(_ board: NSPasteboard, source: URL) -> Station.StationImport.Request? {
        guard Thread.isMainThread, Station.StationImport.weChatContainer(source) else { return nil }
        let generation = board.changeCount
        let types = board.types ?? []
        let count = board.pasteboardItems?.count ?? 0
        var info = stat()
        var knownBytes: Int64?
        if lstat(source.path, &info) == 0 {
            guard info.st_mode & S_IFMT == S_IFREG else { return nil }
            if info.st_size > 0 { knownBytes = info.st_size }
        }
        return contentRequest(source: source, home: FileManager.default.homeDirectoryForCurrentUser,
                              count: count, types: types, knownBytes: knownBytes) { flavor in
            guard board.changeCount == generation, let data = board.data(forType: flavor),
                  board.changeCount == generation else { return nil }
            return data
        }
    }

    /// Kept separate so the test does not use a pasteboard server or chat data.
    static func contentRequest(source: URL, home: URL, count: Int, types: [NSPasteboard.PasteboardType],
                               knownBytes: Int64? = nil,
                               read: (NSPasteboard.PasteboardType) -> Data?) -> Station.StationImport.Request? {
        let name = source.lastPathComponent, ext = source.pathExtension.lowercased()
        let limit = 64 * 1024 * 1024
        guard count == 1, Station.StationImport.weChatContainer(source, home: home),
              !name.isEmpty, name.utf8.count <= 255, !name.hasPrefix("."), !name.hasPrefix("~$"),
              !name.hasSuffix("~"), !name.contains("/"), !name.contains(":"),
              name.rangeOfCharacter(from: .controlCharacters) == nil,
              !["tmp", "temp", "part", "partial", "download", "downloading", "crdownload", "icloud",
                "dat", "db", "sqlite", "sqlite3"].contains(ext),
              knownBytes.map({ $0 > 0 && $0 <= limit }) ?? true else { return nil }

        // On macOS .fileContents can have the older NX spelling. Use the
        // board's declared type, never ask for a synthesized preview flavor.
        let bytes: Data
        if let flavor = [NSPasteboard.PasteboardType.fileContents, .init("NSFileContentsPboardType")]
            .first(where: types.contains) {
            guard let raw = read(flavor), !raw.isEmpty, raw.count <= limit,
                  let wrapper = FileWrapper(serializedRepresentation: raw),
                  wrapper.isRegularFile, !wrapper.isDirectory, !wrapper.isSymbolicLink,
                  [wrapper.filename, wrapper.preferredFilename].compactMap({ $0 }).allSatisfy({ $0 == name }),
                  let contents = wrapper.regularFileContents else { return nil }
            bytes = contents
        } else if ext == "pdf", types.contains(.pdf), let pdf = read(.pdf) {
            bytes = pdf
        } else { return nil }
        guard !bytes.isEmpty, bytes.count <= limit, knownBytes == nil || knownBytes == Int64(bytes.count),
              validContents(bytes, ext: ext) else { return nil }

        return { directory, queue, reply in
            guard let stage = try? StationDrop(directory), StationInlineDrop(stage) != nil else {
                return reply(directory, CocoaError(.fileWriteNoPermission))
            }
            queue.addOperation {
                do { reply(try publish(bytes, name: name, in: stage), nil) }
                catch { reply(directory, error) }
            }
        }
    }

    private static func validContents(_ bytes: Data, ext: String) -> Bool {
        if ext == "pdf" {
            // Core Graphics tolerates some truncated PDFs. Require a complete
            // trailer as well as a readable document and at least one page.
            let tail = bytes.suffix(1024).reversed().drop(while: { [0, 9, 10, 12, 13, 32].contains($0) })
            guard bytes.starts(with: "%PDF-".utf8), tail.starts(with: "%%EOF".utf8.reversed()),
                  let provider = CGDataProvider(data: bytes as CFData), let document = CGPDFDocument(provider),
                  document.numberOfPages > 0, document.page(at: 1) != nil else { return false }
            return true
        }
        let images: [String: UTType] = [
            "jpg": .jpeg, "jpeg": .jpeg, "jpe": .jpeg, "png": .png, "gif": .gif, "bmp": .bmp,
            "webp": .webP, "tiff": .tiff, "tif": .tiff, "heic": .heic, "heif": .heif
        ]
        guard let expected = images[ext] else { return true }
        let marker: [UInt8]
        switch expected {
        case .jpeg: return (Station.StationImport.decodedImage(bytes, ext: ext) ?? 0) >= 90_000
        case .png: marker = [0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82]
        case .gif: marker = [0x3b]
        default: marker = []
        }
        guard bytes.suffix(marker.count).elementsEqual(marker),
              let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              CGImageSourceGetType(source) as String? == expected.identifier,
              CGImageSourceGetCount(source) > 0, CGImageSourceGetStatus(source) == .statusComplete,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int,
              (1...32768).contains(w), (1...32768).contains(h), (90_000...40_000_000).contains(w * h),
              CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary) != nil,
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { return false }
        return true
    }

    /// Never let a wrapper choose the output path, permissions or metadata.
    /// Publish a complete file atomically, without clobbering a late writer.
    private static func publish(_ bytes: Data, name: String, in stage: StationDrop) throws -> URL {
        let directory = stage.folder
        let url = directory.appendingPathComponent(name, isDirectory: false)
        let fd = Darwin.open(StationTrashTarget.native(directory.path),
                             O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(fd) }
        var parent = stat(), disk = stat()
        guard stage.containsDelivery(url), url.lastPathComponent == name,
              fstat(fd, &parent) == 0, lstat(directory.path, &disk) == 0,
              parent.st_dev == disk.st_dev, parent.st_ino == disk.st_ino else { throw CocoaError(.fileWriteNoPermission) }
        let draft = ".contents-" + UUID().uuidString
        let out = openat(fd, draft, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard out >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        let writer = FileHandle(fileDescriptor: out, closeOnDealloc: true)
        var created = stat()
        guard fstat(out, &created) == 0 else { throw CocoaError(.fileWriteUnknown) }
        func same(_ leaf: String) -> Bool {
            var info = stat()
            return fstatat(fd, leaf, &info, AT_SYMLINK_NOFOLLOW) == 0 && info.st_mode & S_IFMT == S_IFREG
                && info.st_dev == created.st_dev && info.st_ino == created.st_ino && info.st_nlink == 1
        }
        defer { if same(draft) { _ = unlinkat(fd, draft, 0) } }
        try writer.write(contentsOf: bytes)
        try writer.close()
        guard stage.owns(directory), same(draft),
              renameatx_np(fd, draft, fd, name, UInt32(RENAME_EXCL)) == 0,
              same(name), let receipt = stage.receipt(url), receipt.bytes == bytes.count,
              receipt.inode == created.st_ino else { throw CocoaError(.fileWriteUnknown) }
        return receipt.url
    }
}
