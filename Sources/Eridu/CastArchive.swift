import Foundation
import CryptoKit

/// Version 1 contains only already-encoded images, frame data and JSON.
/// A pinned manifest authenticates filenames and sizes *before* any extraction.
/// Each body is verified as it is streamed. Never execute any code from a pack.
enum CastArchive {
    static let manifestID = "9eac32ea8b5571dd54176c579958ecaf4c6e7a72f1f6fcb7a38ebb6dc3f51a94"
    static let ext = "eridupack"
    static let installation = appHome.standardizedFileURL.resolvingSymlinksInPath().appendingPathComponent("CastLibraries", isDirectory: true)
        .appendingPathComponent("Cast8-" + String(manifestID.prefix(16)), isDirectory: true)
    static func install(_ url: URL, progress: (Double) -> Void) throws -> URL {
        try MediaArchive.visual.install(url, progress: progress)
    }
}

enum VoiceArchive {
    static let manifestID = "175c86ec4ceda89294d86ec2d0849d398dbb0fd3fe741ca712eb4751908ab0ae"
    static let ext = "eriduvoice"
    static let installation = appHome.standardizedFileURL.resolvingSymlinksInPath()
        .appendingPathComponent("VoiceLibraries", isDirectory: true)
        .appendingPathComponent("Voice8-" + String(manifestID.prefix(16)), isDirectory: true)
    static func install(_ url: URL, progress: (Double) -> Void) throws -> URL {
        try MediaArchive.voice.install(url, progress: progress)
    }
}

enum MediaArchive: CaseIterable {
    case visual, voice
    var ext: String { self == .voice ? VoiceArchive.ext : CastArchive.ext }
    var installation: URL { self == .voice ? VoiceArchive.installation : CastArchive.installation }
    var manifestID: String { self == .voice ? VoiceArchive.manifestID : CastArchive.manifestID }
    var title: String { self == .voice ? "语音包" : "八人包" }
    var space: String { self == .voice ? "1.6 GB" : "2 GB" }

    static func type(of url: URL) -> Self? {
        guard url.isFileURL else { return nil }
        return allCases.first { $0.ext == url.pathExtension.lowercased() }
    }

    private struct Entry: Decodable {
        let path: String
        let size: Int
        let digest: String
    }

    private func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    private func read(_ count: Int, from file: FileHandle) throws -> Data {
        guard let data = try file.read(upToCount: count), data.count == count else {
            throw KitError("文件未下载完整，请重新下载八人资源包。")
        }
        return data
    }

    private func directory(_ dir: URL) throws {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard dir.standardizedFileURL.resolvingSymlinksInPath().path == dir.standardizedFileURL.path else {
            throw KitError("请勿在资源库路径中使用符号链接。")
        }
    }

    func install(_ url: URL, progress: (Double) -> Void) throws -> URL {
        guard url.pathExtension.lowercased() == ext, ordinaryAsset(url, upTo: 2_147_483_647) else {
            throw KitError("请选择已完整下载的 .\(ext) 文件。")
        }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let length = try file.seekToEnd()
        try file.seek(toOffset: 0)
        let header = try read(12, from: file)
        let size = header.suffix(4).reduce(0) { ($0 << 8) + Int($1) }
        guard header.prefix(8) == Data((self == .voice ? "NEVOIC01" : "NECAST01").utf8), (2...4_194_304).contains(size) else {
            throw KitError("这不是可识别的新艾利都资源包。")
        }
        let index = try read(size, from: file)
        guard hex(SHA256.hash(data: index)) == manifestID else {
            throw KitError("资源清单不匹配，请使用与此版本配套的\(title)。")
        }
        let entries = try JSONDecoder().decode([Entry].self, from: index)
        var seen = Set<String>()
        let formats = Set(self == .voice ? ["json", "m4a"] : ["png", "jpg", "webp", "frames", "json"])
        for item in entries {
            guard (1..<536_870_912).contains(item.size),
                  seen.insert(item.path.lowercased()).inserted,
                  item.path.components(separatedBy: "/").allSatisfy(validLeaf),
                  !item.path.contains("\\"), formats.contains((item.path as NSString).pathExtension)
            else { throw KitError("资源包中存在无效条目。") }
        }
        let total = entries.reduce(0) { $0 + $1.size }
        guard length == UInt64(12 + size + total) else { throw KitError("文件长度与清单不符，请检查下载。") }
        let parent = installation.deletingLastPathComponent()
        try directory(parent)
        let existing = fm.fileExists(atPath: installation.path)
        let staging = parent.appendingPathComponent(".import-" + UUID().uuidString, isDirectory: true)
        if !existing {
            if let cap = try? parent.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
               let available = cap.volumeAvailableCapacityForImportantUsage, available < Int64(total + entries.count * 4096 + 16_777_216) {
                throw KitError("可用空间不足，请为\(title)留出至少 \(space)。")
            }
            try directory(staging)
        }
        defer { if !existing { try? fm.removeItem(at: staging) } }
        var processed = 0, last = -1
        let target = existing ? installation : staging
        progress(0)
        var prepared = Set<String>()
        for item in entries {
            try autoreleasepool {
                let path = target.appendingPathComponent(item.path)
                let output: FileHandle
                if existing {
                    // Check the installed copy as well as the incoming bytes. Never overwrite user edits.
                    guard path.resolvingSymlinksInPath().path == path.path,
                          ordinaryAsset(path, upTo: item.size) else { throw damagedInstallation }
                    output = try FileHandle(forReadingFrom: path)
                } else {
                    let folder = path.deletingLastPathComponent()
                    if prepared.insert(folder.path).inserted { try directory(folder) }
                    guard fm.createFile(atPath: path.path, contents: nil, attributes: [.posixPermissions: 0o600])
                    else { throw KitError("无法在应用数据目录创建资源文件。") }
                    output = try FileHandle(forWritingTo: path)
                }
                defer { try? output.close() }
                var left = item.size, hash = SHA256()
                while left > 0 {
                    // FileHandle can return autoreleased NSData. Release each chunk
                    // before reading the next, even on a long-lived worker queue.
                    let count = try autoreleasepool { () throws -> Int in
                        let data = try read(min(left, 1_048_576), from: file)
                        hash.update(data: data)
                        if existing {
                            guard try output.read(upToCount: data.count) == data else { throw damagedInstallation }
                        } else {
                            try output.write(contentsOf: data)
                        }
                        return data.count
                    }
                    left -= count
                    processed += count
                    let percent = processed * 100 / total
                    if percent != last {
                        last = percent
                        progress(Double(processed) / Double(total))
                    }
                }
                guard hex(hash.finalize()) == item.digest else {
                    throw KitError("资源内容校验失败，已保留原角色库。请重新下载。")
                }
            }
        }
        if self == .voice {
            guard entries.count == 14_979, roster.allSatisfy({ actor in
                ordinaryAsset(target.appendingPathComponent("Packs/\(actor)/voices.json"), upTo: 24 << 20)
            }) else { throw KitError("八位角色的语音索引不完整。") }
        } else if LocalLibrary.characters(in: target).count != roster.count {
            throw KitError("八位伙伴的清单或立绘不完整。")
        }
        if !existing { try fm.moveItem(at: staging, to: installation) }
        return installation
    }

    private var damagedInstallation: KitError {
        KitError("本机已装的资源与导入文件不同，未覆盖已有内容。请检查下载，或将应用数据中的 \(installation.deletingLastPathComponent().lastPathComponent) 文件夹移出备份后重试。")
    }
}
