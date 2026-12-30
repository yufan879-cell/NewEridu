import Darwin
import Foundation

/// Operations on user files. No shelf mutations or dialogs happen here.
enum StationFileOps {
    private enum Failure: String, LocalizedError {
        case name = "请填写有效的文件名，不能使用斜杠、冒号、控制字符或路径。"
        case folder = "请选择可写的本地文件夹，不能使用替身或符号链接。"
        case protected = "此位置受保护，请将文件复制到普通文件夹后操作。"
        case source = "原件已变化、不可用或受保护，请刷新后重新选择。"
        case collision = "已有同名文件或文件夹，请换一个名称。"
        case recursive = "不能把文件夹放进自身或其子文件夹。"
        case volume = "不能跨磁盘直接移动，请先复制并确认副本完整。"
        case space = "目标磁盘空间不足。"
        case copy = "复制未完成，请检查文件读取权限和目标磁盘空间。"
        case write = "无法写入，请检查目录权限和磁盘状态。"
        var errorDescription: String? { rawValue }

        static func from(_ code: Int32) -> Failure {
            switch code {
            case EEXIST, ENOTEMPTY: return .collision
            case EXDEV: return .volume
            case ENAMETOOLONG: return .name
            case ENOSPC, EDQUOT: return .space
            default: return .write
            }
        }
    }

    private static func validate(_ name: String) throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            ![".", "..", ".trash", ".trashes"].contains(name.lowercased()),
            !name.contains("/"), !name.contains(":"),
            name.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw Failure.name }
    }

    private static func path(_ url: URL) -> String { url.resolvingSymlinksInPath().path.lowercased() }
    private static func within(_ child: String, _ base: String) -> Bool {
        child == base || child.hasPrefix(base + "/")
    }

    // Read access to a chat attachment or temporary copy does not grant
    // permission to move it, or to write into the provider's directory.
    private static func checkLocation(_ url: URL, writing: Bool) throws {
        let location = path(url)
        guard !["/", "/users", "/volumes", "/private", "/private/var"].contains(location),
            !["/system", "/library", "/usr", "/bin", "/sbin", "/dev", "/opt", "/private/etc",
              "/private/var/db", "/applications"].contains(where: { within(location, $0) }),
            !location.split(separator: "/").contains(where: { $0 == ".trash" || $0 == ".trashes" })
        else { throw Failure.protected }
        guard writing else { return }
        let home = path(appHome)
        #if STATION_VERIFY
        let internalPath = within(location, home + "/station")
        #else
        let internalPath = within(location, home) && !within(location, home + "/转换结果")
        #endif
        guard !internalPath, !StationDrop.weChat(url.appendingPathComponent("item", isDirectory: false))
        else { throw Failure.protected }
    }

    /// Pin the directory for the final syscall. Resolve only the standard
    /// macOS /tmp and /var aliases accepted by StationTrashTarget.direct.
    private static func withFolder(_ directory: URL, _ work: (Int32, stat) throws -> URL) throws -> URL {
        guard StationTrashTarget.direct(directory) else { throw Failure.folder }
        try checkLocation(directory, writing: true)
        // Foundation can shorten /private/var back to /var after resolution.
        // Keep the prefix explicit for O_NOFOLLOW_ANY and never resolve a
        // second, potentially replaced path between validation and open.
        let raw = directory.path
        let native = raw.hasPrefix("/var/") || raw.hasPrefix("/tmp/") ? "/private" + raw : raw
        let fd = open(native, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard fd >= 0 else { throw Failure.folder }
        defer { close(fd) }
        var info = stat(), fresh = stat()
        guard fstat(fd, &info) == 0, lstat(directory.path, &fresh) == 0,
            info.st_dev == fresh.st_dev, info.st_ino == fresh.st_ino,
            info.st_mode & 0o222 != 0, access(directory.path, W_OK | X_OK) == 0
        else { throw Failure.folder }
        return try work(fd, info)
    }

    static func makeFolder(in directory: URL, name: String) throws -> URL {
        try validate(name)
        return try withFolder(directory) { fd, _ in
            guard mkdirat(fd, name, 0o755) == 0 else { throw Failure.from(errno) }
            return directory.appendingPathComponent(name, isDirectory: true)
        }
    }

    static func relocate(_ item: StationItem, to directory: URL, name: String? = nil) throws -> URL {
        let source = item.url
        let leaf = name ?? source.lastPathComponent
        try validate(leaf)
        let cache = appHome.appendingPathComponent("Station/Temporary", isDirectory: true)
        guard item.kind != .temporary, !item.protected, let target = StationTrashTarget(item, cache: cache)
        else { throw Failure.source }
        try checkLocation(source, writing: true)
        if item.directory && within(path(directory), path(source)) { throw Failure.recursive }
        let parent = source.deletingLastPathComponent()
        return try withFolder(directory) { destination, folder in
            try withFolder(parent) { origin, _ in
                var file = stat()
                guard target.unchanged(cache: cache),
                    fstatat(origin, source.lastPathComponent, &file, AT_SYMLINK_NOFOLLOW) == 0,
                    file.st_ino == target.inode, UInt64(bitPattern: Int64(file.st_dev)) == target.disk
                else { throw Failure.source }
                guard file.st_dev == folder.st_dev else { throw Failure.volume }
                // Do not fall back to a copy-and-remove across volumes.
                guard renameatx_np(origin, source.lastPathComponent, destination, leaf, UInt32(RENAME_EXCL)) == 0
                else { throw Failure.from(errno) }
                return directory.appendingPathComponent(leaf, isDirectory: item.directory)
            }
        }
    }

    static func copy(_ url: URL, to directory: URL) throws -> URL {
        var original = stat()
        guard StationDrop.local(url), url.query == nil, url.fragment == nil,
            lstat(url.path, &original) == 0,
            original.st_mode & S_IFMT == S_IFDIR || original.st_mode & S_IFMT == S_IFREG,
            StationTrashTarget.direct(url) || (StationDrop.weChat(url) && StationTrashTarget.direct(url.resolvingSymlinksInPath()))
        else { throw Failure.source }
        let isFolder = original.st_mode & S_IFMT == S_IFDIR
        let name = url.lastPathComponent
        try validate(name)
        try checkLocation(url, writing: false)
        if isFolder && within(path(directory), path(url)) { throw Failure.recursive }
        return try withFolder(directory) { destination, _ in
            // Stage once on the destination volume. A name collision during
            // a large transfer only retries the exclusive publication step.
            let scratch = ".station-\(UUID())"
            let stageURL = directory.appendingPathComponent(scratch, isDirectory: true)
            guard mkdirat(destination, scratch, 0o700) == 0 else { throw Failure.from(errno) }
            defer { _ = unlinkat(destination, scratch, AT_REMOVEDIR) }
            guard let stage = try? StationDrop(stageURL) else { throw Failure.folder }
            return try withFolder(stageURL) { staging, _ in
                var published = false
                defer {
                    if !published, stage.owns(stageURL) { try? FileManager.default.removeItem(at: stageURL) }
                }
                do {
                    if !isFolder && original.st_size == 0 {
                        // StationDrop rejects zero-byte drag placeholders, but
                        // a user's existing empty document is a valid file.
                        try FileManager.default.copyItem(at: url, to: stageURL.appendingPathComponent(name, isDirectory: false))
                    } else {
                        _ = try stage.snapshot(url)
                    }
                } catch { throw Failure.copy }
                var fresh = stat(), saved = stat()
                guard stage.owns(stageURL), lstat(url.path, &fresh) == 0,
                    fresh.st_dev == original.st_dev, fresh.st_ino == original.st_ino,
                    fresh.st_size == original.st_size,
                    fresh.st_mtimespec.tv_sec == original.st_mtimespec.tv_sec,
                    fresh.st_mtimespec.tv_nsec == original.st_mtimespec.tv_nsec,
                    fstatat(staging, name, &saved, AT_SYMLINK_NOFOLLOW) == 0,
                    saved.st_mode & S_IFMT == original.st_mode & S_IFMT,
                    isFolder || (saved.st_size == original.st_size && saved.st_nlink == 1)
                else { throw Failure.copy }

                let suffix = isFolder || url.pathExtension.isEmpty ? "" : "." + url.pathExtension
                let stem = name.dropLast(suffix.count)
                for index in 1...10000 {
                    let leaf = index == 1 ? name : "\(stem) \(index)\(suffix)"
                    if renameatx_np(staging, name, destination, leaf, UInt32(RENAME_EXCL)) == 0 {
                        published = true
                        return directory.appendingPathComponent(leaf, isDirectory: isFolder)
                    }
                    let error = Failure.from(errno)
                    if error != .collision { throw error }
                }
                throw Failure.collision
            }
        }
    }
}
