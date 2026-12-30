import Foundation

/// Independent from the selected artwork and from the user's VoiceLibrary recordings.
/// The main thread swaps all indexes, audio lookups and motion cues as one snapshot.
enum VoiceLibrary {
    struct Catalog {
        let lines: [VoiceLine]
        private let directory: URL
        private let names: [String: String]

        init(_ root: URL, actor: String) throws {
            directory = root.appendingPathComponent("Audio/" + actor, isDirectory: true)
            let index = root.appendingPathComponent("Packs/" + actor + "/voices.json")
            guard directory.resolvingSymlinksInPath().path == directory.path,
                  (try? directory.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true,
                  index.resolvingSymlinksInPath().path == index.path, ordinaryAsset(index, upTo: 24 << 20)
            else { throw KitError("找不到" + actor + "的录音目录或语音索引。") }

            lines = try Voice.importedLines(Data(contentsOf: index), actor: actor)
            var files = [String: String]()
            for line in lines {
                guard line.id.utf8.count == 24, line.id.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
                else { throw VoiceError.config }
                for locale in Voice.locales {
                    guard let clip = line[locale] else { continue }
                    // Never derive a path from an edited subtitle, a workshop ID or another speaker.
                    guard !clip.path.hasPrefix("@"), clip.path.hasSuffix(".wav"), files[clip.path] == nil
                    else { throw VoiceError.config }
                    files[clip.path] = line.id + "-" + locale + ".m4a"
                }
            }
            names = files
        }

        func file(_ clip: VoiceClip) -> URL? {
            guard let name = names[clip.path] else { return nil }
            let file = directory.appendingPathComponent(name)
            guard file.resolvingSymlinksInPath().path == file.path,
                  ordinaryAsset(file, upTo: 1_073_741_824) else { return nil }
            return file
        }
    }

    struct Metadata {
        typealias PoseMap = [String: [String: [String: [String]]]]
        let variants: [String: String]
        let poses: PoseMap
        let labels: PoseMap

        init(_ root: URL) {
            func read<T: Decodable>(_ name: String) -> T? {
                let url = root.appendingPathComponent(name)
                guard ordinaryAsset(url, upTo: 256 << 10), let data = try? Data(contentsOf: url) else { return nil }
                return try? JSONDecoder().decode(T.self, from: data)
            }
            variants = read("VoiceVariants.json") ?? [:]
            var map = PoseMap()
            for file in ["TrioVoiceCues.json", "MotionVoiceCues.json"] {
                if let cues: PoseMap = read(file) {
                    map.merge(cues, uniquingKeysWith: { first, _ in first })
                }
            }
            poses = map
            labels = map.mapValues { cues in
                var result = [String: [String: [String]]]()
                for label in cues.keys.sorted() {
                    guard let byLanguage = cues[label] else { continue }
                    for (locale, ids) in byLanguage {
                        for id in ids { result[locale, default: [:]][id, default: []].append(label) }
                    }
                }
                return result
            }
        }
    }

    private struct Connection {
        let root: URL
        let catalogs: [String: Catalog]
        let metadata: Metadata

        init(_ directory: URL) throws {
            let expected = VoiceArchive.installation.standardizedFileURL
            let home = appHome.standardizedFileURL.resolvingSymlinksInPath()
            guard directory.isFileURL, directory.standardizedFileURL.path == expected.path,
                  expected.path.hasPrefix(home.path + "/"), expected.path.utf8.count <= 8192,
                  expected.resolvingSymlinksInPath().path == expected.path
            else { throw KitError("请选择社区版已校验的本地语音包。") }
            root = expected
            var all = [String: Catalog]()
            for actor in roster { all[actor] = try Catalog(expected, actor: actor) }
            catalogs = all
            metadata = Metadata(expected)
        }
    }

    private static let location = appHome.appendingPathComponent("voice-library.path")
    private static var active: Connection? = {
        guard ordinaryAsset(location, upTo: 8192),
              let path = try? String(contentsOf: location, encoding: .utf8),
              path == VoiceArchive.installation.standardizedFileURL.path else { return nil }
        return try? Connection(VoiceArchive.installation)
    }()
    @LibraryCached private static var fallback = Metadata(resources)
    static var root: URL? { active?.root }
    static var metadata: Metadata { active?.metadata ?? fallback }
    static func catalog(_ actor: String) -> Catalog? { active?.catalogs[actor] }

    static func activateImported(_ root: URL) throws {
        guard Thread.isMainThread else { throw KitError("请在主线程切换语音包。") }
        let next = try Connection(root)
        try next.root.path.write(to: location, atomically: true, encoding: .utf8)
        active = next
        Voice.shared.invalidateLibrary()
    }

    static func disconnect() throws {
        guard Thread.isMainThread else { throw KitError("请在主线程断开语音包。") }
        if fm.fileExists(atPath: location.path) {
            guard ordinaryAsset(location, upTo: 8192) else { throw VoiceError.config }
            try fm.removeItem(at: location)
        }
        active = nil
        Voice.shared.invalidateLibrary()
    }
}
