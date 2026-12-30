import AppKit
import AVFoundation

/// Exercise the real importers without invoking playback. A restored run
/// reuses the same temporary session in a second process.
enum VoicePackChecks {
    private static let lead = "千夏"
    private static let counts: [String: (events: Int, zh: Int, ja: Int)] = [
        "星见雅": (87, 87, 87), "仪玄": (1295, 1238, 1226), "叶瞬光": (1984, 1981, 1954),
        "大挽昼": (503, 503, 384), "中挽昼": (1110, 1110, 806), "小挽昼": (630, 630, 456),
        "千夏": (661, 658, 660), "蕾米埃尔": (1762, 1690, 1498),
    ]

    static func run(_ voice: URL, cast: URL, mode: String) throws {
        guard Thread.isMainThread, isAudit, CommandLine.arguments.contains("--system-check"),
              ["voice-first", "cast-first", "restored"].contains(mode),
              let desk = room.controller, desk.noWindows, desk.pets.isEmpty,
              NSApp.windows.allSatisfy({ !$0.isVisible }),
              let token = ProcessInfo.processInfo.environment["ERIDU_TEST_SESSION"],
              let id = UUID(uuidString: token),
              appHome.path == fm.temporaryDirectory.appendingPathComponent("Eridu-QA-" + id.uuidString).path,
              let info = try? appHome.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              info.isDirectory == true, info.isSymbolicLink == false,
              let entries = try? fm.contentsOfDirectory(atPath: appHome.path),
              !entries.contains("assets.path"), !entries.contains("Packs")
        else { throw KitError("语音测试需要隔离的临时存档和离屏会话。") }

        let preferences = appHome.appendingPathComponent("voice-preferences.json")
        if mode == "restored" {
            guard let audio = VoiceLibrary.root, let art = LocalLibrary.active?.root,
                  ordinaryAsset(preferences, upTo: 64 << 20), ordinaryAsset(roomFile, upTo: 64 << 20)
            else { throw KitError("请沿用上一轮双包测试的临时目录。") }
            try requirePrivate(audio)
            try requirePrivate(art)
        } else {
            guard VoiceLibrary.root == nil, LocalLibrary.active == nil, room.prefs.order == [samplePet],
                  Set(entries).isDisjoint(with: ["room.json", "voice-preferences.json", "CastLibraries", "VoiceLibraries"]),
                  ordinaryAsset(voice, upTo: Int.max), ordinaryAsset(cast, upTo: Int.max)
            else { throw KitError("首次导入测试需要空存档和两份可读取的资源包。") }
        }

        let player = Voice.shared
        if mode == "restored" {
            Audit.check(player.muted && player.volume == 0 && player.language == "ja", "重启保留静音、音量与日语选择")
        } else {
            player.volume = 0
            player.muted = true
        }
        desk.bindModules()
        desk.rebuild()
        defer {
            player.stop()
            desk.clock?.invalidate()
        }

        if mode != "restored" {
            checkSample(desk)
            checkEmpty()
            if mode == "voice-first" {
                try installVoice(voice)
                checkSample(desk)
                try checkCatalog()
                try bookmark()
                try installCast(cast)
            } else {
                try installCast(cast)
                checkArt(desk)
                checkEmpty()
                try installVoice(voice)
                try bookmark()
            }
            room.save()
        }
        checkArt(desk)
        try checkCatalog()
        let key = try bookmarkID()
        checkPreferences(key)
        if mode == "voice-first" {
            guard let root = VoiceLibrary.root else { throw KitError("语音库没有连接。") }
            let original = try sampleURL(root)
            let bytes = try Data(contentsOf: original)
            try installVoice(voice)
            Audit.check(VoiceLibrary.root?.path == root.path, "重复导入复用语音库目录")
            checkPreferences(key)

            try VoiceLibrary.disconnect()
            checkEmpty()
            checkArt(desk)
            Audit.check(ordinaryAsset(original, upTo: Int.max), "断开连接保留已安装录音")
            try VoiceLibrary.activateImported(root)
            checkPreferences(key)
            try checkTruncated(voice)
            Audit.check(VoiceLibrary.root?.path == root.path, "损坏的语音包未替换当前库")
            let after = try Data(contentsOf: sampleURL(root))
            Audit.check(after == bytes, "断开、重连和拒收坏包后样本字节保持不变")
            checkPreferences(key)
            checkArt(desk)
        }
        Audit.check(player.nowPlaying == nil && player.nowActor == nil && NSApp.windows.allSatisfy { !$0.isVisible },
                    mode + " 全程未播放语音或显示窗口")
    }

    private static func requirePrivate(_ url: URL) throws {
        let parent = appHome.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        guard url.isFileURL, resolved.path.hasPrefix(parent),
              try resolved.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
        else { throw KitError("拒绝使用隔离测试目录之外的资源库。") }
    }

    private static func installVoice(_ file: URL) throws {
        let root = try VoiceArchive.install(file) { _ in }
        try requirePrivate(root)
        try VoiceLibrary.activateImported(root)
        Audit.check(VoiceLibrary.root?.resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().path,
                    "语音库连接到已校验目录")
    }

    private static func installCast(_ file: URL) throws {
        let root = try CastArchive.install(file) { _ in }
        try requirePrivate(root)
        try LocalLibrary.activateImported(root)
    }

    private static func checkSample(_ desk: Desk) {
        Audit.check(LocalLibrary.active == nil && room.prefs.order == [samplePet]
                    && desk.mainPet?.name == samplePet && desk.mainPet?.model.snapshot != nil,
                    "未装视觉包时仍由值班猫值班")
    }

    private static func checkArt(_ desk: Desk) {
        Audit.check(LocalLibrary.active?.names == roster && Set(room.prefs.order) == Set(roster + [samplePet])
                    && room.prefs.order.count == 9 && desk.mainPet?.name == lead
                    && desk.mainPet?.model.snapshot != nil && GameIdle.dance.reel?.decode(0) != nil,
                    "八人立绘库与值班猫共存，千夏待机可读")
    }

    private static func checkEmpty() {
        let player = Voice.shared
        let empty = roster.allSatisfy { player.lines($0).isEmpty && player.indexError($0) == nil }
        let cues = player.poseCandidates(lead, value: "挥手", face: false, locale: "zh")
        _ = Voice.poseLabels(lead, id: "", locale: "zh")
        Audit.check(VoiceLibrary.root == nil && empty && cues.isEmpty, "没有语音包时索引与动作配音为空")
    }

    private static func checkCatalog() throws {
        guard let root = VoiceLibrary.root else { throw KitError("找不到已安装的语音库。") }
        try requirePrivate(root)
        let player = Voice.shared
        var events = 0, recordings = 0
        for name in roster {
            guard let expected = counts[name] else { throw KitError("未识别的角色。") }
            let lines = player.lines(name)
            events += lines.count
            Audit.check(lines.count == expected.events && Set(lines.map(\.id)).count == lines.count
                        && player.indexError(name) == nil, name + " 语音事件数量和编号唯一性")
            for locale in ["zh", "ja"] {
                let clips = lines.compactMap { $0[locale] }
                recordings += clips.count
                let count = locale == "zh" ? expected.zh : expected.ja
                Audit.check(clips.count == count && clips.allSatisfy { !$0.text.isEmpty && $0.seconds > 0 },
                            name + " " + locale + " 语音和字幕 " + String(count) + " 段")
                let cues = player.poseCandidates(name, value: "挥手", face: false, locale: locale)
                guard let cue = cues.first, let clip = cue[locale] else { throw KitError(name + " 缺少 " + locale + " 挥手配音。") }
                let labels = Voice.poseLabels(name, id: cue.id, locale: locale)
                let url = try checkedFile(clip, name, root)
                let readable = try autoreleasepool {
                    let probe = try AVAudioPlayer(contentsOf: url)
                    // Read a small PCM buffer without preparing any output device.
                    let source = try AVAudioFile(forReading: url)
                    guard let buffer = AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: 256)
                    else { return false }
                    try source.read(into: buffer, frameCount: 256)
                    return !probe.isPlaying && probe.duration > 0 && probe.numberOfChannels > 0 && buffer.frameLength > 0
                }
                Audit.check(labels.contains("动作·挥手") && readable, name + " " + locale + " 动作映射与静默解码")
            }
        }
        Audit.check(events == 8032 && recordings == 14968, "8,032 个事件，14,968 段中日语音")
    }

    private static func checkedFile(_ clip: VoiceClip, _ name: String, _ root: URL) throws -> URL {
        guard let url = Voice.shared.file(clip, name),
              url.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/"),
              ordinaryAsset(url, upTo: Int.max)
        else { throw KitError(name + " 的样本未指向隔离语音库中的录音。") }
        return url
    }

    private static func sampleURL(_ root: URL) throws -> URL {
        guard let clip = Voice.shared.lines(lead).compactMap({ $0.zh }).first else { throw KitError("缺少中文样本。") }
        return try checkedFile(clip, lead, root)
    }

    private static func bookmarkID() throws -> String {
        let paired = Voice.shared.lines(lead).filter { $0.zh != nil && $0.ja != nil }
        guard let key = paired.map(\.id).min() else { throw KitError("未找到可收藏的双语事件。") }
        return key
    }

    private static func bookmark() throws {
        let key = try bookmarkID()
        let player = Voice.shared
        if !player.isStarred(lead, key) { player.star(lead, key) }
        player.language = "ja"
        player.flush()
    }

    private static func checkPreferences(_ key: String) {
        let player = Voice.shared
        Audit.check(player.isStarred(lead, key) && player.language == "ja" && player.muted && player.volume == 0
                    && player.lines(lead).contains { $0.id == key && $0.ja != nil && $0.zh != nil },
                    "星标仍指向同一双语事件，静音和语种设置保持不变")
    }

    private static func checkTruncated(_ file: URL) throws {
        let prefs = appHome.appendingPathComponent("voice-preferences.json")
        let before = try Data(contentsOf: prefs)
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        guard let header = try input.read(upToCount: 64), header.count == 64 else { throw KitError("语音包过短。") }
        let copy = appHome.appendingPathComponent(UUID().uuidString).appendingPathExtension(file.pathExtension)
        try header.write(to: copy, options: .withoutOverwriting)
        defer { try? fm.removeItem(at: copy) }
        do {
            _ = try VoiceArchive.install(copy) { _ in }
            Audit.check(false, "错误接受了截断语音包")
        } catch {
            Audit.check(true, "截断语音包已拒收")
        }
        let after = try Data(contentsOf: prefs)
        Audit.check(before == after, "拒收坏包未修改语音设置")
    }
}
