import AVFoundation
import Foundation
import SwiftUI

/// Source groups reported by the recording manifests. The wardrobe can *prefer*
/// one group without changing the language or overriding explicit event bindings.
enum RemielleSource: String, CaseIterable {
    case standard = "remielle"
    case black = "RemielleBlack"
    case summer = "SwimsuitRemielle"
    var title: String {
        switch self {
        case .standard: return "本体"
        case .black: return "Black"
        case .summer: return "泳装"
        }
    }
    static func match(_ path: String, locale: String? = nil) -> Self? {
        let p = path.split(separator: "/", omittingEmptySubsequences: false)
        guard p.count == 4, p[0] == "蕾米埃尔·丹", p[1] == "语音",
            p[3].hasSuffix(".wav") && !p[3].hasPrefix(".") else { return nil }
        return allCases.first { source in
            let group = String(p[2])
            return (locale == nil || locale == "zh") && group == source.rawValue + "-中文"
                || (locale == nil || locale == "ja") && group == source.rawValue + "-日语"
        }
    }
}

/// Each entry represents a single game event, not an ordinal in a localized file list.
struct VoiceClip: Codable, Hashable {
    var path: String
    var text: String
    var seconds: Double
    var rms: Double = 0
    var peak: Double = 0
    /// Kept for old exports, source archives and filename searches. Never accept arbitrary fallback paths.
    var originalName: String? = nil
    var captionSource: String? = nil
    var archiveText: String? = nil

    var originalPath: String? {
        guard !path.hasPrefix("@"), let originalName, (5...52).contains(originalName.utf8.count),
              originalName.hasSuffix(".wav"),
              originalName.dropLast(4).allSatisfy({ $0.isASCII && ($0.isHexDigit || $0 == "-") }) else { return nil }
        return ((path as NSString).deletingLastPathComponent as NSString).appendingPathComponent(originalName)
    }
    var fileName: String { (path as NSString).lastPathComponent }
    var isSound: Bool { captionSource == "声音" }
    /// Skip stand-alone gasps, laughter and vocal warm-ups in autonomous dialogue.
    var isDialogue: Bool {
        guard !isSound, seconds >= 0.6 else { return false }
        let filler = "嗯哦唔呃诶啊欸哎哼嘿呀耶哇哈嗬呵哟喔呜噢嘻嘶呐呦咦呼咳唉嘘咿嘤嗷あぁいぃうぅえぇおぉんふはひへほっーハアァッイウエオフヘホン"
        return text.contains { ($0.isLetter || $0.isNumber) && !filler.contains($0) }
    }
}

struct VoiceLine: Codable, Identifiable, Hashable {
    var id: String
    var source: String
    var kind: String
    var tags: [String]
    var zh: VoiceClip?
    var ja: VoiceClip?

    subscript(_ locale: String) -> VoiceClip? {
        get { locale == "ja" ? ja : (locale == "zh" ? zh : nil) }
        set { if locale == "ja" { ja = newValue } else if locale == "zh" { zh = newValue } }
    }

    var title: String {
        for value in [zh?.text, ja?.text, source, zh?.path, ja?.path].compactMap({ $0 }) where !value.isEmpty {
            return (value.contains("/") && value.hasSuffix(".wav")) ? (value as NSString).lastPathComponent : value
        }
        return id
    }

    var isEgg: Bool { tags.contains("讨厌") }
    // Some localizations share an event ID but record different lines or cuts.
    // Keep bookmarks and both takes together, without passing one off as the other's subtitle.
    var captionNote: String? {
        guard let zh, let ja else { return nil }
        if zh.isSound != ja.isSound { return "声音不同" }
        return VoiceLibrary.metadata.variants[source]
    }
    var sourceGroup: RemielleSource? {
        zh.flatMap { RemielleSource.match($0.path) } ?? ja.flatMap { RemielleSource.match($0.path) }
    }
    var category: String {
        [
            "Accompany": "陪伴", "Galgame": "剧情对话", "Ongoing": "场景", "Cinema": "演出",
            "Level": "关卡", "char": "角色", "Chat": "闲谈", "ChatPlus": "特别对话", "TL": "过场",
            "VoiceOnly": "对白", "Comic": "漫画", "custom": "我的录音",
        ][kind] ?? (kind.isEmpty ? "未分类" : kind)
    }

    func matches(_ term: String) -> Bool {
        if term.isEmpty { return true }
        return [zh?.text, ja?.text, zh?.path, ja?.path, zh?.originalName, ja?.originalName, source, category, id, tags.joined(separator: " ")]
            .compactMap { $0 }.contains { $0.localizedCaseInsensitiveContains(term) }
    }
}

private struct VoiceIndex: Codable {
    var version: Int = 1
    var speaker: String
    var items: [VoiceLine]
    /// Optional defaults accompanying an exported user pack. Keys are locale:event.
    var bindings: [String: String]? = nil
}

private struct VoiceHistory: Codable {
    var id: String
    var locale: String
    var date: Date
}

private struct VoiceProfile: Codable {
    var volume: Double = 1
    var frequency: Int = 2
    /// Optional to preserve preferences written before 0.20.
    var livelyStarsOnly: Bool? = nil
    var stars: Set<String> = []
    var denied: Set<String> = []
    var history: [VoiceHistory] = []
    var bindings: [String: String] = [:]
    var edits: [String: VoiceLine] = [:]
}

private struct VoiceSettings: Codable {
    var version: Int = 1
    var language = "zh"
    var muted = false
    var volume: Double = 0.7
    var effectsVolume: Double = 0.5
    var balance = true
    var silent = false
    var captions = "zh"
    var profiles = [String: VoiceProfile]()
}

enum VoiceError: LocalizedError {
    case resource, duplicate, config, invalid, importError, occupied
    var errorDescription: String? {
        switch self {
        case .resource: return "录音不可用。请核对素材目录、音频文件和读取权限。"
        case .duplicate: return "语音索引中有重复项目，已停用这份索引。"
        case .config: return "语音配置版本不受支持，原配置已保留。"
        case .invalid: return "录音格式或长度无效，请检查后再导入。"
        case .importError: return "导入失败。请检查音频格式、可用空间和读取权限。"
        case .occupied: return "已保留该语言的原声。新录音可作为独立项目导入。"
        }
    }
}

/// Accessed on the application main thread. The audio player is shared by all overlay windows.
final class Voice: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = Voice()
    static let frequencies = ["完全安静", "仅互动", "偶尔说话", "正常陪伴", "经常说话"]
    static let events = [
        "初次见面", "启动问候", "早晨", "中午", "晚上", "深夜", "点击", "连续点击", "摸头",
        "拎起", "生气", "开心", "害羞", "休息", "工作", "文件接收", "转换完成", "学习完成",
        "失败", "告别", "节日", "专属彩蛋", "捉虫", "闲聊",
    ]
    static let locales = ["zh", "ja"]
    static let subtitleNames = ["zh": "中文", "ja": "日文", "match": "跟随配音", "both": "中日双语", "none": "关闭字幕"]
    static let audioExtensions = Set(["wav", "wave", "aif", "aiff", "caf", "m4a", "mp3", "aac", "flac", "mp4"])
    private let cache = NSCache<NSString, VoiceCollection>()
    private var player: AVAudioPlayer?
    // Poll only the currently decoded stream. Neither a microphone nor a second decoder is used.
    private var measuredAt = -Double.infinity
    private var magnitude = 0.0
    private(set) var playbackGeneration: UInt64 = 0

    /// Read from the render tick. A user volume of zero still gives the pre-fader speech envelope.
    func speechLevel(for name: String) -> Double {
        if !blocked && !muted && !silent && AISpeaker.shared.actor == name { return AISpeaker.shared.level(name) }
        guard nowActor == name, !blocked, !muted, !silent, let player, player.isPlaying else { return 0 }
        let time = ProcessInfo.processInfo.systemUptime
        guard time - measuredAt >= 1.0 / 60.0 else { return magnitude }
        measuredAt = time
        player.updateMeters()
        var decibels = -160.0
        for channel in 0..<min(2, player.numberOfChannels) {
            let level = Double(player.averagePower(forChannel: channel))
            if level.isFinite { decibels = max(level, decibels) }
        }
        // Power in dBFS is logarithmic. Gate the room floor below -46 dB and keep
        // the loudest syllables dynamic up to -9 dB. AVAudioPlayer already smooths peaks.
        let normalized = Self.unit((decibels + 46) / 37)
        magnitude = normalized * normalized
        return magnitude
    }

    /// User-defined packs can embed audio or reuse an explicitly exported source.
    /// Built-in packs have a fixed speaker, source directory, and language subdirectory.
    private static let origins: [String: (folder: String, speaker: String)] = [
        "星见雅": ("星见雅", "miyabi"), "仪玄": ("仪玄", "yixuan"), "叶瞬光": ("叶瞬光", "yeshunguang"),
        "大挽昼": ("艾尔妲·挽星", "adultsunbringer"), "中挽昼": ("林赛恩·挽星", "lindveinteensunbringer"),
        "小挽昼": ("德蕾琪娜·挽星", "draykinalittlesunbringer"), "千夏": ("千夏", "sunna"),
        "蕾米埃尔": ("蕾米埃尔·丹", "remielle")
    ]

    private static func allowed(_ clip: VoiceClip, actor: String?, locale: String?) -> Bool {
        guard clip.seconds > 0, clip.seconds < 86400, clip.path.utf8.count < 1024,
            !clip.path.contains("\0"), !clip.path.contains(":"),
            audioExtensions.contains((clip.path as NSString).pathExtension.lowercased()) else { return false }
        let parts = clip.path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") }) else { return false }
        if parts.first == "@library" { return parts.count == 2 }
        if parts.first == "@pack" { return (2...6).contains(parts.count) }
        if parts.count == 4, parts[0] == "蕾米埃尔·丹" {
            if let actor, let expected = origins[actor], expected.folder != parts[0] { return false }
            return RemielleSource.match(clip.path, locale: locale) != nil
        }
        guard parts.count == 3 else { return false }
        if let actor, let expected = origins[actor], parts[0] != expected.folder { return false }
        if locale == "zh" { return parts[1].hasPrefix("中文语音") }
        if locale == "ja" { return parts[1].hasPrefix("日文语音") }
        return parts[1].hasPrefix("中文语音") || parts[1].hasPrefix("日文语音")
    }

    private static func belongs(_ row: VoiceLine, to actor: String?, fromDisk: Bool = false) -> Bool {
        guard !row.id.isEmpty, row.id.utf8.count < 256, row.zh != nil || row.ja != nil else { return false }
        for locale in locales {
            guard let clip = row[locale] else { continue }
            // An exported package must use its own @pack copies for user-imported recordings.
            if fromDisk, clip.path.hasPrefix("@library/") { return false }
            guard allowed(clip, actor: actor, locale: locale) else { return false }
        }
        return true
    }

    static func importedLines(_ data: Data, actor: String) throws -> [VoiceLine] {
        let index = try JSONDecoder().decode(VoiceIndex.self, from: data)
        guard let origin = origins[actor], index.speaker == actor || index.speaker.lowercased() == origin.speaker,
              index.version == 1, (1...30_000).contains(index.items.count),
              Set(index.items.map(\.id)).count == index.items.count,
              index.items.allSatisfy({ belongs($0, to: actor, fromDisk: true) })
        else { throw VoiceError.config }
        return index.items
    }

    private var lastOrdinary = Date.distantPast
    private var lastIdle = [String: Date]()
    private var activeEgg = false
    private enum Playback { case response, preview, idle, lively }
    private var playback: Playback = .response
    private var ambient: Bool { playback == .idle || playback == .lively }
    private(set) var captionSeconds = 0.0

    func progress(_ name: String) -> Double? {
        guard nowActor == name, let player, player.duration > 0 else { return nil }
        return Self.unit(player.currentTime / player.duration)
    }
    private var lastResponse = [String: Double]()
    /// Set by the desktop. Explicit collection previews are separate from pet reactions.
    var allowsReaction: (String) -> Bool = { _ in true }
    private var restoring = false
    private var canPersist = true
    private var indexErrors = [String: String]()
    private var catalogBindings = [String: [String: String]]()
    private var saveTask: DispatchWorkItem?
    private var prefsURL: URL { appHome.appendingPathComponent("voice-preferences.json") }
    private var library: URL { appHome.appendingPathComponent("VoiceLibrary", isDirectory: true) }
    var onCaption: (String, String) -> Void = { _, _ in }
    var preferredSource: () -> RemielleSource? = { nil }
    var blocked = false { didSet { if blocked { stop() } } }

    @Published var language = "zh" {
        didSet {
            if !restoring && oldValue != language { stop(); if !isAudit && language != "zh" { AIHub.shared.silence() } }
            changed()
        }
    }
    @Published var muted = false {
        didSet {
            if !restoring && muted { stop(); if !isAudit { AIHub.shared.silence() } }
            changed()
        }
    }
    @Published var volume: Double = 0.7 {
        didSet {
            guard !restoring else { return }
            updateVolume()
            AISpeaker.shared.volume = Float(outputVolume(AISpeaker.shared.actor))
            changed()
        }
    }
    @Published var effectsVolume: Double = 0.5 { didSet { changed() } }
    @Published var balance = true {
        didSet {
            updateVolume()
            changed()
        }
    }
    @Published var silent = false {
        didSet {
            if !restoring && silent { stop(); if !isAudit { AIHub.shared.silence() } }
            changed()
        }
    }
    @Published var captions = "zh" { didSet { changed() } }
    @Published private var profiles = [String: VoiceProfile]() { didSet { changed() } }
    @Published private(set) var nowPlaying: String?
    @Published private(set) var nowActor: String?
    @Published private(set) var nowLocale: String?
    @Published private(set) var status = ""
    @Published private(set) var indexRevision = 0
    @Published private(set) var checking = false
    @Published private(set) var diagnosis = ""
    private var activeClip: VoiceClip?
    private var checkID = UUID()
    private var checkResults = [String: String]()
    private var checkTask: DispatchWorkItem?

    private override init() {
        super.init()
        cache.countLimit = Self.origins.count
        restorePreferences()
        NotificationCenter.default.addObserver(
            self, selector: #selector(flush),
            name: NSApplication.willTerminateNotification, object: nil)
    }

    // Only a live import/reset may need to update an existing AI playback session.
    // The initial read must not construct AIHub or re-enter the room singleton.
    func reload() {
        restorePreferences()
        AISpeaker.shared.volume = Float(outputVolume(AISpeaker.shared.actor))
        if !isAudit && (muted || silent || language != "zh") { AIHub.shared.silence() }
    }

    // Keep unsaved volume, language, bookmarks and custom recordings when
    // switching artwork libraries. An empty or missing catalog is valid.
    func invalidateLibrary() {
        resetLibraryCache()
        indexRevision &+= 1
    }

    private func resetLibraryCache() {
        cancelCheck()
        stop()
        cache.removeAllObjects()
        indexErrors.removeAll()
        catalogBindings.removeAll()
        checkResults.removeAll()
        lastOrdinary = .distantPast
        lastIdle.removeAll()
        lastResponse.removeAll()
        status = ""
    }

    private func restorePreferences() {
        restoring = true
        defer {
            restoring = false
            indexRevision &+= 1
        }
        saveTask?.cancel()
        resetLibraryCache()
        canPersist = true
        do {
            let cfg: VoiceSettings
            if FileManager.default.fileExists(atPath: prefsURL.path) {
                let info = try prefsURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                guard info.isRegularFile == true, info.isSymbolicLink != true,
                    (info.fileSize ?? 0) <= 64 * 1024 * 1024 else { throw VoiceError.config }
                cfg = try JSONDecoder().decode(VoiceSettings.self, from: Data(contentsOf: prefsURL))
            } else {
                cfg = VoiceSettings()
            }
            guard cfg.version == 1 else { throw VoiceError.config }
            language = Self.locales.contains(cfg.language) ? cfg.language : "zh"
            muted = cfg.muted
            volume = Self.unit(cfg.volume)
            effectsVolume = Self.unit(cfg.effectsVolume)
            balance = cfg.balance
            silent = cfg.silent
            captions = Self.subtitleNames[cfg.captions] == nil ? "zh" : cfg.captions
            guard cfg.profiles.allSatisfy({ actor, profile in
                profile.edits.allSatisfy { key, row in key == row.id && Self.belongs(row, to: actor) }
            }) else { throw VoiceError.config }
            profiles = cfg.profiles
        } catch {
            canPersist = false
            status = "语音设置读取失败，本次调整暂不写入。\(error.localizedDescription)"
        }
    }

    private func changed() {
        guard !restoring, canPersist else { return }
        saveTask?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.flush() }
        saveTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: task)
    }

    @objc func flush() {
        guard canPersist, !restoring else { return }
        do {
            try FileManager.default.createDirectory(at: appHome, withIntermediateDirectories: true)
            let cfg = VoiceSettings(
                language: language, muted: muted, volume: volume, effectsVolume: effectsVolume,
                balance: balance, silent: silent, captions: captions, profiles: profiles)
            try JSONEncoder().encode(cfg).write(to: prefsURL, options: .atomic)
        } catch { status = "未能保存语音设置，\(error.localizedDescription)" }
    }

    /// Keep user recordings when an external library is removed or a workshop
    /// copy is exported. The original bilingual catalog belongs to its own pack.
    private static func customPart(_ row: VoiceLine) -> VoiceLine? {
        var copy = row
        for locale in locales where copy[locale]?.path.hasPrefix("@") != true {
            copy[locale] = nil
        }
        return copy.zh == nil && copy.ja == nil ? nil : copy
    }

    /// A saved edit stores the entire event. Only take the explicitly edited
    /// text or embedded recording, never substitute an unrelated recording.
    private static func overlay(_ row: VoiceLine, on base: VoiceLine?) -> VoiceLine? {
        guard var result = base else { return customPart(row) }
        for locale in locales {
            guard let clip = row[locale] else { continue }
            if clip.path.hasPrefix("@") {
                result[locale] = clip
            } else if let original = result[locale], clip.path == original.path || clip.path == original.originalPath {
                result[locale]?.text = clip.text
            }
        }
        return result
    }

    func lines(_ name: String) -> [VoiceLine] {
        let current = packURL(name).appendingPathComponent("voices.json")
        if let stored = cache.object(forKey: name as NSString), stored.path == current { return stored.lines }
        var records = [VoiceLine]()
        indexErrors[name] = nil
        catalogBindings[name] = nil
        if FileManager.default.fileExists(atPath: current.path) {
            do {
                let attr = try current.resourceValues(forKeys: [.fileSizeKey, .isSymbolicLinkKey, .isRegularFileKey])
                guard (attr.fileSize ?? 0) < 24 * 1024 * 1024, attr.isSymbolicLink != true, attr.isRegularFile == true else {
                    throw VoiceError.config
                }
                var index = try JSONDecoder().decode(
                    VoiceIndex.self, from: Data(contentsOf: current, options: .mappedIfSafe))
                // Older workshop copies contain the original empty catalog. Keep
                // the copy untouched and merge the user's edits below, as usual.
                if name == "蕾米埃尔", index.speaker == "remielle", index.version == 1, index.items.isEmpty {
                    let builtIn = resources.appendingPathComponent("Packs/蕾米埃尔/voices.json")
                    if builtIn != current, builtIn.resolvingSymlinksInPath().path == builtIn.standardizedFileURL.path,
                        let size = try? builtIn.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                        size < 24 * 1024 * 1024 {
                        index = try JSONDecoder().decode(VoiceIndex.self, from: Data(contentsOf: builtIn))
                    }
                }
                guard index.version == 1, index.items.count <= 30_000 else { throw VoiceError.config }
                guard Set(index.items.map(\.id)).count == index.items.count else { throw VoiceError.duplicate }
                if let origin = Self.origins[name], index.speaker != name && index.speaker.lowercased() != origin.speaker {
                    throw VoiceError.config
                }
                records = index.items.filter { Self.belongs($0, to: name, fromDisk: true) }
                if records.count < index.items.count {
                    indexErrors[name] = "已跳过 \(index.items.count - records.count) 条无效或角色、语言不符的录音。"
                }
                if let defaults = index.bindings {
                    let lookup = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
                    catalogBindings[name] = defaults.filter { key, id in
                        let parts = key.components(separatedBy: ":")
                        return parts.count == 2 && Self.locales.contains(parts[0]) && Self.events.contains(parts[1])
                            && lookup[id]?[parts[0]] != nil
                    }
                }
            } catch { indexErrors[name] = "索引读取失败。\(error.localizedDescription)" }
        }
        // Older workshop exports and per-line edits may still refer to a hex filename.
        // Rebase only a verified match for the same actor, locale and immutable event ID.
        let bundled = resources.appendingPathComponent("Packs/" + name + "/voices.json")
        var revised = profiles[name]?.edits ?? [:]
        if let installed = VoiceLibrary.catalog(name) {
            // The workshop can shadow artwork with an empty voices.json. The
            // external catalog is the baseline, then local recordings, then edits.
            let local = Dictionary(uniqueKeysWithValues: records.compactMap(Self.customPart).map { ($0.id, $0) })
            records = installed.lines.map { row in
                guard let override = local[row.id] else { return row }
                return Self.overlay(override, on: row) ?? row
            }
            let known = Set(records.map(\.id))
            records += local.values.filter { !known.contains($0.id) }
            if !revised.isEmpty {
                let lookup = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
                revised = revised.compactMapValues { Self.overlay($0, on: lookup[$0.id]) }
            }
        } else if Self.origins[name] != nil, current != bundled || !revised.isEmpty {
            var builtins = records
            if current != bundled {
                builtins = []
                if bundled.resolvingSymlinksInPath().path == bundled.standardizedFileURL.path,
                    let data = try? Data(contentsOf: bundled, options: .mappedIfSafe), data.count < 24 * 1024 * 1024,
                    let index = try? JSONDecoder().decode(VoiceIndex.self, from: data) {
                    builtins = index.items.filter { Self.belongs($0, to: name, fromDisk: true) }
                }
            }
            let lookup = Dictionary(builtins.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            func rebase(_ line: VoiceLine) -> VoiceLine {
                guard let builtin = lookup[line.id] else { return line }
                var result = line
                for locale in Self.locales {
                    guard let previous = line[locale], var fresh = builtin[locale],
                        previous.path == fresh.originalPath else { continue }
                    // A saved edit used to store the entire bilingual event, including
                    // the untouched other language. Refresh its archival transcript too.
                    if previous.text != fresh.archiveText && !previous.text.isEmpty && !previous.text.contains("{M#")
                        && !previous.text.contains("{F#") && previous.text.contains(where: { $0.isLetter || $0.isNumber })
                    { fresh.text = previous.text }
                    result[locale] = fresh
                }
                return result
            }
            if current != bundled { records = records.map(rebase) }
            revised = revised.mapValues(rebase)
            // Preserve edits on disk across disconnects, including a user's
            // added second language. Hide detached originals until reconnection.
            let available = Set(records.map(\.id)).union(lookup.keys)
            revised = revised.compactMapValues { available.contains($0.id) ? $0 : Self.customPart($0) }
        }
        if !revised.isEmpty {
            records.removeAll { revised[$0.id] != nil }
            records = revised.values.sorted { $0.title < $1.title } + records
        }
        if let i = records.firstIndex(where: \.isEgg), i > 0 { records.insert(records.remove(at: i), at: 0) }
        cache.setObject(VoiceCollection(path: current, lines: records), forKey: name as NSString)
        return records
    }

    func clearIndex(_ name: String) {
        if nowActor == name { stop() }
        cache.removeObject(forKey: name as NSString)
        catalogBindings[name] = nil
        checkResults[name] = nil
        indexRevision &+= 1
    }

    func indexError(_ name: String) -> String? { indexErrors[name] }

    /// Refuse escaping relative paths, including symlinks outside the chosen resource root.
    func file(_ clip: VoiceClip, _ name: String) -> URL? {
        guard Self.allowed(clip, actor: name, locale: nil) else { return nil }
        return recordingLookup(name)(clip)
    }

    /// Use identical path resolution for playback, Finder and background checks.
    /// Capture only immutable roots and the actor's catalog for the diagnostic worker.
    private func recordingLookup(_ actor: String) -> (VoiceClip) -> URL? {
        let catalog = VoiceLibrary.catalog(actor)
        let local = library.standardizedFileURL.resolvingSymlinksInPath()
        let pack = packURL(actor).standardizedFileURL.resolvingSymlinksInPath()
        let raw = catalog == nil ? assetsRoot.standardizedFileURL.resolvingSymlinksInPath() : nil
        let renamed = catalog == nil && VoiceLibrary.root != nil
        return { clip in
            let root: URL
            let leaf: String
            if clip.path.hasPrefix("@pack/") {
                root = pack
                leaf = String(clip.path.dropFirst(6))
            } else if clip.path.hasPrefix("@library/") {
                root = local
                leaf = String(clip.path.dropFirst(9))
            } else if let raw {
                // An imported character's copied metadata must not make an
                // unrelated custom character play the original actor's take.
                if renamed && Self.origins.values.contains(where: { clip.path.hasPrefix($0.folder + "/") }) {
                    return nil
                }
                root = raw
                leaf = clip.path
            } else {
                return catalog?.file(clip)
            }
            var candidate = root.appendingPathComponent(leaf).standardizedFileURL
            if let original = clip.originalPath, !fm.fileExists(atPath: candidate.path) {
                candidate = root.appendingPathComponent(original).standardizedFileURL
            }
            let target = candidate.resolvingSymlinksInPath()
            guard target.path == candidate.path, target.path.hasPrefix(root.path + "/"),
                  Self.audioExtensions.contains(target.pathExtension.lowercased()),
                  ordinaryAsset(target, upTo: 1_073_741_824) else { return nil }
            return target
        }
    }

    private static func unit(_ x: Double) -> Double { min(1, max(0, x)) }
    func characterVolume(_ name: String) -> Double { Self.unit(profiles[name]?.volume ?? 1) }
    func outputVolume(_ name: String) -> Double { Self.unit(volume) * characterVolume(name) }
    func setVolume(_ name: String, _ value: Double) {
        profiles[name, default: VoiceProfile()].volume = Self.unit(value)
        updateVolume()
        if AISpeaker.shared.actor == name { AISpeaker.shared.volume = Float(outputVolume(name)) }
    }
    func frequency(_ name: String) -> Int { min(4, max(0, profiles[name]?.frequency ?? 2)) }
    func setFrequency(_ name: String, _ value: Int) {
        profiles[name, default: VoiceProfile()].frequency = min(4, max(0, value))
        if nowActor == name, frequency(name) == 0 || (ambient && frequency(name) < 2) { stop() }
        if !isAudit, frequency(name) < 2, AIHub.shared.actor == name { AIHub.shared.checkMode() }
    }
    func isStarred(_ name: String, _ id: String) -> Bool { profiles[name]?.stars.contains(id) == true }
    func livelyStarsOnly(_ name: String) -> Bool { profiles[name]?.livelyStarsOnly == true }
    func setLivelyStarsOnly(_ name: String, _ value: Bool) {
        profiles[name, default: VoiceProfile()].livelyStarsOnly = value
        if value, playback == .lively, nowActor == name, let id = nowPlaying, !isStarred(name, id) { stop() }
    }
    func star(_ name: String, _ id: String) {
        if isStarred(name, id) {
            profiles[name]?.stars.remove(id)
            if playback == .lively, livelyStarsOnly(name), nowActor == name, nowPlaying == id { stop() }
        } else {
            profiles[name, default: VoiceProfile()].stars.insert(id)
        }
    }
    func isDenied(_ name: String, _ id: String, _ locale: String) -> Bool {
        profiles[name]?.denied.contains(locale + ":" + id) == true
    }
    func deny(_ name: String, _ id: String, _ locale: String) {
        let key = locale + ":" + id
        if isDenied(name, id, locale) {
            profiles[name]?.denied.remove(key)
        } else {
            profiles[name, default: VoiceProfile()].denied.insert(key)
            if nowPlaying == id, nowActor == name, nowLocale == locale { stop() }
        }
    }
    func recent(_ name: String) -> [String] { profiles[name]?.history.map(\.id) ?? [] }
    func lastHeard(_ name: String, _ row: VoiceLine) -> String {
        guard let h = profiles[name]?.history.first(where: { $0.id == row.id }) else { return "" }
        return (h.locale == "zh" ? "中 · " : "日 · ") + h.date.formatted(date: .abbreviated, time: .shortened)
    }
    func binding(_ name: String, _ event: String, _ locale: String) -> String? {
        let key = locale + ":" + event
        if let user = profiles[name]?.bindings[key] { return user.isEmpty ? nil : user }
        return catalogBindings[name]?[key]
    }
    func events(_ name: String, _ row: VoiceLine, _ locale: String) -> [String] {
        var events = row.tags.filter { (binding(name, $0, locale) ?? row.id) == row.id }
        for e in Self.events where binding(name, e, locale) == row.id && !events.contains(e) { events.append(e) }
        return events
    }
    func bind(_ name: String, event: String, locale: String, id: String?) {
        guard Self.events.contains(event), Self.locales.contains(locale) else { return }
        if let id, !lines(name).contains(where: { $0.id == id && $0[locale] != nil }) { return }
        let key = locale + ":" + event
        if id == nil, let original = catalogBindings[name]?[key], profiles[name]?.bindings[key] == nil {
            // Clearing a custom pack default restores that event's standard tagged candidates.
            if !original.isEmpty { profiles[name, default: VoiceProfile()].bindings[key] = "" }
        } else {
            profiles[name, default: VoiceProfile()].bindings[key] = id
        }
    }

    func subtitle(_ row: VoiceLine, playing locale: String? = nil) -> String {
        guard captions != "none" else { return "" }
        let zh = row.zh?.text.replacingOccurrences(of: "\n", with: "") ?? ""
        let ja = row.ja?.text.replacingOccurrences(of: "\n", with: "") ?? ""
        if captions == "match" || row.captionNote != nil {
            return (locale ?? language) == "ja" ? ja : zh
        }
        switch captions {
        case "zh": return zh.isEmpty ? ja : zh
        case "ja": return ja.isEmpty ? zh : ja
        case "both": return [zh, ja].filter { !$0.isEmpty }.joined(separator: "\n")
        default: return ""
        }
    }

    /// Select from curated events. An absent language is never replaced with a different language.
    func candidates(_ name: String, event: String, locale: String) -> [VoiceLine] {
        let rows = lines(name)
        let explicit = binding(name, event, locale)
        let matches = rows.filter { row in
            if row[locale] == nil || isDenied(name, row.id, locale) { return false }
            if event == "讨厌" { return name == "千夏" && row.isEgg }
            if let explicit { return row.id == explicit }
            if event == "随机" { return !row.isEgg && row[locale]?.isDialogue == true }
            return row.tags.contains(event) || event == row.id || (!row.source.isEmpty && row.source == event)
        }
        if name == "蕾米埃尔", explicit == nil, let group = preferredSource() {
            let local = matches.filter { $0.sourceGroup == group }
            if !local.isEmpty { return local }
        }
        return matches
    }

    func play(_ name: String, event: String, force: Bool = false) {
        guard !blocked, !silent, !name.isEmpty, allowsReaction(name), frequency(name) > 0 else { return }
        let egg = name == "千夏" && event == "讨厌"
        let priority = force || egg
        if !isAudit && (AIHub.shared.audioRequested || AIHub.shared.speaking) { return }
        // Ignore duplicate triggers until the current original clip actually finishes.
        if (activeEgg || playback == .preview) && player?.isPlaying == true { return }
        let now = Date()
        let rate = frequency(name)
        if !priority {
            guard rate > 0, player?.isPlaying != true, now.timeIntervalSince(lastOrdinary) >= 8 else { return }
            if event == "闲聊" || event == "随机" {
                guard rate >= 2, now.timeIntervalSince(lastIdle[name] ?? .distantPast) >= [0, 0, 180, 90, 30][rate]
                else { return }
            }
        }
        let options = candidates(name, event: event, locale: language)
        let avoid = Set(recent(name).prefix(3))
        guard let row = options.filter({ !avoid.contains($0.id) }).randomElement() ?? options.randomElement() else {
            if egg {
                stop()
                let missing = language == "ja" ? "日配" : "中配"
                let eggRow = lines(name).first(where: \.isEgg)
                let reason = eggRow?[language] == nil ? "未收录" : "已禁播"
                status = "千夏的「讨厌」\(missing)\(reason)"
                if captions != "none" { onCaption(name, "〔\(missing)\(reason)〕") }
            } else if force {
                status = "当前配音没有可用的「\(event)」录音。"
            }
            return
        }
        if !priority { lastOrdinary = now }
        if event == "闲聊" || event == "随机" { lastIdle[name] = now }
        start(name, row, locale: language, egg: egg, purpose: event == "闲聊" || event == "随机" ? .idle : .response)
    }

    func preview(_ name: String, _ row: VoiceLine, locale: String) {
        guard !blocked else {
            status = "桌宠已隐藏或暂停，恢复后可试听。"
            return
        }
        guard Self.locales.contains(locale), lines(name).contains(row) else {
            status = "该条录音不属于当前角色，请重新选择。"
            return
        }
        if activeEgg && row.isEgg && nowActor == name && nowLocale == locale && player?.isPlaying == true { return }
        start(name, row, locale: locale, egg: row.isEgg, purpose: .preview)
    }

    private func start(_ name: String, _ row: VoiceLine, locale: String, egg: Bool, purpose: Playback = .response) {
        guard !blocked, let clip = row[locale], !isDenied(name, row.id, locale) else { return }
        let preview = purpose == .preview
        if !isAudit && preview { AIHub.shared.silence() }
        stop()
        if silent {
            status = "纯动作模式已开启。"
            return
        }
        let session = playbackGeneration
        captionSeconds = clip.seconds
        let text = subtitle(row, playing: locale)
        if !text.isEmpty { onCaption(name, text) }
        // Caption observers may synchronously hide the overlay or hand over to another actor.
        guard session == playbackGeneration, !blocked, !silent, !isDenied(name, row.id, locale),
              preview || (allowsReaction(name) && frequency(name) > 0 && language == locale) else { return }
        guard !muted else {
            status = "静音中，仅显示已开启的字幕。"
            return
        }
        do {
            guard let url = file(clip, name),
                let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                info.isRegularFile == true, info.isSymbolicLink != true,
                (1...1_073_741_824).contains(info.fileSize ?? 0) else { throw VoiceError.resource }
            let audio = try AVAudioPlayer(contentsOf: url)
            guard audio.duration.isFinite, audio.duration > 0,
                abs(audio.duration - clip.seconds) <= max(0.2, 0.02 * clip.seconds) else { throw VoiceError.invalid }
            audio.isMeteringEnabled = true
            activeClip = clip
            activeEgg = egg
            playback = purpose
            player = audio
            nowPlaying = row.id
            nowActor = name
            nowLocale = locale
            audio.delegate = self
            updateVolume()
            guard session == playbackGeneration, self.player === audio, !blocked, !muted, !silent else { return }
            guard audio.play() else { throw VoiceError.resource }
            var history = profiles[name]?.history ?? []
            history.removeAll { $0.id == row.id && $0.locale == locale }
            history.insert(VoiceHistory(id: row.id, locale: locale, date: Date()), at: 0)
            profiles[name, default: VoiceProfile()].history = Array(history.prefix(60))
            status = ""
        } catch {
            stop()
            status = "无法播放。\(error.localizedDescription)"
        }
    }

    private func updateVolume() {
        guard let clip = activeClip, let name = nowActor else { return }
        // Limit precomputed RMS compensation and never exceed the player's full-scale gain.
        let leveling = balance && clip.rms > 0 ? min(1.8, 0.105 / clip.rms) : 1
        player?.volume = Float(Self.unit(outputVolume(name) * leveling))
    }

    func stop() {
        playbackGeneration &+= 1
        measuredAt = -.infinity
        magnitude = 0
        player?.delegate = nil
        player?.stop()
        player = nil
        activeClip = nil
        activeEgg = false
        playback = .response
        captionSeconds = 0
        if nowPlaying != nil { nowPlaying = nil }
        if nowActor != nil { nowActor = nil }
        if nowLocale != nil { nowLocale = nil }
    }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        if self.player === player { stop() }
    }
    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        if self.player === player {
            stop()
            status = "解码失败，请检查原始录音。"
        }
    }

    func importClip(_ url: URL, name: String, row: VoiceLine?, locale: String, subtitle: String) throws {
        guard canPersist, Self.locales.contains(locale), Self.audioExtensions.contains(url.pathExtension.lowercased())
        else {
            throw VoiceError.invalid
        }
        if let row, !lines(name).contains(row) { throw VoiceError.invalid }
        if row?[locale] != nil { throw VoiceError.occupied }
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, (1...1_073_741_824).contains(info.fileSize ?? 0)
        else { throw VoiceError.invalid }
        let player = try AVAudioPlayer(contentsOf: url)
        guard player.duration.isFinite, player.duration > 0 else { throw VoiceError.invalid }
        let file = UUID().uuidString + "." + url.pathExtension.lowercased()
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: url, to: library.appendingPathComponent(file))
        let clip = VoiceClip(
            path: "@library/" + file, text: subtitle.trimmingCharacters(in: .whitespacesAndNewlines),
            seconds: player.duration)
        var updated =
            row
            ?? VoiceLine(
                id: UUID().uuidString, source: url.deletingPathExtension().lastPathComponent, kind: "custom", tags: [])
        updated[locale] = clip
        profiles[name, default: VoiceProfile()].edits[updated.id] = updated
        clearIndex(name)
        flush()
    }

    func editSubtitle(_ name: String, row: VoiceLine, locale: String, subtitle: String) {
        guard row[locale] != nil, lines(name).contains(row) else { return }
        var updated = row
        updated[locale]?.text = subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        profiles[name, default: VoiceProfile()].edits[row.id] = updated
        clearIndex(name)
    }

    func resetChanges(_ name: String, row: VoiceLine) {
        if nowActor == name && nowPlaying == row.id { stop() }
        profiles[name]?.edits[row.id] = nil
        if row.kind == "custom" {
            profiles[name]?.stars.remove(row.id)
            profiles[name]?.history.removeAll { $0.id == row.id }
            let saved = profiles[name]?.bindings.filter { $0.value != row.id } ?? [:]
            profiles[name]?.bindings = saved
        }
        clearIndex(name)
    }

    func edited(_ name: String, row: VoiceLine) -> Bool { profiles[name]?.edits[row.id] != nil }

    /// Call on a *newly copied* character pack, never on the original source tree.
    func exportPack(_ name: String, to directory: URL) throws {
        var all = lines(name)
        if VoiceLibrary.catalog(name) != nil { all = all.compactMap(Self.customPart) }
        if indexErrors[name] != nil { throw VoiceError.config }
        let folder = directory.appendingPathComponent("VoiceLibrary")
        for i in all.indices {
            for locale in Self.locales {
                guard var clip = all[i][locale], clip.path.hasPrefix("@library/") else { continue }
                guard let url = file(clip, name) else { throw VoiceError.resource }
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let target = folder.appendingPathComponent(url.lastPathComponent)
                try FileManager.default.copyItem(at: url, to: target)
                clip.path = "@pack/VoiceLibrary/" + url.lastPathComponent
                all[i][locale] = clip
            }
        }
        var assigned = [String: String]()
        for lang in Self.locales {
            for event in Self.events {
                guard let id = binding(name, event, lang),
                    all.contains(where: { $0.id == id && $0[lang] != nil })
                else { continue }
                assigned[lang + ":" + event] = id
            }
        }
        let index = VoiceIndex(speaker: name, items: all, bindings: assigned.isEmpty ? nil : assigned)
        try JSONEncoder().encode(index).write(to: directory.appendingPathComponent("voices.json"), options: .atomic)
    }

    func lastCheck(_ name: String) -> String { checkResults[name] ?? "" }

    func check(_ name: String) {
        guard !checking else { return }
        let rows = lines(name)
        let unique = rows.flatMap { [$0.zh, $0.ja].compactMap { $0 } }
        let total = unique.count
        guard total > 0 else { return }
        let uuid = UUID()
        checkID = uuid
        checking = true
        diagnosis = "正在检查 \(name) · 0 / \(total)"
        // Resolve each clip relative to a snapshot of the selected character's roots.
        let lookup = recordingLookup(name)
        let worker = DispatchWorkItem { [weak self] in
            var bad = [String]()
            for (i, clip) in unique.enumerated() {
                if i % 100 == 0 {
                    let invalidated = DispatchQueue.main.sync { () -> Bool in
                        guard let self, self.checkID == uuid else { return true }
                        self.diagnosis = "正在检查 \(name) · \(i) / \(total)"
                        return false
                    }
                    if invalidated { return }
                }
                autoreleasepool {
                    guard let url = lookup(clip),
                        let player = try? AVAudioPlayer(contentsOf: url), player.duration > 0,
                        abs(player.duration - clip.seconds) <= max(0.2, 0.02 * clip.seconds)
                    else {
                        bad.append(clip.path)
                        return
                    }
                }
            }
            let result =
                "检查了 \(total) 条录音，\(bad.count) 条不可读或时长不符，\(unique.filter { $0.text.isEmpty }.count) 条缺字幕。"
                + (bad.isEmpty ? "" : "首项 " + (bad.first ?? ""))
            DispatchQueue.main.async { [weak self] in
                guard let self, self.checkID == uuid else { return }
                self.checking = false
                self.checkResults[name] = result
                self.diagnosis = ""
                self.checkTask = nil
            }
        }
        checkTask = worker
        DispatchQueue.global(qos: .utility).async(execute: worker)
    }

    func cancelCheck() {
        checkTask?.cancel()
        checkID = UUID()
        checking = false
        diagnosis = ""
    }
}

private final class VoiceCollection {
    let path: URL
    let lines: [VoiceLine]
    init(path: URL, lines: [VoiceLine]) {
        self.path = path
        self.lines = lines
    }
}

extension Voice {
    static func validateIndex(_ data: Data) throws {
        let idx = try JSONDecoder().decode(VoiceIndex.self, from: data)
        guard idx.version == 1, idx.items.count <= 30_000, (idx.bindings?.count ?? 0) <= 256,
            Set(idx.items.map(\.id)).count == idx.items.count, idx.items.allSatisfy({ belongs($0, to: nil, fromDisk: true) })
        else { throw VoiceError.config }
    }

    static func validateSettings(_ data: Data) throws {
        let prefs = try JSONDecoder().decode(VoiceSettings.self, from: data)
        guard prefs.version == 1, locales.contains(prefs.language), prefs.profiles.count <= 500,
            prefs.profiles.allSatisfy({ name, profile in
                profile.edits.allSatisfy { id, row in id == row.id && belongs(row, to: name) }
            })
        else {
            throw VoiceError.config
        }
    }

    func snapshot() throws -> Data {
        guard canPersist else { throw VoiceError.config }
        return try JSONEncoder().encode(
            VoiceSettings(
                language: language, muted: muted, volume: volume,
                effectsVolume: effectsVolume, balance: balance, silent: silent, captions: captions, profiles: profiles))
    }
}

/// The motion gallery, costume actions and clicks all use the same single player.
extension Voice {
    static func hasPoseCues(_ name: String) -> Bool { VoiceLibrary.metadata.poses[name] != nil }

    static func poseLabels(_ name: String, id: String, locale: String) -> [String] {
        VoiceLibrary.metadata.labels[name]?[locale]?[id] ?? []
    }

    func poseCandidates(_ name: String, value: String, face: Bool, locale: String) -> [VoiceLine] {
        let label = (face ? "表情·" : "动作·") + value
        guard let ids = VoiceLibrary.metadata.poses[name]?[label]?[locale], !ids.isEmpty else { return [] }
        let matches = lines(name).filter { row in
            ids.contains(row.id) && row[locale] != nil && !isDenied(name, row.id, locale)
        }
        if name == "蕾米埃尔", let group = preferredSource() {
            let local = matches.filter { $0.sourceGroup == group }
            if !local.isEmpty { return local }
        }
        return matches
    }

    private func available(_ name: String, automatic: Bool) -> Bool {
        guard allowsReaction(name), !blocked, !muted, !silent, !activeEgg, frequency(name) >= (automatic ? 2 : 1),
            isAudit || !(AIHub.shared.audioRequested || AIHub.shared.speaking) else { return false }
        // A direct interaction may replace a long ambient line, never a manual preview or another response.
        if player?.isPlaying == true && (automatic || !ambient) { return false }
        return !automatic || Date().timeIntervalSince(lastOrdinary) >= 8
    }

    private func pick(_ options: [VoiceLine], for name: String, avoiding count: Int) -> VoiceLine? {
        let recentIDs = Set(recent(name).prefix(count))
        let fresh = options.filter { !recentIDs.contains($0.id) }
        // Alternate takes and male/female branches can have the same displayed line.
        let repeated = Set(options.compactMap { recentIDs.contains($0.id) ? $0[language]?.text : nil })
        let distinct = fresh.filter { !repeated.contains($0[language]?.text ?? "") }
        return distinct.randomElement() ?? fresh.randomElement() ?? options.randomElement()
    }

    /// Explicit gestures have their own cues. A skipped or denied cue never falls through to story dialogue.
    func playMotion(_ name: String, value: String, face: Bool = false) {
        guard available(name, automatic: false) else { return }
        let rows = poseCandidates(name, value: value, face: face, locale: language)
        guard let row = pick(rows, for: name, avoiding: 3) else { return }
        lastOrdinary = Date()
        start(name, row, locale: language, egg: false)
    }

    func respond(_ name: String, event: String, fallback: String? = nil) {
        guard available(name, automatic: false) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - (lastResponse[name] ?? -.infinity) >= 1 else { return }
        var rows = candidates(name, event: event, locale: language)
        if rows.isEmpty, let fallback, binding(name, event, language) == nil,
            !lines(name).contains(where: { $0[language] != nil && $0.tags.contains(event) }) {
            rows = candidates(name, event: fallback, locale: language)
        }
        guard let row = pick(rows, for: name, avoiding: 3) else { return }
        lastResponse[name] = now
        lastOrdinary = Date()
        start(name, row, locale: language, egg: row.isEgg)
    }

    /// Normal idle motion uses its own cue, retaining the slower ordinary chatter cadence.
    @discardableResult func idleMotion(_ name: String, value: String, face: Bool) -> Bool {
        guard available(name, automatic: true) else { return false }
        let rate = frequency(name)
        guard Date().timeIntervalSince(lastIdle[name] ?? .distantPast) >= [0, 0, 180, 90, 30][rate] else { return false }
        let label = (face ? "表情·" : "动作·") + value
        let custom = binding(name, "闲聊", language) != nil
        let rows = custom || VoiceLibrary.metadata.poses[name]?[label]?[language] == nil
            ? candidates(name, event: "闲聊", locale: language)
            : poseCandidates(name, value: value, face: face, locale: language)
        guard let row = pick(rows, for: name, avoiding: 5) else { return false }
        start(name, row, locale: language, egg: false, purpose: .idle)
        guard nowActor == name, nowPlaying == row.id else { return false }
        lastOrdinary = Date()
        lastIdle[name] = lastOrdinary
        return true
    }

    /// Search and costume filters never change the random pool. Stars are an explicit per-actor preference.
    func conversation(_ name: String, locale: String) -> [VoiceLine] {
        let onlyStars = livelyStarsOnly(name)
        return lines(name).filter { row in
            !row.isEgg && (!onlyStars || isStarred(name, row.id)) && !isDenied(name, row.id, locale)
                && row[locale]?.isDialogue == true
        }
    }

    @discardableResult func chatter(_ name: String, matching motion: (value: String, face: Bool)? = nil) -> Bool {
        guard available(name, automatic: true) else { return false }
        var choices = [VoiceLine]()
        if let motion, !livelyStarsOnly(name) {
            choices = poseCandidates(name, value: motion.value, face: motion.face, locale: language).filter {
                !$0.isEgg && $0[language]?.isDialogue == true
            }
        }
        if choices.isEmpty { choices = conversation(name, locale: language) }
        guard let row = pick(choices, for: name, avoiding: 30) else { return false }
        start(name, row, locale: language, egg: false, purpose: .lively)
        guard nowActor == name, nowPlaying == row.id else { return false }
        lastOrdinary = Date()
        lastIdle[name] = lastOrdinary
        return true
    }
}
