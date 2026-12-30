import AppKit

/// Integration test for an opt-in, local eight-character archive. Never run
/// against a live profile. This entry point does not present any windows.
enum PackChecks {
    private static let lead = "千夏"
    private static let goal = "导入后继续专注"
    private static let nickname = "交接班测试"

    static func run(_ desk: Desk, file: URL) throws {
        guard Thread.isMainThread, isAudit, CommandLine.arguments.contains("--system-check"),
              desk.noWindows, room.controller === desk, desk.pets.isEmpty,
              let token = ProcessInfo.processInfo.environment["ERIDU_TEST_SESSION"],
              let id = UUID(uuidString: token),
              appHome.path == fm.temporaryDirectory.appendingPathComponent("Eridu-QA-" + id.uuidString).path,
              let info = try? appHome.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              info.isDirectory == true, info.isSymbolicLink == false,
              let entries = try? fm.contentsOfDirectory(atPath: appHome.path),
              Set(entries).isDisjoint(with: ["Packs", "CastLibraries", "room.json", "local-library.path",
                                             "study-v1.json", "assets.path", "voice-preferences.json"]),
              room.prefs.order == [samplePet], room.primary == samplePet, LocalLibrary.active == nil,
              NSApp.windows.allSatisfy({ !$0.isVisible })
        else { throw KitError("角色包检查需要新建的隔离测试目录和离屏会话。") }
        guard file.isFileURL, file.pathExtension.lowercased() == "eridupack",
              ordinaryAsset(file, upTo: Int.max) else { throw KitError("请选择用于离屏测试的本地角色包。") }

        let voice = Voice.shared
        voice.volume = 0
        voice.muted = true
        voice.flush()
        desk.bindModules()
        desk.rebuild()
        defer {
            voice.muted = true
            voice.stop()
            desk.clock?.invalidate()
        }
        Audit.check(desk.mainPet?.name == samplePet && visible(desk.mainPet?.model.snapshot), "冷启动只显示值班猫的离屏立绘")
        try primeEmptyCaches()

        room.prefs.options[samplePet]?.nickname = nickname
        Study.shared.draft(goal, commit: true)
        room.save()
        let sample = try Data(contentsOf: portrait(samplePet))
        let root = try CastArchive.install(file) { _ in }
        try requirePrivateRoot(root)
        Audit.check(LocalLibrary.active == nil && room.primary == samplePet, "安装完成前台角色和资源库保持不变")
        try LocalLibrary.activateImported(root)
        try checkActivation(desk, root)
        let first = try Data(contentsOf: portrait(lead))
        let studyFile = appHome.appendingPathComponent("study-v1.json")
        let study = try Data(contentsOf: studyFile)
        try checkCast(desk)
        checkIdles()

        room.activate([lead])
        room.prefs.options[lead]?.touches = 731
        room.save()
        let second = try CastArchive.install(file) { _ in }
        try requirePrivateRoot(second)
        Audit.check(second.standardizedFileURL.path == root.standardizedFileURL.path, "重复导入复用同一资源目录")
        try LocalLibrary.activateImported(second)
        try checkActivation(desk, second)
        Audit.check(visible(desk.mainPet?.model.snapshot) && GameIdle.dance.reel?.decode(0) != nil,
                    "重复导入后立绘与待机可用")
        try checkSaved(sample, first, study, studyFile)

        let roomBytes = try Data(contentsOf: roomFile)
        let pathBytes = try Data(contentsOf: LocalLibrary.location)
        try checkTruncated(file)
        let savedRoom = try Data(contentsOf: roomFile)
        let savedPath = try Data(contentsOf: LocalLibrary.location)
        Audit.check(savedRoom == roomBytes && savedPath == pathBytes, "坏包未改写设置或资源库路径")
        try checkActivation(desk, second)
        try checkSaved(sample, first, study, studyFile)
        Audit.check(NSApp.windows.allSatisfy { !$0.isVisible }, "整个导入过程均未显示窗口")
    }

    private static func requirePrivateRoot(_ root: URL) throws {
        let parent = appHome.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        let resolved = root.standardizedFileURL.resolvingSymlinksInPath()
        guard root.isFileURL, resolved.path.hasPrefix(parent),
              try resolved.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
        else { throw KitError("测试安装位置超出隔离目录。") }
    }

    private static func portrait(_ name: String) -> URL {
        packURL(name).appendingPathComponent(Profile.get(name).portrait)
    }

    /// Rasterize onto a small off-screen surface so a missing/transparent
    /// bitmap cannot pass merely by returning an NSImage wrapper.
    private static func visible(_ image: NSImage?) -> Bool {
        guard let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let canvas = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8,
                                     bytesPerRow: 256, space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = canvas.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        canvas.setBlendMode(.copy)
        canvas.draw(cg, in: CGRect(x: 0, y: 0, width: 64, height: 64))
        return stride(from: 3, to: 64 * 256, by: 4).contains { pixels[$0] > 32 }
    }

    private static func primeEmptyCaches() throws {
        guard let outfit = Wardrobe.collection[lead]?.first else { throw KitError("缺少首套衣装定义。") }
        let key = outfit.detail
        let stage = outfit.stage
        let poses = DrawnPose.images(lead, outfit)
        let bones = CelMesh.map[key]
        let shows = ShowLibrary.available(key, 0)
        var act = CelAct()
        ShowLibrary.approach(key, slot: 0, key: 0, neighbor: 1, u: 0, act: &act)
        let walk = WalkArt.available(key)
        let idle = GameIdle.dance.reel
        let lines = Voice.shared.lines(lead)
        _ = Voice.shared.poseCandidates(lead, value: "挥手", face: false, locale: "zh")
        Audit.check(stage == nil && poses.isEmpty && bones == nil && !shows && !walk && idle == nil
                    && lines.isEmpty && petPortrait(lead) == nil && PlumeRig.suppliedFront == nil,
                    "导入前访问空的演出、姿势、步行、待机和语音索引")
    }

    private static func checkActivation(_ desk: Desk, _ root: URL) throws {
        let expected = Set(roster + [samplePet])
        let current = room.prefs.order
        let match = LocalLibrary.active?.root.resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().path
        let ready = match && expected.count == 9 && Set(current) == expected && current.count == expected.count
            && room.primary == lead && desk.mainPet?.name == lead && visible(desk.mainPet?.model.snapshot)
        Audit.check(ready, "同一进程切到千夏，角色列表含八人及值班猫且无重复")
        guard ready else { throw KitError("切库未完成，停止后续检查。") }
    }

    private static func checkCast(_ desk: Desk) throws {
        var details = Set<String>()
        var choices = Set<GameIdle>()
        let voice = Voice.shared
        for name in roster {
            room.activate([name])
            guard let pet = desk.mainPet, pet.name == name else { throw KitError("无法切换到 " + name) }
            Audit.check(visible(pet.model.snapshot) && visible(petPortrait(name)), name + " 原图立绘可绘制")
            let empty = voice.lines(name).isEmpty && voice.indexError(name) == nil
            Audit.check(empty && ordinaryAsset(packURL(name).appendingPathComponent("voices.json"), upTo: 4096),
                        name + " 空语音清单可正常解析")
            if empty {
                voice.muted = false
                pet.clear()
                pet.react("挥手", 1, 5)
                voice.playMotion(name, value: "挥手")
                Audit.check(pet.action == "挥手" && voice.nowActor == nil && voice.nowPlaying == nil,
                            name + " 无录音时动作照常，不串播其他语音")
                voice.muted = true
            }
            for look in Wardrobe.collection[name] ?? [] where !look.staticOnly {
                details.insert(look.detail)
                choices.formUnion(GameIdle.choices(name, detail: look.detail))
                autoreleasepool {
                    Wardrobe.wear(name, look)
                    let label = name + " · " + look.title
                    let file = lookAsset(name, look.file)
                    Audit.check(Wardrobe.choice(name).id == look.id && ordinaryAsset(file, upTo: 160_000_000)
                                && pet.model.original != nil && visible(pet.model.snapshot), label + " 换装和骨架")
                    let stage = look.stage
                    let full = stage?.clips.count == 8 && stage?.clips.allSatisfy { $0.hasArt } == true
                        && stage?.spotlight != nil
                    let sheets = [0, 4, 8].allSatisfy { ShowLibrary.drawing(look.detail, $0, 0) != nil }
                    Audit.check(full && sheets && pet.performPiece(8, explicit: true) && pet.performance?.drawings == true,
                                label + " 八段动作、三张演出图集与招牌演出")
                    let poses = DrawnPose.images(name, look)
                    let strideSheet = resources.appendingPathComponent("Stride/" + look.detail + "4.png")
                    let gait = WalkArt.available(look.detail) && FrameAssets.preview(strideSheet, limit: 128) != nil
                    let frames = [(0, false, false), (7, true, false), (17, false, true), (26, true, true)]
                    let thumbnails = frames.allSatisfy { i, face, common in
                        visible(poseFrame(look, i, face, common: common))
                    }
                    Audit.check(poses.count == 2 && CelMesh.map[look.detail]?.count == 2 && gait && thumbnails,
                                label + " 独立姿势、步行、动作和表情图鉴")
                }
            }
        }
        Audit.check(details.count == 18 && choices.count == 20 && choices == Set(GameIdle.allCases),
                    "18 套动态衣装对应 20 段独立待机")
    }

    private static func checkIdles() {
        for clip in GameIdle.allCases {
            autoreleasepool {
                guard let reel = clip.reel else {
                    Audit.check(false, clip.scene + " 缺少待机")
                    return
                }
                defer { reel.trim() }
                let visibleFrames = [0, reel.count / 2, reel.count - 1].allSatisfy { index in
                    reel.decode(index)?.mask.contains(where: { $0 > 32 }) == true
                }
                Audit.check(visibleFrames, clip.title + " 首帧、中帧和末帧可解码")
            }
        }
    }

    private static func checkSaved(_ sample: Data, _ first: Data, _ study: Data, _ studyFile: URL) throws {
        let saved = Migration.read(roomFile)
        Audit.check(room.opt(samplePet).nickname == nickname && room.opt(lead).touches == 731
                    && saved?.options[samplePet]?.nickname == nickname && saved?.options[lead]?.touches == 731,
                    "保留值班猫昵称与千夏互动记录")
        let cat = try Data(contentsOf: portrait(samplePet))
        let actor = try Data(contentsOf: portrait(lead))
        let notebook = try Data(contentsOf: studyFile)
        Audit.check(cat == sample && actor == first && visible(petPortrait(samplePet)) && visible(petPortrait(lead)),
                    "值班猫与千夏立绘字节和解码结果均保留")
        Audit.check(study == notebook && Study.shared.notebook.goal == goal, "学习数据保持不变")
    }

    private static func checkTruncated(_ file: URL) throws {
        // Preserve the complete manifest of a known pack, omit its content.
        // A cached installation must not cause this truncated copy to pass.
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        guard let header = try handle.read(upToCount: 12), header.count == 12,
              header.prefix(8) == Data("NECAST01".utf8) else { throw KitError("角色包文件头不匹配。") }
        let size = header.suffix(4).reduce(0) { $0 * 256 + Int($1) }
        guard (1...16_777_216).contains(size), let manifest = try handle.read(upToCount: size), manifest.count == size
        else { throw KitError("角色包清单无法读取。") }
        let truncated = appHome.appendingPathComponent(UUID().uuidString + ".eridupack")
        try (header + manifest).write(to: truncated, options: .withoutOverwriting)
        defer { try? fm.removeItem(at: truncated) }
        do {
            _ = try CastArchive.install(truncated) { _ in }
            Audit.check(false, "误收了缺少正文的截断包")
        } catch {
            Audit.check(true, "拒绝已安装角色包的截断副本")
        }
    }
}
