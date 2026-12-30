import AppKit
import Darwin
import SwiftUI

// The bundled executable's opt-in integration harness uses an isolated data root,
// its own pasteboard and silent AVAudioPlayer. Never captures the real desktop.
enum Audit {
    static var failed = 0, count = 0
    static let output = projectURL.appendingPathComponent(".build/audit")
    static func check(_ ok: Bool, _ text: String) {
        count += 1
        print(ok ? "PASS" : "FAIL", text)
        if !ok { failed += 1 }
        fflush(stdout)
    }
    static func spin(_ seconds: Double) {
        let end = Date(timeIntervalSinceNow: seconds)
        while Date() < end {
            _ = autoreleasepool { RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.015)) }
        }
    }
    static func shot(_ win: NSWindow?, _ file: String) {
        autoreleasepool {
            guard let v = win?.contentView else { return }
            spin(0.21)
            v.layoutSubtreeIfNeeded()
            v.displayIfNeeded()
            guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(
                to: output.appendingPathComponent(file + ".png"))
        }
    }
    static func measure(_ d: Desk, _ label: String, _ duration: Double) {
        let baseline = clock()
        let now = instant
        let frames = d.pets.values.reduce(0) { $0 + $1.model.frames }
        spin(duration)
        let sec = instant - now
        let percent = Double(clock() - baseline) * 100 / Double(CLOCKS_PER_SEC) / sec
        var info = mach_task_basic_info()
        var len = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
        withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(len)) { base in
                _ = task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), base, &len)
            }
        }
        let submitted = d.pets.values.reduce(0) { $0 + $1.model.frames } - frames
        print(
            label,
            String(
                format: "%.2fs CPU %.2f%% RSS %.1fMiB %d frames GPU sample %.4fms", sec, percent,
                Double(info.resident_size) / 1_048_576, submitted, 1000 * PuppetGPU.shared.gpuSeconds))
        fflush(stdout)
    }
    static let liveActors = NSHashTable<Companion>.weakObjects()
    static let livePanels = NSHashTable<PetWindow>.weakObjects()
    static var rounds = 0
    // Use separate turns of the AppKit event loop. Never open a control window or export images here.
    static func cycles(_ desk: Desk) {
        Voice.shared.volume = 0
        Voice.shared.muted = true
        Timer.scheduledTimer(withTimeInterval: 0.18, repeats: true) { timer in
            if let p = desk.mainPet { liveActors.add(p) }
            if let w = desk.panels[room.primary] { livePanels.add(w) }
            let n = roster[rounds % roster.count]
            room.activate([n])
            rounds += 1
            if rounds % 16 == 0 {
                print("切换", rounds, "轮，旧角色", liveActors.allObjects.count, "旧面板", livePanels.allObjects.count)
                measure(desk, "角色轮换", 0.055)
            }
            if rounds == 96 {
                timer.invalidate()
                Timer.scheduledTimer(withTimeInterval: 1.3, repeats: false) { _ in
                    check(liveActors.allObjects.isEmpty, "旧角色已释放，剩余 \(liveActors.allObjects.count)")
                    check(livePanels.allObjects.isEmpty, "旧面板已释放，剩余 \(livePanels.allObjects.count)")
                    measure(desk, "轮换后", 2)
                    exit(failed == 0 ? 0 : 1)
                }
            }
        }
    }
    static func run(_ desk: Desk) {
        try? fm.createDirectory(at: output, withIntermediateDirectories: true)
        print("isolated:", appHome.path)
        if CommandLine.arguments.contains("--cycles") {
            cycles(desk)
            return
        }
        let v = Voice.shared
        v.volume = 0
        v.muted = true
        desk.keys.install()
        check(room.conflicts.isEmpty, "全局快捷键注册 \(room.conflicts)")
        room.prefs.hotLetters[2] = "H"
        desk.keys.install()
        check(room.conflicts.contains(2), "重复按键冲突检测")
        room.prefs.hotLetters[2] = "P"
        desk.keys.install()
        check(assetsRoot.path.hasSuffix("绝区零"), "素材根目录")
        let p = desk.mainPet!
        check(p.current == "原图" && !p.option.mix, "默认原图且不自动变 Q 版")
        p.egg()
        check(p.current == "原图", "原图连击保留外观")
        room.chooseStyle("千夏", "Q 版")
        check(p.current == "Q 版", "一键切换 Q 版")
        room.chooseStyle("千夏", "原图")
        check(p.current == "原图" && !p.option.mix, "一键回到原图")
        check(p.model.valid && p.model.frames > 0, "Metal 渲染管线 / 已提交 \(p.model.frames) 帧")
        if let log = try? String(contentsOf: appHome.appendingPathComponent("events.log")) { print(log.prefix(2000)) }
        check(!p.containsPixel(CGPoint(x: 1, y: 2)), "透明区")
        check(p.containsPixel(CGPoint(x: p.bounds.midX, y: p.model.frame.midY)), "身体不透明")
        check(p.window?.canBecomeKey == false, "非激活面板")
        p.until = 0
        spin(0.15)
        if CommandLine.arguments.contains("--soak") {
            for i in 1...6 {
                measure(desk, "连续单人采样 " + String(i), 10)
            }
        } else {
            measure(desk, "单人待机", 3)
        }
        desk.command(0)
        check(room.invisible && desk.clock == nil && p.window?.isVisible == false, "隐藏后停绘")
        measure(desk, "隐藏", 1.5)
        room.autoHidden = true
        room.autoHidden = false
        desk.refresh()
        check(room.invisible, "自动避让结束仍保持手动隐藏")
        desk.command(0)
        desk.command(2)
        check(room.prefs.pass && p.window?.ignoresMouseEvents == true, "穿透")
        desk.command(3)
        check(!room.prefs.pass && !room.invisible, "召回")
        for name in roster {
            room.prefs.options[name]?.mix = true
            room.activate([name])
            spin(0.09)
            guard let actor = desk.mainPet else {
                check(false, name)
                continue
            }
            check(
                actor.name == name && actor.model.valid && actor.model.frames > 0 && loadArt(name, "Q 版") != nil
                    && (name == "蕾米埃尔" || !v.lines(name).isEmpty), name + " 独立资源")
            actor.model.exportFrame = output.appendingPathComponent(name + ".png")
            actor.model.update(Pose())
            actor.tap("身体")
            actor.tap("身体")
            actor.tap("身体")
            check(actor.option.unlocked.contains(actor.data.egg) && actor.current == "Q 版", actor.data.egg)
        }
        room.activate(trio, "三人")
        check(desk.pets.count == 3 && Study.shared.trio, "三人同屏")
        desk.link()
        measure(desk, "三人交班", 3.6)
        room.activate(["千夏"])
        let q = desk.mainPet!
        q.tap("身体")
        q.tap("身体")
        q.tap("谱纸")
        check(q.taps.taps.count == 1 && q.current == "原图", "谱纸独立计数")
        check(q.area(CGPoint(x: q.propRect.midX, y: q.propRect.midY)) == "谱纸", "谱纸实际位置命中")
        q.resetInput()
        q.tap("脸部", at: 1)
        q.tap("脸部", at: 1.7)
        q.tap("脸部", at: 2.3)
        check(q.taps.taps.count == 2 && q.current == "原图", "1.2 秒外不触发")
        q.tap("头部", at: 2.4)
        check(q.taps.taps.count == 1, "跨部位重置")
        q.resetInput()
        q.tap("身体")
        q.tap("身体")
        v.language = "ja"
        check(q.taps.taps.isEmpty, "切换配音清空连击")
        q.tap("身体")
        q.tap("身体")
        q.tap("身体")
        check(q.current == "Q 版" && v.nowActor == nil && q.bubble.contains("未收录"), "日配缺录保留反应且不串音")
        v.language = "zh"
        q.tap("身体")
        q.tap("身体")
        q.tap("身体")
        check(q.action == "气鼓鼓" && v.nowActor == nil, "静音保留动作")
        v.muted = false
        if let window = q.window {
            let xy = CGPoint(x: q.bounds.midX, y: q.model.frame.midY)
            for i in 1...3 {
                for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let event = NSEvent.mouseEvent(
                        with: kind, location: xy, modifierFlags: [], timestamp: instant,
                        windowNumber: window.windowNumber, context: nil, eventNumber: i, clickCount: i, pressure: 0.5)
                    {
                        if kind == .leftMouseDown { q.mouseDown(with: event) } else { q.mouseUp(with: event) }
                    }
                }
            }
        }
        check(v.nowActor == "千夏" && v.nowPlaying == v.lines("千夏").first(where: \.isEgg)?.id, "中文三击直达确切原声")
        spin(0.50)
        q.egg()
        spin(0.43)
        check(v.nowActor == nil, "播放中重触不叠播且不重启")
        q.tap("身体")
        q.tap("身体")
        q.tap("身体")
        check(v.nowActor == "千夏", "可立即重新触发")
        desk.command(0)
        check(v.nowActor == nil && q.bubble.isEmpty && q.badge == .none, "隐藏中断播放、气泡与道具")
        desk.command(0)
        check(v.nowActor == nil, "显示不补播")
        v.muted = true
        q.tap("身体")
        q.tap("身体")
        room.activate(["仪玄"])
        room.activate(["千夏"])
        desk.mainPet?.tap("身体")
        check(desk.mainPet?.taps.taps.count == 1, "切人清空连击")
        var taps = TapSequence()
        for k in 0..<10000 { _ = taps.add(k % 5 == 0 ? "头部" : "脸部", Double(k) * 0.04, "zh", 1.2) }
        check(taps.taps.count == 4, "一万次连击状态测试")
        do {
            let f = packURL("千夏").appendingPathComponent("chibi.png")
            try Kits.create("测试角色", image: f)
            let dir = try Kits.ensure("测试角色")
            let leaf = try Kits.image(f, under: dir)
            room.prefs.options["测试角色"]?.styles["春日"] = leaf
            room.prefs.options["测试角色"]?.style = "春日"
            room.prefs.options["测试角色"]?.clicks = 4
            room.activate(["测试角色"])
            check(desk.mainPet?.current == leaf && desk.mainPet?.model.valid == true, "工坊角色与自定义画风")
            let exported = try Kits.export("测试角色", under: appHome)
            try Kits.read(exported, as: "再导入")
            check(room.opt("再导入").clicks == 4 && room.opt("再导入").styles["春日"] == leaf, "角色包往返")
            room.activate(["千夏"])
            room.save()
            let stored = Room()
            check(stored.opt("千夏").touches > 0 && stored.opt("再导入").style == "春日", "持久化读取")
            let original = appHome.appendingPathComponent("手写试卷.png")
            try fm.copyItem(at: f, to: original)
            let board = NSPasteboard.withUniqueName()
            board.writeObjects([original as NSURL])
            check(Station.shared.receive(board), "文件站接收")
            board.releaseGlobally()
            room.activate(["星见雅"])
            check(
                Station.shared.lastFile?.standardizedFileURL.resolvingSymlinksInPath()
                    == original.standardizedFileURL.resolvingSymlinksInPath()
                    && fm.contentsEqual(atPath: original.path, andPath: f.path), "角色切换后文件仍在且内容不变")
            let recipe = FlowRecipe("联调测试", "photo", "", [FlowNode(.image, format: "jpg")])
            FlowHub.shared.enqueue(recipe, files: [original])
            desk.command(0)
            let deadline = instant + 12
            while FlowHub.shared.isBusy && instant < deadline { spin(0.08) }
            let result = FlowHub.shared.output.first
            print("后台结果", FlowHub.shared.status)
            check(
                room.invisible && result?.pathExtension.lowercased().hasPrefix("jp") == true
                    && result.flatMap({ NSImage(contentsOf: $0) }) != nil
                    && fm.contentsEqual(atPath: original.path, andPath: f.path), "隐藏期间图像转码、内容可读且原件不变")
            desk.command(0)
            Study.shared.start(minutes: 25, relay: false)
            let before = Study.shared.notebook.run?.id
            room.activate(["仪玄"])
            desk.command(0)
            spin(0.2)
            desk.command(0)
            check(Study.shared.focusing && before == Study.shared.notebook.run?.id, "换班和隐藏保留专注")
            Study.shared.stop()
            let safe = appHome.appendingPathComponent("越界包")
            try fm.createDirectory(at: safe, withIntermediateDirectories: true)
            try fm.createSymbolicLink(at: safe.appendingPathComponent("portrait.png"), withDestinationURL: f)
            do {
                try Kits.read(safe, as: "越界包")
                check(false, "拒绝软链")
            } catch { check(true, "角色包拒绝软链") }
            room.prefs.order.removeAll { $0 == "测试角色" || $0 == "再导入" }
        } catch { check(false, error.localizedDescription) }
        room.activate(["千夏"])
        room.prefs.options["千夏"]?.duration = 1
        desk.mainPet?.egg()
        spin(1.3)
        check(desk.mainPet?.current == "原图", "临时画风自动复原")
        room.prefs.order = roster
        room.prefs.options["千夏"]?.mix = false
        desk.drawer?.orderOut(nil)
        desk.open(.home)
        shot(desk.center, "首页")
        desk.open(.people)
        shot(desk.center, "角色")
        room.prefs.appearance = "浅色"
        desk.open(.home)
        shot(desk.center, "浅色")
        room.prefs.appearance = "深色"
        desk.open(.workshop)
        shot(desk.studio, "工坊")
        desk.studio?.orderOut(nil)
        for page in Page.allCases where ![.workshop, .files, .home, .people].contains(page) {
            print("UI", page.rawValue)
            fflush(stdout)
            desk.open(page)
            spin(0.14)
            if [.flows, .sound, .focus, .convert, .backup].contains(page) { shot(desk.center, page.rawValue) }
        }
        check(desk.center?.isVisible == true, "全部页面切换")
        desk.center?.close()
        desk.studio?.close()
        desk.drawer?.close()
        for _ in 0..<2 {
            for n in roster {
                room.activate([n])
                spin(0.05)
            }
        }
        check(desk.pets.count == 1, "多轮换班")
        let names = ["星见雅", "仪玄", "叶瞬光", "千夏"]
        for i in 0..<24 {
            autoreleasepool {
                room.activate([names[i % 4]])
                desk.mainPet?.tap("身体")
            }
        }
        check(desk.mainPet?.name == "千夏" && desk.pets.count == 1, "连续 24 次加载和互动")
        if CommandLine.arguments.contains("--soak") { measure(desk, "换班后待机", 6) }
        FlowHub.shared.shutdown()
        print("TOTAL", count, "FAILED", failed)
        fflush(stdout)
        exit(failed == 0 ? 0 : 1)
    }
}
