import Darwin
import Foundation

/// Pure filesystem boundary shared by AppKit's drag destination and sources.
/// Capture the staging directory's volume/inode before requesting any promise.
/// /var and /private/var may refer to exactly the same folder on macOS.
struct StationDrop {
    let folder: URL
    private let disk: UInt64
    private let inode: UInt64

    init(_ folder: URL) throws {
        let info = try FileManager.default.attributesOfItem(atPath: folder.path)
        guard folder.isFileURL, info[.type] as? FileAttributeType == .typeDirectory,
            let disk = (info[.systemNumber] as? NSNumber)?.uint64Value,
            let inode = (info[.systemFileNumber] as? NSNumber)?.uint64Value
        else { throw CocoaError(.fileWriteNoPermission) }
        self.folder = folder
        self.disk = disk
        self.inode = inode
    }

    func owns(_ directory: URL) -> Bool {
        guard directory.isFileURL, let info = try? FileManager.default.attributesOfItem(atPath: directory.path),
            info[.type] as? FileAttributeType == .typeDirectory
        else { return false }
        return (info[.systemNumber] as? NSNumber)?.uint64Value == disk
            && (info[.systemFileNumber] as? NSNumber)?.uint64Value == inode
    }

    func containsDelivery(_ candidate: URL) -> Bool {
        Self.local(candidate) && candidate.query == nil && candidate.fragment == nil
            && owns(folder) && owns(candidate.deletingLastPathComponent())
    }

    func accepted(_ candidate: URL) -> URL? {
        guard containsDelivery(candidate),
            let info = try? FileManager.default.attributesOfItem(atPath: candidate.path),
            let type = info[.type] as? FileAttributeType,
            type == .typeDirectory || (type == .typeRegular && (info[.referenceCount] as? NSNumber)?.intValue == 1)
        else { return nil }
        return folder.appendingPathComponent(candidate.lastPathComponent, isDirectory: type == .typeDirectory)
    }

    /// File promises can be delivered on an operation queue, while the shelf
    /// is main-thread only. Verify the *same* object again at publication.
    struct Receipt: Equatable {
        let url: URL
        let volume, inode: UInt64
        let birth: Date
        let modified: Date
        let bytes: Int64
    }

    func receipt(_ candidate: URL) -> Receipt? {
        guard let url = accepted(candidate),
            let info = try? FileManager.default.attributesOfItem(atPath: url.path),
            let volume = (info[.systemNumber] as? NSNumber)?.uint64Value,
            let inode = (info[.systemFileNumber] as? NSNumber)?.uint64Value,
            let birth = info[.creationDate] as? Date, let modified = info[.modificationDate] as? Date,
            let bytes = (info[.size] as? NSNumber)?.int64Value,
            url.hasDirectoryPath || (bytes > 0 && Self.canReadRegularFile(url))
        else { return nil }
        return Receipt(url: url, volume: volume, inode: inode, birth: birth, modified: modified, bytes: bytes)
    }

    /// Access checks can pass on metadata alone. A real open must succeed
    /// before choosing a file over another representation of the same item.
    static func canReadRegularFile(_ source: URL) -> Bool {
        var prior = stat()
        guard local(source), lstat(source.path, &prior) == 0,
            prior.st_mode & S_IFMT == S_IFREG, prior.st_size > 0 else { return false }
        let fd = open(source.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var state = stat()
        return fstat(fd, &state) == 0 && state.st_mode & S_IFMT == S_IFREG && state.st_size > 0
            && state.st_ino == prior.st_ino && state.st_dev == prior.st_dev
    }

    static func local(_ url: URL) -> Bool {
        url.isFileURL && ["", "localhost"].contains(url.host?.lowercased() ?? "")
            && url.user == nil && url.password == nil && url.port == nil
            && url.path.hasPrefix("/") && !url.path.hasPrefix("//") && !url.path.contains("\0")
            && !url.pathComponents.contains("..") && ![".", ".."].contains(url.lastPathComponent)
    }

    /// Only a complete local path qualifies. Never evaluate shell syntax,
    /// resolve a network URL or interpret prose containing a path as a file.
    static func path(_ value: String) -> URL? {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains("\0") else { return nil }
        if text.count >= 2, let quote = text.first, (quote == "'" || quote == "\""), text.last == quote {
            text = String(text.dropFirst().dropLast())
        }
        if text.lowercased().hasPrefix("file:") {
            guard let url = URL(string: text), local(url) else { return nil }
            return url
        }
        if text.hasPrefix("~/") { text = (text as NSString).expandingTildeInPath }
        guard text.hasPrefix("/"), !text.hasPrefix("//") else { return nil }
        if text.contains("\\ "), !FileManager.default.fileExists(atPath: text) {
            text = text.replacingOccurrences(of: "\\ ", with: " ")
        }
        let url = URL(fileURLWithPath: text)
        return local(url) ? url : nil
    }

    static func weChat(_ source: URL) -> Bool {
        guard local(source) else { return false }
        // A user-created folder named 微信 alone is not an app container.
        let names = ["com.tencent.xinwechat", "com.tencent.wechat", "wechat files", "wechattemp", "xwechat_files"]
        for path in [source.path.lowercased(), source.resolvingSymlinksInPath().path.lowercased()] {
            if path.contains("/library/application support/wechat/") || path.contains("/library/caches/wechat/") {
                return true
            }
            if path.split(separator: "/").dropLast().contains(where: { part in
                names.contains(String(part)) || part.hasPrefix("xwechat_")
                    || part.hasSuffix(".com.tencent.xinwechat") || part.hasPrefix("com.tencent.xinwechat.")
            }) { return true }
        }
        return false
    }

    /// Chat clients can remove even a perfectly readable URL when the drag
    /// ends. Match both spellings because sandbox container roots may alias.
    static func transfer(_ source: URL, appHome: URL) -> Bool {
        guard local(source) else { return false }
        let home = appHome.resolvingSymlinksInPath().path.lowercased() + "/"
        let resolved = source.resolvingSymlinksInPath().path.lowercased()
        if resolved.hasPrefix(home + "station/") { return false }
        if weChat(source) { return true }
        for path in [source.path.lowercased(), resolved] {
            if path.contains("/library/caches/") || path.contains("/data/tmp/")
                || path.contains("/temporaryitems/") || path.contains("/com.tencent.qq/") { return true }
        }
        // App support may itself reside under a transient root during audits.
        if resolved.hasPrefix(home) { return false }
        let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path.lowercased() + "/"
        return resolved.hasPrefix(temporary) || resolved.hasPrefix("/private/tmp/")
            || resolved.hasPrefix("/private/var/tmp/") || resolved.hasPrefix("/private/var/folders/")
    }

    /// Only a freshly allocated import directory may be discarded, and
    /// rmdir will refuse to remove anything with contents.
    func discardEmptyStage() {
        guard UUID(uuidString: folder.lastPathComponent) != nil,
            folder.deletingLastPathComponent().lastPathComponent == "Temporary", owns(folder)
        else { return }
        _ = rmdir(folder.path)
    }

    /// Some providers allow ordinary reads while denying a filesystem clone
    /// or extended attributes. A real open of the original must still succeed.
    private func copyBytes(_ source: URL, to destination: URL, original: stat) throws {
        let fd = open(source.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let input = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? input.close() }
        func unchanged() -> Bool {
            var current = stat()
            return fstat(fd, &current) == 0 && current.st_mode & S_IFMT == S_IFREG
                && current.st_ino == original.st_ino && current.st_dev == original.st_dev
                && current.st_size == original.st_size && current.st_size > 0
                && current.st_mtimespec.tv_sec == original.st_mtimespec.tv_sec
                && current.st_mtimespec.tv_nsec == original.st_mtimespec.tv_nsec
        }
        guard unchanged(), owns(folder) else { throw CocoaError(.fileReadNoPermission) }
        let out = open(destination.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard out >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let output = FileHandle(fileDescriptor: out, closeOnDealloc: true)
        var written: Int64 = 0
        while written < original.st_size {
            let count = min(1_048_576, Int(original.st_size - written))
            try autoreleasepool {
                guard let chunk = try input.read(upToCount: count), !chunk.isEmpty else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                try output.write(contentsOf: chunk)
                written += Int64(chunk.count)
            }
        }
        try output.close()
        guard unchanged(), written == original.st_size else { throw CocoaError(.fileReadCorruptFile) }
    }

    /// Complete the snapshot during the grant. Only the app's private
    /// scratch file is renamed, never the source or an existing destination.
    func snapshot(_ source: URL,
                  copy: (URL, URL) throws -> Void = FileManager.default.copyItem(at:to:)) throws -> URL {
        var original = stat()
        guard Self.local(source), owns(folder), source.lastPathComponent != "/",
            lstat(source.path, &original) == 0,
            original.st_mode & S_IFMT == S_IFDIR || (original.st_mode & S_IFMT == S_IFREG && original.st_size > 0),
            !folder.resolvingSymlinksInPath().path.lowercased().hasPrefix(
                source.resolvingSymlinksInPath().path.lowercased() + "/")
        else { throw CocoaError(.fileReadNoPermission) }
        let directory = original.st_mode & S_IFMT == S_IFDIR
        let destination = folder.appendingPathComponent(source.lastPathComponent, isDirectory: directory)
        if directory {
            try copy(source, destination)
        } else {
            let draft = folder.appendingPathComponent(".partial-\(UUID())", isDirectory: false)
            func discardDraft() {
                // No recursion or symlink traversal, even if a writer failed.
                if let local = accepted(draft), !local.hasDirectoryPath { _ = unlink(local.path) }
            }
            defer { discardDraft() }
            do {
                try copy(source, draft)
            } catch {
                discardDraft()
                try copyBytes(source, to: draft, original: original)
            }
            var saved = stat(), fresh = stat()
            guard lstat(source.path, &fresh) == 0, fresh.st_dev == original.st_dev,
                fresh.st_ino == original.st_ino, fresh.st_size == original.st_size,
                fresh.st_mtimespec.tv_sec == original.st_mtimespec.tv_sec,
                fresh.st_mtimespec.tv_nsec == original.st_mtimespec.tv_nsec,
                accepted(draft) != nil, lstat(draft.path, &saved) == 0, saved.st_mode & S_IFMT == S_IFREG,
                saved.st_size == original.st_size, saved.st_ino != original.st_ino || saved.st_dev != original.st_dev,
                renamex_np(draft.path, destination.path, UInt32(RENAME_EXCL)) == 0
            else { throw CocoaError(.fileWriteUnknown) }
        }
        guard let result = receipt(destination)
        else { throw CocoaError(.fileWriteNoPermission) }
        return result.url
    }

    static func dragURLs(_ urls: [URL]) -> [URL] {
        urls.filter { $0.isFileURL && FileManager.default.fileExists(atPath: $0.path) }
    }
}

/// Look up the one dropped filename under a directory chosen by the user.
/// Only the names of account and month directories ever need enumeration.
enum StationWeChatLookup {
    struct Match {
        let id = UUID()
        let url: URL
        let bytes: Int64
        let modified: Date
        let exact: Bool
        let volume: UInt64
        let inode: UInt64

        func current() -> Bool {
            guard let fresh = StationWeChatLookup.inspect(url, bytes: bytes, exact: exact) else { return false }
            return fresh.volume == volume && fresh.inode == inode && fresh.modified == modified
        }
    }

    /// Use the kernel's no-symlink lookup, including for intermediate folders.
    /// Foundation may shorten /private/var or /private/tmp to their aliases.
    private static func native(_ url: URL) -> String {
        let path = url.path
        return path.hasPrefix("/var/") || path.hasPrefix("/tmp/") || path == "/var" || path == "/tmp"
            ? "/private" + path : path
    }

    private static func local(_ url: URL) -> Bool {
        StationDrop.local(url) && url.query == nil && url.fragment == nil && !url.pathComponents.contains(".")
    }

    private static func eligible(_ name: String) -> Bool {
        let lower = name.lowercased()
        return !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\0")
            && ![".dat", ".tmp", ".temp", ".part", ".partial", ".download", ".crdownload", ".downloading",
                 ".db", ".sqlite", ".sqlite3", "-wal", "-shm"].contains(where: { lower.hasSuffix($0) })
    }

    private static func inspect(_ url: URL, bytes: Int64?, exact: Bool) -> Match? {
        var before = stat(), after = stat()
        let path = native(url)
        guard local(url), eligible(url.lastPathComponent),
            fstatat(AT_FDCWD, path, &before, AT_SYMLINK_NOFOLLOW_ANY) == 0,
            before.st_mode & S_IFMT == S_IFREG, before.st_size > 0,
            bytes == nil || before.st_size == bytes,
            let metadata = try? URL(fileURLWithPath: path, isDirectory: false)
                .resourceValues(forKeys: [.nameKey, .isAliasFileKey, .contentModificationDateKey]),
            metadata.name == url.lastPathComponent, metadata.isAliasFile == false,
            let modified = metadata.contentModificationDate,
            StationDrop.canReadRegularFile(url),
            fstatat(AT_FDCWD, path, &after, AT_SYMLINK_NOFOLLOW_ANY) == 0,
            after.st_dev == before.st_dev, after.st_ino == before.st_ino, after.st_size == before.st_size,
            after.st_mtimespec.tv_sec == before.st_mtimespec.tv_sec,
            after.st_mtimespec.tv_nsec == before.st_mtimespec.tv_nsec
        else { return nil }
        return Match(url: url, bytes: before.st_size, modified: modified, exact: exact,
                     volume: UInt64(UInt32(bitPattern: before.st_dev)), inode: before.st_ino)
    }

    static func original(_ file: URL) -> Match? {
        inspect(file, bytes: nil, exact: true)
    }

    static func month(_ name: String) -> Bool {
        let chars = Array(name.utf8)
        guard chars.count == 7, chars[4] == 45,
            chars.enumerated().allSatisfy({ $0.offset == 4 || (48...57).contains($0.element) }),
            let number = Int(name.suffix(2)) else { return false }
        return (1...12).contains(number)
    }

    private static func children(_ directory: URL, where accept: (String) -> Bool, visit: (URL) -> Void) {
        let fd = open(native(directory), O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard fd >= 0 else { return }
        guard let stream = fdopendir(fd) else { close(fd); return }
        defer { closedir(stream) }
        while let entry = readdir(stream) {
            let kind = entry.pointee.d_type
            guard kind == DT_DIR || kind == DT_UNKNOWN else { continue }
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                String(validatingUTF8: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self))
            }
            guard let name, !name.hasPrefix("."), !name.contains("/"), accept(name) else { continue }
            visit(directory.appendingPathComponent(name, isDirectory: true))
        }
    }

    private static func account(_ components: [String]) -> String? {
        guard let index = components.lastIndex(where: { ["xwechat_files", "wechat files"].contains($0.lowercased()) }),
            index + 1 < components.count else { return nil }
        return components[index + 1]
    }

    /// Lexical containment is only a prerequisite. Every read still verifies
    /// the selected folder identity and rejects symlinks along the file path.
    static func covers(_ requested: URL, under root: URL) -> Bool {
        guard local(requested), local(root), root.path != "/", !requested.hasDirectoryPath,
              eligible(requested.lastPathComponent) else { return false }
        let base = native(root).split(separator: "/")
        let path = native(requested).split(separator: "/")
        return path.count > base.count && path.starts(with: base)
            && !path.dropFirst(base.count).contains(where: {
                $0.hasPrefix(".") || ["db_storage", "database", "databases"].contains($0.lowercased())
            })
    }

    static func find(_ requested: URL, under root: URL) throws -> [Match] {
        let name = requested.lastPathComponent
        guard local(requested), local(root), eligible(name), root.path != "/" else { return [] }
        let wanted = account(Array(requested.pathComponents.dropLast()))
        if let wanted, let selected = account(root.pathComponents), selected != wanted { return [] }

        var parent = stat(), source = stat()
        guard fstatat(AT_FDCWD, native(root), &parent, AT_SYMLINK_NOFOLLOW_ANY) == 0,
            parent.st_mode & S_IFMT == S_IFDIR,
            let owner = try? StationDrop(root) else { throw CocoaError(.fileReadNoPermission) }
        let known = fstatat(AT_FDCWD, native(requested), &source, AT_SYMLINK_NOFOLLOW_ANY) == 0
        if known {
            guard source.st_mode & S_IFMT == S_IFREG else { return [] }
            let raw = URL(fileURLWithPath: native(requested), isDirectory: false)
            if (try? raw.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile) == true { return [] }
        } else if errno == ELOOP { return [] }
        let bytes = known && source.st_size > 0 ? source.st_size : nil
        var results = [Match]()
        var visited = Set<String>()

        func candidate(_ directory: URL) {
            let url = directory.appendingPathComponent(name, isDirectory: false)
            guard visited.insert(native(url)).inserted,
                let found = inspect(url, bytes: bytes, exact: native(url) == native(requested)) else { return }
            let same = known && found.inode == source.st_ino && found.volume == UInt64(UInt32(bitPattern: source.st_dev))
            let match = Match(url: url, bytes: found.bytes, modified: found.modified,
                              exact: found.exact || same, volume: found.volume, inode: found.inode)
            if let index = results.firstIndex(where: { $0.volume == match.volume && $0.inode == match.inode }) {
                if found.exact { results[index] = match }
            } else { results.append(match) }
        }
        func months(_ directory: URL) {
            candidate(directory)
            children(directory, where: month, visit: candidate)
        }
        func inAccount(_ folder: URL) {
            candidate(folder)
            months(folder.appendingPathComponent("msg/file", isDirectory: true))
            months(folder.appendingPathComponent("FileStorage/File", isDirectory: true))
            candidate(folder.appendingPathComponent("temp/drag", isDirectory: true))
        }
        func accounts(_ folder: URL) {
            if let wanted {
                // Do not enumerate siblings when the drag identifies an account.
                let selected = folder.appendingPathComponent(wanted, isDirectory: true)
                var info = stat()
                guard fstatat(AT_FDCWD, native(selected), &info, AT_SYMLINK_NOFOLLOW_ANY) == 0,
                    info.st_mode & S_IFMT == S_IFDIR,
                    (try? selected.resourceValues(forKeys: [.nameKey]).name) == wanted else { return }
                inAccount(selected)
            } else { children(folder, where: { _ in true }, visit: inAccount) }
        }

        // A live drag may name a file several levels below the standard
        // folders. Check only that exact address, never list its siblings.
        // Compare complete components so a similarly named root cannot match.
        if known, covers(requested, under: root) {
            candidate(requested.deletingLastPathComponent())
        }
        candidate(root)
        switch root.lastPathComponent.lowercased() {
        case "xwechat_files", "wechat files": accounts(root)
        case "msg": months(root.appendingPathComponent("file", isDirectory: true))
        case "filestorage": months(root.appendingPathComponent("File", isDirectory: true))
        case "file": months(root)
        case "temp": candidate(root.appendingPathComponent("drag", isDirectory: true))
        case "drag": break
        case let leaf where month(leaf): break
        default:
            inAccount(root)
            if account(root.pathComponents) == nil {
                for path in ["xwechat_files", "WeChat Files", "Documents/xwechat_files", "Data/Documents/xwechat_files"] {
                    accounts(root.appendingPathComponent(path, isDirectory: true))
                }
            }
        }
        guard owner.owns(root) else { throw CocoaError(.fileReadNoPermission) }
        return results.sorted {
            if $0.exact != $1.exact { return $0.exact }
            if $0.modified != $1.modified { return $0.modified > $1.modified }
            return $0.url.path < $1.url.path
        }
    }
}
