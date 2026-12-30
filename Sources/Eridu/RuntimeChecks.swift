import AppKit
import Carbon
import SwiftUI

// Application event target only. No keyboard injection, desktop screenshots, global
// registrations, active windows, synthetic system sleep or power-state changes.
enum RuntimeChecks {
    static func localKey(_ index: UInt32) -> Bool {
        var event: EventRef?
        guard CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event) == noErr,
            let event
        else { return false }
        defer { ReleaseEvent(event) }
        var key = EventHotKeyID(signature: 0x4552_4944, id: index)
        guard
            SetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                MemoryLayout<EventHotKeyID>.size, &key) == noErr
        else { return false }
        return SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr
    }
    // Select and verify the same item independent of additions or list ordering.
    private static let restartCostume = "午后茶歇.jpg"

    static func run(_ d: Desk) {
        guard isAudit, d.noWindows else { return }
        if let arg = CommandLine.arguments.firstIndex(of: "--voice-pack-check") {
            do {
                let args = CommandLine.arguments
                guard arg + 3 < args.count else { throw KitError("缺少语音包、视觉包或测试模式。") }
                try VoicePackChecks.run(URL(fileURLWithPath: args[arg + 1]),
                                        cast: URL(fileURLWithPath: args[arg + 2]), mode: args[arg + 3])
            } catch { Audit.check(false, "语音包验证 " + error.localizedDescription) }
            finish()
            return
        }
        if let arg = CommandLine.arguments.firstIndex(of: "--cast-check") {
            do {
                guard arg + 1 < CommandLine.arguments.count else { throw KitError("缺少待测文件。") }
                try PackChecks.run(d, file: URL(fileURLWithPath: CommandLine.arguments[arg + 1]))
            } catch { Audit.check(false, "资源包验证 " + error.localizedDescription) }
            finish()
            return
        }
        if let arg = CommandLine.arguments.firstIndex(of: "--cast-open-check") {
            if arg + 1 < CommandLine.arguments.count {
                let file = URL(fileURLWithPath: CommandLine.arguments[arg + 1])
                d.application(NSApp, open: [file])
                waitForImport(d, until: Date().addingTimeInterval(120))
            } else {
                Audit.check(false, "缺少待测文件")
                finish()
            }
            return
        }
        if CommandLine.arguments.contains("--startup-check") {
            startupAudit(d)
            finish()
            return
        }
        if CommandLine.arguments.contains("--ai-suite") {
            aiSuite(d)
            return
        }
        if CommandLine.arguments.contains("--voice-check") {
            voiceAudit(d)
            finish()
            return
        }
        if CommandLine.arguments.contains("--walk-check") {
            walkAudit(d)
            finish()
            return
        }
        if CommandLine.arguments.contains("--boards") {
            do { try boards() } catch {
                print(error)
                exit(1)
            }
            finish()
            return
        }
        let check = Audit.check
        let v = Voice.shared
        if CommandLine.arguments.contains("--verify-saved") {
            check(
                room.opt("千夏").costume == restartCostume && room.opt("千夏").touches == 731 && room.prefs.hidden,
                "第二次启动读取服装、互动和隐藏状态")
            check(v.muted && v.volume == 0 && room.opt("千夏").salutation == "绳匠", "静音与称呼恢复")
            check(Study.shared.notebook.run?.goal == "跨进程专注" && Study.shared.focusing, "专注计时跨进程恢复")
            Study.shared.stop()
            check(NSApp.windows.allSatisfy { !$0.isVisible }, "离屏复验未显示窗口")
            finish()
            return
        }
        v.volume = 0
        v.muted = false
        check(
            keyMap["H"] == kVK_ANSI_H && keyMap["M"] == kVK_ANSI_M
                && room.prefs.hotModifiers.first == Int(controlKey | optionKey), "默认键位和 Carbon 修饰键")
        check(localKey(0), "隐藏热键事件送达应用")
        // Handlers forward their commands to the main queue, so use a separate turn.
        DispatchQueue.main.async {
            check(room.invisible && d.clock == nil && v.blocked, "隐藏停绘停声")
            check(localKey(0) && localKey(1), "恢复、静音事件送达")
            DispatchQueue.main.async {
                check(!room.invisible && d.clock != nil && v.muted, "恢复绘制并静音")
                check(localKey(1), "第二次静音事件送达")
                DispatchQueue.main.async {
                    check(!v.muted, "再次切换恢复语音")
                    v.muted = true
                    let initial = NSApp.keyWindow
                    let actor = Companion("千夏")
                    let panel = PetWindow(pet: actor)
                    d.pets["千夏"] = actor
                    d.panels["千夏"] = panel
                    check(
                        !panel.canBecomeKey && !panel.canBecomeMain && panel.styleMask.contains(.nonactivatingPanel)
                            && !actor.acceptsFirstResponder, "非激活面板和焦点限制")
                    actor.tap("头部")
                    check(NSApp.keyWindow === initial && !panel.isKeyWindow && !panel.isVisible, "普通互动保持当前键盘焦点")
                    d.applyPower(battery: false, low: false, thermal: 0)
                    d.updateClock()
                    check(d.lastRate == 32, "模拟接电恢复均衡刷新率")
                    d.applyPower(battery: true, low: false, thermal: 0)
                    d.updateClock()
                    check(d.lastRate == 12, "模拟电池切换到 12 帧")
                    d.applyPower(battery: false, low: false, thermal: 2)
                    d.updateClock()
                    check(d.lastRate == 12, "过热保护")
                    d.power()
                    print("当前真实电源", d.powerSourceBattery ? "电池" : "交流电")
                    let nc = NSWorkspace.shared.notificationCenter
                    nc.post(name: NSWorkspace.willSleepNotification, object: nil)
                    check(d.suspended && d.clock == nil && v.blocked && actor.taps.taps.isEmpty, "休眠通知暂停绘制、语音和连击")
                    nc.post(name: NSWorkspace.didWakeNotification, object: nil)
                    check(!d.suspended && d.clock != nil && !v.blocked, "唤醒通知恢复动画")
                    d.command(0)
                    nc.post(name: NSWorkspace.willSleepNotification, object: nil)
                    nc.post(name: NSWorkspace.didWakeNotification, object: nil)
                    check(room.invisible && d.clock == nil && v.blocked, "手动隐藏跨休眠保留")
                    guard let look = Wardrobe.collection["千夏"]?.first(where: { $0.file == restartCostume }) else {
                        check(false, "缺少跨进程测试衣装")
                        finish()
                        return
                    }
                    Wardrobe.wear("千夏", look)
                    room.prefs.options["千夏"]?.touches = 731
                    Study.shared.draft("跨进程专注", commit: true)
                    Study.shared.start(minutes: 25, relay: false)
                    check(Study.shared.focusing && NSApp.windows.allSatisfy { !$0.isVisible }, "专注开始、无显示窗口")
                    finish()
                }
            }
        }
    }
    private static func waitForImport(_ d: Desk, until deadline: Date) {
        let state = CastImporter.shared
        if state.busy && Date() < deadline {
            // The importer delivers progress and activation on the main queue.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { waitForImport(d, until: deadline) }
            return
        }
        Audit.check(!state.busy && !state.failed && !state.message.isEmpty, "文件打开回调 " + state.message)
        if CommandLine.arguments.contains("--expect-audio") {
            Audit.check(VoiceLibrary.root != nil && Voice.shared.lines("千夏").count == 661, "语音包已激活")
            Audit.check(room.page == .sound && room.primary == samplePet, "只导入语音时显示收藏馆并保留值班猫")
        } else if CommandLine.arguments.contains("--expect-both") {
            Audit.check(VoiceLibrary.root != nil && Voice.shared.lines("千夏").count == 661, "语音可用")
            Audit.check(room.primary == "千夏" && roster.allSatisfy(room.prefs.order.contains), "同时打开两包后八位角色可用")
        } else {
            Audit.check(room.page == .people && roster.allSatisfy(room.prefs.order.contains), "导入后展示八人换班页")
            Audit.check(room.primary == "千夏" && d.mainPet?.model.snapshot != nil, "首次导入千夏上桌")
        }
        Audit.check(NSApp.windows.allSatisfy { !$0.isVisible }, "离屏导入不显示真实窗口")
        finish()
    }

    static func voiceAudit(_ d: Desk) {
        precondition(isAudit && d.noWindows && appHome.lastPathComponent.hasPrefix("Eridu-QA-"))
        let v = Voice.shared
        v.volume = 0
        v.muted = false
        d.bindModules()
        room.prefs.mode = "活泼"
        room.prefs.hidden = false
        room.prefs.paused = false
        var count = 0
        for name in roster {
            room.activate([name])
            guard let pet = d.pets[name] else { Audit.check(false, "无法切换角色 " + name); continue }
            let clips = v.lines(name).flatMap { [$0.zh, $0.ja].compactMap { $0 } }
            count += clips.count
            Audit.check(!clips.isEmpty && clips.allSatisfy { !$0.text.isEmpty && $0.originalName != nil },
                        name + " 台词与原始编号 " + String(clips.count))
            for locale in Voice.locales {
                v.language = locale
                // Reset the per-session cooldown so each role can participate immediately.
                v.flush()
                v.reload()
                pet.clear()
                pet.lastAction = instant - 3
                pet.lively.moveAt = instant - 1
                pet.lively.voiceAt = instant - 1
                pet.livelyTick(instant)
                Audit.check(pet.lively.previous != nil && v.nowActor == name && v.nowLocale == locale
                    && v.conversation(name, locale: locale).contains { $0.id == v.nowPlaying } && !pet.bubble.isEmpty,
                    name + " " + locale + " 循环动作与随机台词")
                v.stop()
                v.playMotion(name, value: "挥手")
                Audit.check(v.nowActor == name && v.nowLocale == locale && v.volume == 0, name + " " + locale + " 图鉴配音")
                v.stop()
            }
        }
        Audit.check(count == 14968, "签名包内全部原声索引")
        v.language = "zh"
        room.activate(["千夏"])
        d.mainPet?.tap("身体")
        d.mainPet?.tap("身体")
        d.mainPet?.tap("身体")
        Audit.check(v.nowPlaying == v.lines("千夏").first(where: \.isEgg)?.id && v.nowActor == "千夏", "三击专属回应")
        room.prefs.mode = "安静"
        v.play("千夏", event: "讨厌", force: true)
        Audit.check(v.nowActor == nil && v.volume == 0 && NSApp.windows.allSatisfy { !$0.isVisible }, "安静模式即时停声，全程离屏")
    }

    static func walkAudit(_ d: Desk) {
        Voice.shared.muted = true
        room.prefs.mode = "正常"
        room.prefs.paused = false
        room.prefs.desktop = false
        room.prefs.hidden = false
        try? fm.createDirectory(at: Audit.output, withIntermediateDirectories: true)
        guard let screen = NSScreen.main?.visibleFrame else {
            Audit.check(false, "可用显示器")
            return
        }
        for name in roster {
            for look in Wardrobe.collection[name] ?? [] where !look.staticOnly {
                autoreleasepool {
                    let id = name + " / " + look.title
                    Wardrobe.wear(name, look)
                    var options = room.opt(name)
                    options.locked = false
                    options.animate = true
                    options.showDrawings = true
                    room.prefs.options[name] = options
                    let p = Companion(name)
                    let window = PetWindow(pet: p)
                    defer {
                        p.model.retire()
                        window.contentView = nil
                        window.close()
                    }
                    window.setFrame(
                        CGRect(x: screen.midX - 88, y: screen.minY + 10, width: 176, height: 250), display: false)
                    p.clear()
                    p.arrange()
                    let menu = NSMenu()
                    d.fill(menu, p)
                    let item = menu.items.first { $0.title.hasPrefix("走一段 · ") } as? MenuAction
                    item?.run()
                    guard let run = p.walkRun else {
                        Audit.check(false, id + " 右键起步")
                        return
                    }
                    p.tick(run.begin + run.duration * 0.5, fps: 32)
                    let ok = p.model.pose.strideFrame?.art.key == look.detail && p.wideStage
                    Audit.check(ok && run.direction * (window.frame.minX - run.origin) > 1, id + " 窗口与骨架同步")
                    p.tick(run.end + 0.1, fps: 32)
                    Audit.check(
                        p.walkRun == nil && !p.wideStage && abs(window.frame.minX - run.destination) < 1.1,
                        id + " 收步还原")
                    Audit.check(
                        p.performPiece(8, explicit: true) && p.performance?.drawings == true,
                        id + " 招牌演出入口")
                    if look.detail == "白翼" || look.detail == "刀鞘" {
                        // The window's background is outside the NSView bitmap.
                        // Render the control center's backing in the saved preview.
                        room.prefs.active = [name]
                        let board = WalkBoard(name: name, outfit: look, gait: run.art.gait).padding(12)
                            .frame(width: 650, height: 340).background(night).environment(\.colorScheme, .dark)
                        let host = NSHostingView(rootView: board)
                        host.sizingOptions = []
                        let stage = NSWindow(
                            contentRect: CGRect(x: 0, y: 0, width: 650, height: 340), styleMask: .borderless,
                            backing: .buffered, defer: true)
                        stage.isReleasedWhenClosed = false
                        stage.backgroundColor = NSColor(white: 0.09, alpha: 1)
                        stage.contentView = host
                        Audit.shot(stage, name + "步行预览")
                        stage.close()
                    }
                }
            }
        }
        Audit.check(NSApp.windows.allSatisfy { !$0.isVisible }, "步行复验使用离屏窗口")
    }

    static func boards() throws {
        try fm.createDirectory(at: Audit.output, withIntermediateDirectories: true)
        let host = NSHostingView(rootView: ParentView(child: ControlCenter()))
        host.sizingOptions = []
        let frame = CGRect(x: 0, y: 0, width: 1100, height: 785)
        let stage = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
        stage.isReleasedWhenClosed = false
        host.frame = frame
        stage.contentView = host
        if CommandLine.arguments.contains("--community") {
            room.prefs.appearance = "深色"
            for page in [Page.home, .workshop, .focus, .people, .motion, .looks, .sound, .ai, .team] {
                room.page = page
                Audit.spin(0.25)
                let file = "community-" + page.rawValue
                Audit.shot(stage, file)
                Audit.check(!stage.isVisible && fm.fileExists(atPath: Audit.output.appendingPathComponent(file + ".png").path),
                            "社区版离屏预览 " + page.rawValue)
            }
            return
        }
        if CommandLine.arguments.contains("--show-panels") {
            for (width, role, number, appearance) in [
                (925, "叶瞬光", 1, "浅色"), (1100, "千夏", 0, "深色"), (925, "蕾米埃尔", 3, "深色"),
            ] {
                room.prefs.appearance = appearance
                room.prefs.active = [role]
                room.edit = role
                room.page = .motion
                Wardrobe.wear(role, Wardrobe.collection[role]![number])
                let size = CGSize(width: width, height: width == 925 ? 640 : 785)
                stage.setContentSize(size)
                host.frame.size = size
                Audit.spin(0.32)
                host.layoutSubtreeIfNeeded()
                Audit.shot(stage, role + "招牌演出")
            }
            room.prefs.options["蕾米埃尔"] = PetOptions.defaults("蕾米埃尔")
            stage.setContentSize(frame.size)
            host.frame = frame
        }
        for (page, role, file) in [
            (Page.home, "千夏", "首页"), (.people, "千夏", "角色"), (.looks, "蕾米埃尔", "蕾米埃尔衣橱"),
            (.looks, "千夏", "千夏衣橱"), (.motion, "星见雅", "专属动作"), (.motion, "蕾米埃尔", "蕾米埃尔动作"), (.gallery, "蕾米埃尔", "动态表情"),
            (.home, "蕾米埃尔", "官网立绘"),
            (.sound, "蕾米埃尔", "蕾米埃尔语音"), (.home, "千夏", "浅色"),
        ] {
            room.prefs.appearance = file == "浅色" ? "浅色" : "深色"
            if file == "官网立绘", let still = Wardrobe.collection[role]?.first(where: { $0.staticOnly }) {
                Wardrobe.wear(role, still)
            }
            room.prefs.active = [role]
            room.edit = role
            room.page = page
            Audit.spin(0.26)
            host.layoutSubtreeIfNeeded()
            Audit.shot(stage, file)
            Audit.check(
                !stage.isVisible && fm.fileExists(atPath: Audit.output.appendingPathComponent(file + ".png").path),
                "离屏管理视图 " + file)
        }
        let prints = OfficialPrint.list["蕾米埃尔"]!
        let gallery = NSHostingView(rootView: ArtGallery(name: "蕾米埃尔", prints: prints))
        gallery.frame = frame
        stage.contentView = gallery
        Audit.spin(0.24)
        gallery.layoutSubtreeIfNeeded()
        Audit.shot(stage, "官方画集")
        Audit.check(
            !stage.isVisible && fm.fileExists(atPath: Audit.output.appendingPathComponent("官方画集.png").path), "离屏官图画集")
        stage.contentView = nil
        stage.close()
        for (name, list) in OfficialPrint.list {
            let pet = Companion(name)
            for art in list {
                room.prefs.options[name]?.style = OfficialPrint.style
                room.prefs.options[name]?.officialPrint = art.file
                pet.reload()
                Audit.check(
                    art.image(limit: 150) != nil && pet.worn == art.file && pet.model.still && pet.model.original == nil
                        && !pet.poseCard(0),
                    "官图相框 " + art.title)
            }
            room.prefs.options[name]?.style = "原图"
            pet.reload()
            Audit.check(pet.current == "原图" && pet.worn == Wardrobe.choice(name).file, "退出相框 " + name)
            pet.model.retire()
        }
    }
    // Launch the signed executable against an isolated room/voice pair. Test this
    // before other checks can initialize the singletons or change the settings.
    private static func startupAudit(_ d: Desk) {
        let check = Audit.check
        guard let token = ProcessInfo.processInfo.environment["ERIDU_TEST_SESSION"],
            let id = UUID(uuidString: token), appHome.lastPathComponent == "Eridu-QA-" + id.uuidString,
            NSApp.activationPolicy() == .prohibited
        else { check(false, "需要隔离的启动检查目录"); return }
        check(room.controller === d && room.lastWrite == nil, "首次恢复不触发房间变更和延迟写盘")
        check(room.edit == room.primary && !room.prefs.active.isEmpty, "启动角色已就绪")
        let voice = Voice.shared
        let original = (voice.language, voice.muted, voice.silent, voice.volume)
        check(voice.nowPlaying == nil && !AISpeaker.shared.isPlaying, "读取偏好不触发播放")
        d.bindModules()
        let hub = AIHub.shared
        check(hub.actor == (roster.contains(room.primary) ? room.primary : "千夏"), "语音和对话绑定已恢复角色")
        d.rebuild()
        let names = room.prefs.mode == "省电" ? [room.primary] : room.prefs.active
        check(Set(d.pets.keys) == Set(names) && d.pets.values.allSatisfy { $0.model.snapshot != nil },
            "所有当前桌宠的首帧均已就绪")
        voice.reload()
        check(original == (voice.language, voice.muted, voice.silent, voice.volume),
            "运行中重新读取语音设置与启动一致")
        if CommandLine.arguments.contains("--check-local-library") {
            check(Set(LocalLibrary.active?.names ?? []) == Set(roster), "八位本地角色的清单与原皮可用")
            check(roster.allSatisfy { room.prefs.order.contains($0) && loadArt($0, "原图", limit: 260) != nil },
                  "八位本地角色均可显示")
            check(loadArt(samplePet, "原图") != nil && aiEngine.path.hasPrefix(Bundle.main.bundlePath + "/"),
                  "值班猫和程序代码仍使用应用自带资源")
        }
        if CommandLine.arguments.contains("--check-shared-recordings") {
            check(VoiceLibrary.root == nil && LocalLibrary.active != nil, "仅使用共享角色库与外部原声")
            for name in roster {
                let lines = voice.lines(name)
                let both = Voice.locales.allSatisfy { locale in
                    guard let clip = lines.compactMap({ $0[locale] }).first,
                          let url = voice.file(clip, name) else { return false }
                    return url.pathExtension == "wav" && ordinaryAsset(url, upTo: 24 << 20)
                }
                check(both, name + " 已连接共享的中日语音")
            }
        }
        let statusMenu = NSMenu()
        d.fill(statusMenu, d.mainPet)
        check(statusMenu.items.filter { $0.title == ProjectSupport.title && $0 is MenuAction }.count == 1,
              "菜单中有且仅有一个爱发电打赏入口")
        check(ProjectSupport.page.absoluteString == "https://afdian.com/a/wszzhylcfyyy",
              "打赏链接指向指定的 HTTPS 作者主页")
        check(NSApp.windows.allSatisfy { !$0.isVisible }, "启动检查全程离屏")
    }

    static func finish() {
        print("TOTAL", Audit.count, "FAILED", Audit.failed)
        fflush(stdout)
        if Audit.failed > 0 { exit(1) }
        NSApp.terminate(nil)
    }
}

// Exercise the signed executable, same app bundle resources, process pipes,
// real storage and playback. This path cannot be reached in a normal launch.
extension RuntimeChecks {
    static func aiSuite(_ d: Desk) {
        precondition(isAudit && d.noWindows && appHome.lastPathComponent.hasPrefix("Eridu-QA-"))
        let check = Audit.check
        let hub = AIHub.shared
        Voice.shared.volume = 0
        Voice.shared.muted = false
        Voice.shared.language = "zh"
        room.prefs.mode = "正常"
        hub.settings.mode = .balanced
        hub.settings.read = false
        hub.settings.history = true
        hub.settings.remember = true
        hub.choose("千夏", warm: false)
        hub.begin()
        let pet = Companion("千夏")
        d.pets["千夏"] = pet
        check(
            Bundle.main.bundleURL.pathExtension == "app" && aiEngine.path.hasPrefix(Bundle.main.bundlePath + "/"),
            "使用包内推理引擎")
        check(!hub.engine.running && hub.memory.error.isEmpty, "均衡模式常驻前端未启动模型")
        let again = CommandLine.arguments.contains("--verify-ai")
        var step = 0
        var pid: Int32 = 0
        var streaming = false
        var level = 0.0
        let started = instant
        if again {
            check(hub.memory.notes(hub.actor).contains { $0.text.contains("薄荷绿") }, "应用重启后私人记忆仍在")
            hub.newChat()
            hub.input = "我最喜欢什么颜色？请只说颜色。"
            hub.send()
        } else {
            hub.request("check")
        }
        Timer.scheduledTimer(withTimeInterval: 0.035, repeats: true) { timer in
            if instant - started > 180 || !hub.problem.isEmpty {
                check(false, hub.problem.isEmpty ? "包内联调超时" : hub.problem)
                timer.invalidate()
                hub.release()
                finish()
                return
            }
            if !hub.pendingReply.isEmpty { streaming = true }
            if hub.speaking { level = max(level, Voice.shared.speechLevel(for: hub.actor)) }
            if hub.busy || hub.speaking { return }
            if again {
                if step == 0 {
                    check(hub.reply.contains("绿"), "跨进程新会话用到了长期记忆")
                    print("RECALL", hub.reply)
                    if let note = hub.memory.notes(hub.actor).first(where: { $0.text.contains("薄荷绿") }) {
                        check(hub.memory.deleteMemo(hub.actor, note), "移除个人事实")
                        hub.privacyChange()
                    }
                    hub.newChat()
                    let q = "我最喜欢什么颜色？"
                    let ctx = hub.memory.context(hub.actor, query: q)
                    check(ctx.memories.isEmpty && ctx.messages.isEmpty && ctx.summary.isEmpty, "删除后无相关上下文")
                    hub.input = q
                    hub.send()
                } else {
                    print("AFTER DELETE", hub.reply)
                    check(!hub.reply.contains("薄荷绿"), "删除后新一轮无原记忆")
                    timer.invalidate()
                    hub.release()
                    finish()
                }
                step += 1
                return
            }
            switch step {
            case 0:
                check(hub.stats.verification.contains("两套模型"), "两套原模型逐字节 SHA-256 通过")
                hub.opened()
            case 1:
                pid = hub.engine.pid
                check(hub.stats.chat && !hub.stats.voice && pid > 0, "打开对话只预热文字")
                hub.input = "请记住我最喜欢的颜色是薄荷绿。"
                hub.send()
            case 2:
                print("TEXT", hub.reply, "FIRST", hub.stats.first, "TOKENS/S", hub.stats.rate)
                check(streaming && hub.log.last?.role == "assistant" && hub.reaction != nil, "主程序收到增量与正式回复")
                check(hub.memory.notes(hub.actor).contains { $0.text.contains("薄荷绿") }, "从用户原话提取记忆")
                hub.request("voice")
            case 3:
                check(hub.stats.voice && hub.engine.pid == pid, "同进程预热千夏语音")
                hub.settings.read = true
                hub.input = "说声晚安，只说四个字。"
                hub.send()
                print(
                    "SPEECH requested", hub.audioRequested, "allowed", hub.voiceAllowed, "read", hub.settings.read,
                    "warnings", hub.memoryWarnings)
            case 4:
                print(
                    "PLAY", hub.reply, "FIRST", hub.stats.first, "PACKET", hub.stats.speech, "START",
                    hub.stats.playback,
                    "DURATION", hub.stats.duration, "WALL", hub.stats.generation, "LEVEL", level, "RSS",
                    hub.stats.memory, "warnings", hub.memoryWarnings, "phase", hub.phase, "error", hub.problem)
                check(hub.stats.playback > 0 && hub.stats.duration > 0 && level > 0.01, "实际合成、播放时钟与口型同步")
                hub.choose("叶瞬光", warm: false)
                check(hub.log.isEmpty && hub.memory.notes("叶瞬光").isEmpty, "新角色没有继承记录")
                hub.settings.enabled = false
            default:
                if kill(pid, 0) == 0 { return }
                check(!hub.engine.running && hub.stats.memory == 0, "禁用 AI 后子进程已退出")
                check(NSApp.windows.allSatisfy { !$0.isVisible }, "未展示可见窗口")
                hub.settings.enabled = true
                timer.invalidate()
                finish()
            }
            step += 1
        }
    }
}
