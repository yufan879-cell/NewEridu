import AppKit
import Carbon
import Combine
import IOKit.ps
import ServiceManagement
import SwiftUI

let keyTitles = ["隐藏与恢复", "静音切换", "鼠标穿透", "召回伙伴", "随身文件站", "打开控制中心"]
let displayModes = ["正常", "活泼", "安静", "专注", "游戏", "会议", "深夜", "省电", "抽屉"]
let keyMap = Dictionary(
    uniqueKeysWithValues: zip(
        "ASDFH GZXCVB QWERYT 123465 9 780  OU IP LK J  N M".enumerated().filter { $0.element != " " }.map {
            String($0.element)
        },
        [
            0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 25, 26, 28, 29, 31, 32,
            34, 35, 37, 40, 38, 45, 46,
        ]))
let modifiers: [Int: String] = [6144: "⌃⌥", 6400: "⌃⌥⌘", 2304: "⌥⌘", 4352: "⌃⌘", 6656: "⌃⌥⇧", 768: "⇧⌘"]
private func receiveHotKey(_ next: EventHandlerCallRef?, _ event: EventRef?, _ p: UnsafeMutableRawPointer?) -> OSStatus
{
    var key = EventHotKeyID()
    guard let event,
        GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
            MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr, key.signature == 0x4552_4944
    else { return OSStatus(eventNotHandledErr) }
    let number = Int(key.id)
    DispatchQueue.main.async { room.controller?.command(number) }
    return noErr
}
final class KeyBindings {
    private var refs = [EventHotKeyRef]()
    private var handler: EventHandlerRef?
    func install(listenGlobally: Bool = true) {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs = []
        if handler == nil {
            var t = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), receiveHotKey, 1, &t, nil, &handler)
        }
        guard listenGlobally else { return }
        var errors = [Int]()
        for i in 0..<6 {
            var ref: EventHotKeyRef?
            let hot = EventHotKeyID(signature: 0x4552_4944, id: UInt32(i))
            let m = room.prefs.hotModifiers[i]
            guard let code = keyMap[room.prefs.hotLetters[i]], modifiers[m] != nil,
                RegisterEventHotKey(UInt32(code), UInt32(m), hot, GetApplicationEventTarget(), 0, &ref) == noErr,
                let ref
            else {
                errors.append(i)
                continue
            }
            refs.append(ref)
        }
        room.conflicts = errors
    }
}
final class PetWindow: NSPanel {
    // constrain(_:) already confines the logical pet. Let just the transparent
    // gutter cross a screen edge without AppKit moving the actor.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    init(pet: Companion) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 336), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        becomesKeyOnlyIfNeeded = true
        hidesOnDeactivate = false
        animationBehavior = .none
        ignoresMouseEvents = true
        contentView = DesktopStage(pet, rect: CGRect(origin: .zero, size: frame.size))
        title = pet.name
        isExcludedFromWindowsMenu = true
        sharingType = .readOnly
    }
}
final class MenuAction: NSMenuItem {
    var run: () -> Void = {}
    init(_ label: String, _ icon: String? = nil, run: @escaping () -> Void) {
        super.init(title: label, action: #selector(invoke), keyEquivalent: "")
        self.run = run
        target = self
        if let icon { image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
    }
    required init(coder: NSCoder) { fatalError() }
    @objc func invoke() { run() }
}
final class Desk: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    var pets = [String: Companion](), panels = [String: PetWindow]()
    var mainPet: Companion? { pets[room.primary] }
    // Interaction assigns the pet just before handing the drop to Station.
    // Switch at that moment, never on a later callback from an old batch.
    var receiver = "" {
        didSet {
            guard !receiver.isEmpty, !isAudit else { return }
            Station.shared.selectIntakeView()
        }
    }
    var center: NSWindow?, studio: NSWindow?, drawer: NSWindow?
    var item: NSStatusItem!
    let keys = KeyBindings()
    var clock: Timer?, heartbeat: Timer?
    var subscriptions = Set<AnyCancellable>()
    var second = 0, lastRotation = instant, energySaving = false, lastSun = 0
    var fps: Int {
        energySaving || room.prefs.mode == "省电" || room.prefs.mode == "深夜"
            ? 12
            : room.prefs.quality == "高画质"
                ? 55 : room.prefs.quality == "省电" ? 14 : room.prefs.quality == "自定义" ? room.prefs.fps : 32
    }
    var lastRate = 0
    private(set) var suspended = false
    var powerSourceBattery = false
    var noWindows = false
    func observePower() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(sleepNow), name: NSWorkspace.willSleepNotification, object: nil)
        nc.addObserver(self, selector: #selector(wakeNow), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(energyChanged), name: .NSProcessInfoPowerStateDidChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(energyChanged), name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
    }
    @objc func sleepNow() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { self.sleepNow() }
            return
        }
        guard !suspended else { return }
        suspended = true
        if !isAudit { AIHub.shared.release(); AIPanel.shared.dismiss() }
        Voice.shared.blocked = true
        for pet in pets.values {
            pet.clear()
            pet.motion = PortraitMotion()
            pet.speed = 0
        }
        updateClock()
        room.save()
        Voice.shared.flush()
        FlowHub.shared.flush()
    }
    @objc func wakeNow() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { self.wakeNow() }
            return
        }
        guard suspended else { return }
        suspended = false
        lastRotation = instant
        for p in pets.values {
            p.nextIdle = instant + 14
            p.nextVoice = instant + 75
            p.lastRender = 0
            p.motion = PortraitMotion()
            p.speed = 0
        }
        power()
        Study.shared.tick()
        if !isAudit { avoid() }
        refresh()
    }
    @objc func energyChanged() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { self.energyChanged() }
            return
        }
        power()
        updateClock()
    }
    private var canImport = false
    private var pendingPacks: [URL] = []

    func application(_ application: NSApplication, open urls: [URL]) {
        let packs = urls.filter { MediaArchive.type(of: $0) != nil }
        if !canImport { pendingPacks.append(contentsOf: packs); return }
        CastImporter.shared.enqueue(packs)
    }

    private func enableCastImport() {
        canImport = true
        CastImporter.shared.enqueue(pendingPacks)
        pendingPacks.removeAll()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        room.controller = self
        if isAudit && CommandLine.arguments.contains("--system-check") {
            noWindows = true
            observePower()
            keys.install(listenGlobally: false)
            if CommandLine.arguments.contains("--cast-open-check") {
                bindModules()
                rebuild()
                enableCastImport()
            }
            DispatchQueue.main.async { RuntimeChecks.run(self) }
            return
        }
        NSApp.setActivationPolicy(isAudit ? .accessory : .regular)
        installMenu()
        if !isAudit { keys.install() }
        bindModules()
        let menu = NSMenu()
        let editMenu = NSMenu(title: "编辑")
        for (label, act, key) in [
            ("撤销", "undo:", "z"), ("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"),
            ("全选", "selectAll:", "a"),
        ] {
            editMenu.addItem(withTitle: label, action: Selector(act), keyEquivalent: key)
        }
        let top = NSMenuItem()
        menu.addItem(top)
        top.submenu = NSMenu(title: "值班室")
        top.submenu?.addItem(MenuAction("导入八人包…", "person.2.badge.plus", run: CastImporter.shared.choose))
        top.submenu?.addItem(MenuAction("导入语音包…", "waveform.badge.plus", run: CastImporter.shared.chooseVoice))
        top.submenu?.addItem(MenuAction(ProjectSupport.title, "heart", run: ProjectSupport.open))
        top.submenu?.addItem(.separator())
        top.submenu?.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        top.submenu?.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenuItem()
        menu.addItem(edit)
        edit.submenu = editMenu
        NSApp.mainMenu = menu
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenChange), name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
        let nc = NSWorkspace.shared.notificationCenter
        observePower()
        nc.addObserver(
            self, selector: #selector(avoid), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        nc.addObserver(
            self, selector: #selector(avoid), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        power()
        if room.prefs.fixedDefault && room.prefs.order.contains(room.prefs.main) && !Study.shared.relayActive {
            room.prefs.active = [room.prefs.main]
            room.edit = room.primary
            room.prefs.modeList = "单人"
        }
        rebuild()
        if isAudit {
            Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { _ in Audit.run(self) }
            return
        }
        avoid()
        AIHub.shared.begin()
        heartbeat = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.pulse() }
        heartbeat?.tolerance = 0.2
        enableCastImport()
        if room.prefs.firstLaunch {
            room.prefs.firstLaunch = false
            open(.home)
        }
        if room.prefs.greeting {
            let date = FlowNaming.date("MM-dd")
            let text =
                date == room.prefs.birthday
                ? "生日快乐！"
                : date == "01-01"
                    ? "新年快乐！" : Date().timeIntervalSince(room.prefs.lastVisit) > 259200 ? "好久不见，欢迎回来。" : "今天一起值班吧。"
            mainPet?.speak((mainPet?.option.salutation ?? "绳匠") + "，" + text)
        }
    }
    func bindModules() {
        let voice = Voice.shared
        let study = Study.shared
        let station = Station.shared
        let flow = FlowHub.shared
        voice.allowsReaction = { name in
            room.prefs.reactive && !room.invisible && !room.prefs.paused && !Study.shared.focusing
                && room.prefs.active.contains(name)
        }
        study.onFocusStarted = {
            Voice.shared.stop()
            if !isAudit { AIHub.shared.checkMode() }
        }
        voice.preferredSource = { Wardrobe.choice("蕾米埃尔").preferredVoice }
        voice.onCaption = { [weak self] n, str in self?.pets[n]?.speak(str, duration: 4, caption: true) }
        voice.$language.dropFirst().sink { [weak self] _ in
            self?.pets.values.forEach {
                $0.resetInput()
                $0.bubbleUntil = 0
            }
        }.store(in: &subscriptions)
        study.onRelay = { names in room.activate(names, "接力") }
        study.petFrame = { [weak self] in self?.mainPet?.window?.petFrame }
        study.onEvent = { [weak self] text in
            guard let self else { return }
            let done = text.contains("结束") || text.contains("完成")
            self.mainPet?.react(done ? "成功" : "专注", 4, 4)
            let message = text.hasPrefix("开始专注") ? (self.mainPet?.data.focus ?? text) : text
            self.mainPet?.speak(message, duration: 5)
            if text.hasPrefix("专注结束") { voice.play(room.primary, event: "学习完成") }
        }
        station.onRecoveryNeeded = { [weak self, weak station] in
            guard let self, let station, !isAudit, !room.invisible else { return }
            let pet = self.pets[self.receiver] ?? self.mainPet
            self.receiver = ""
            // A failed drop on a pet has no success callback to open the shelf.
            if self.drawer?.isVisible == true && !station.browsing { return }
            station.floating.browsing = false
            station.showFloat(near: pet?.window?.petFrame)
        }
        station.onReceive = { [weak self] n, state in
            guard let self else { return }
            let pet = self.pets[self.receiver] ?? self.mainPet
            self.receiver = ""
            pet?.fileEvent(n, state)
            self.pets.values.forEach { $0.effect.needsDisplay = true }
            if ["收到", "重复", "大量", "超大"].contains(state), !isAudit, !room.invisible,
                self.drawer?.isVisible != true, !station.floatVisible
            {
                station.showFloat(near: pet?.window?.petFrame)
            }
        }
        station.onRoute = { [weak self] urls, index in
            if index < 2 {
                flow.inputs = urls
                self?.drawer?.orderOut(nil)
            }
            self?.open(index == 0 ? .convert : index == 1 ? .flows : .files)
        }
        flow.onResult = { station.results($0) }
        flow.onShare = { station.share($0) }
        flow.onEvent = { [weak self] kind, text in
            station.isBusy = flow.isBusy
            guard let p = self?.mainPet else { return }
            switch kind {
            case "voice": voice.play(p.name, event: text, force: true)
            case "notice": p.speak(text)
            case "action": p.react(text)
            case "start", "step":
                p.show(.file)
                p.react("专注", 4)
                p.speak(String(text.prefix(50)))
            case "success", "fail":
                let ok = kind == "success"
                p.react(ok ? "成功" : "失败", 3, 4, mix: !ok)
                p.speak(String(text.prefix(60)))
                voice.play(p.name, event: ok ? "转换完成" : "失败")
                if !ok { journal(text) }
            default: break
            }
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        open(.home)
        return true
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if CastImporter.shared.busy {
            open(.home)
            return .terminateCancel
        }
        if FlowHub.shared.isBusy || Station.shared.saving {
            let a = NSAlert()
            a.messageText = "还有文件正在处理"
            a.informativeText = "退出会中断处理，未写完的结果可能不可用。"
            a.addButton(withTitle: "继续处理")
            a.addButton(withTitle: "退出")
            if a.runModal() == .alertFirstButtonReturn { return .terminateCancel }
            FlowHub.shared.cancel()
        }
        return .terminateNow
    }
    func applicationWillTerminate(_ n: Notification) {
        AIHub.shared.release()
        AIPanel.shared.dismiss()
        clock?.invalidate()
        heartbeat?.invalidate()
        Voice.shared.stop()
        Voice.shared.flush()
        FlowHub.shared.shutdown()
        room.prefs.lastVisit = Date()
        room.save()
        Study.shared.stopGame()
        if noWindows {
            print("PASS 应用正常终止，核验写盘", fm.fileExists(atPath: roomFile.path))
            fflush(stdout)
        }
    }
    func installMenu() {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "cat.fill", accessibilityDescription: "新艾利都值班室")
        item.button?.toolTip = "新艾利都值班室"
        let m = NSMenu()
        m.delegate = self
        item.menu = m
    }
    // Query the process on demand, without a polling timer. phys_footprint
    // is the charge to this process, separate from the local AI worker.
    private func memoryItem() -> NSMenuItem? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { value in
            value.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let text = String(format: "主程序内存 %.1f MiB", Double(info.phys_footprint) / 1_048_576)
        let label = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        label.isEnabled = false
        label.toolTip = "仅本进程的物理内存占用，不含独立的 AI 模型进程。"
        return label
    }
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(MenuAction("打开值班室", "house") { room.open(.home) })
        menu.addItem(MenuAction("动作与互动", "figure.wave") { room.open(.motion) })
        menu.addItem(MenuAction("随身文件站", "tray") { room.open(.files) })
        if let label = memoryItem() {
            menu.addItem(.separator())
            menu.addItem(label)
        }
        return menu
    }
    func menuNeedsUpdate(_ menu: NSMenu) { fill(menu, mainPet) }
    func context(_ pet: Companion, _ event: NSEvent) {
        let menu = NSMenu()
        fill(menu, pet)
        NSMenu.popUpContextMenu(menu, with: event, for: pet)
    }
    func fill(_ menu: NSMenu, _ pet: Companion?) {
        menu.removeAllItems()
        let n = pet?.name ?? room.primary
        menu.addItem(MenuAction("值班室   ·   " + room.display(n), "house.fill") { room.open(.home) })
        if hasBundledAI && roster.contains(n) {
            menu.addItem(MenuAction("和她聊天", "bubble.left.and.bubble.right.fill") {
                AIPanel.shared.show(n)
            })
        }
        let modes = NSMenuItem(title: "值班模式 · " + room.prefs.mode, action: nil, keyEquivalent: "")
        modes.submenu = NSMenu()
        for mode in displayModes {
            let item = MenuAction(mode + "模式") {
                guard room.prefs.mode != mode else { return }
                room.prefs.mode = mode
                self.rebuild()
            }
            item.state = room.prefs.mode == mode ? .on : .off
            if mode == "活泼" { item.toolTip = "循环表演当前衣装的动作，随机播放本角色的收藏馆对白。" }
            modes.submenu?.addItem(item)
        }
        menu.addItem(modes)
        menu.addItem(PetSize.menu(for: n, includeTeam: menu === item?.menu))
        if let idle = idleSubmenu(n, pet) { menu.addItem(idle) }
        for key in ["原图", "Q 版"] {
            let change = MenuAction(labelForStyle(n, key)) { room.chooseStyle(n, key) }
            change.state = room.style(n) == key ? .on : .off
            menu.addItem(change)
        }
        if let looks = Wardrobe.collection[n] {
            let skins = NSMenuItem(title: "皮肤 · " + Wardrobe.choice(n).title, action: nil, keyEquivalent: "")
            skins.submenu = NSMenu()
            for item in looks where !item.staticOnly {
                let pick = MenuAction(item.title) { Wardrobe.wear(n, item) }
                pick.state = Wardrobe.choice(n).id == item.id ? .on : .off
                skins.submenu?.addItem(pick)
            }
            menu.addItem(skins)
            if let scene = Wardrobe.choice(n).stage?.spotlight, room.opt(n).showDrawings {
                menu.addItem(MenuAction("招牌演出 · " + scene.title, "sparkles") { room.audition(n, 8) })
            }
            let key = Wardrobe.choice(n).detail
            if let gait = WalkStyle.all[key], WalkArt.available(key), room.style(n) == "原图" {
                let step = MenuAction("走一段 · " + gait.title, "figure.walk") {
                    _ = (pet ?? room.controller?.pets[n])?.takeWalk(manual: true)
                }
                step.isEnabled = (pet ?? room.controller?.pets[n])?.mayWalk == true
                menu.addItem(step)
            }
            if let clips = Wardrobe.choice(n).stage?.clips {
                for face in [false, true] {
                    let group = NSMenuItem(title: face ? "专属表情" : "专属动作", action: nil, keyEquivalent: "")
                    group.submenu = NSMenu()
                    for (index, clip) in clips.enumerated() {
                        group.submenu?.addItem(
                            MenuAction(face ? clip.expression : clip.title) {
                                room.audition(n, index, faceOnly: face)
                            })
                    }
                    menu.addItem(group)
                }
            }
            if let labels = DrawnPose.titles[Wardrobe.choice(n).detail] {
                let large = NSMenuItem(title: "动态姿势", action: nil, keyEquivalent: "")
                large.submenu = NSMenu()
                for (i, label) in labels.enumerated() {
                    large.submenu?.addItem(
                        MenuAction(label) {
                            if room.style(n) != "原图" { room.chooseStyle(n, "原图") }
                            pet?.poseCard(i)
                        })
                }
                menu.addItem(large)
            }
            menu.addItem(MenuAction("专属互动 · " + Wardrobe.choice(n).detail) { pet?.wardrobeEvent() })
        }
        menu.addItem(
            MenuAction("外观与画风…", "paintpalette") {
                room.edit = n
                room.open(.looks)
            })
        if n == "千夏" { menu.addItem(MenuAction("再听一次 · 讨厌！", "waveform") { pet?.egg() }) }
        if n == "星见雅" {
            menu.addItem(
                MenuAction("赠送蜜瓜") {
                    pet?.show(.melon)
                    pet?.discover("蜜瓜观察")
                    pet?.speak("纹路很整齐，记下了。")
                    Voice.shared.respond(n, event: "开心", fallback: "点击")
                })
        }
        menu.addItem(
            MenuAction(Station.shared.floatVisible ? "收起中转站" : "展开中转站", "rectangle.stack.fill") {
                if !isAudit { Station.shared.toggleFloat(near: pet?.window?.petFrame) }
            })
        menu.addItem(MenuAction("中转站 · 浏览文件夹", "folder") {
            if !isAudit {
                Station.shared.floating.browsing = true
                Station.shared.showFloat(near: pet?.window?.petFrame)
            }
        })
        menu.addItem(MenuAction("中转站 · 微信收件", "square.and.arrow.down") {
            if !isAudit {
                let station = Station.shared
                station.selectIntakeView()
                station.showFloat(near: pet?.window?.petFrame)
            }
        })
        menu.addItem(MenuAction("随身文件站  ·  \(Station.shared.count)", "tray.fill") { room.open(.files) })
        menu.addItem(MenuAction("专注与学习", "timer") { room.open(.focus) })
        menu.addItem(
            MenuAction("一起捉虫", "ladybug.fill") {
                room.open(.games)
                if let bug = StudyGameMode.allCases.first { Study.shared.showGame(bug) }
            })
        let group = NSMenuItem(title: "换班", action: nil, keyEquivalent: "")
        group.submenu = NSMenu()
        for name in room.prefs.order {
            let x = MenuAction(room.display(name)) { room.activate([name]) }
            x.state = room.prefs.active.contains(name) ? .on : .off
            group.submenu?.addItem(x)
        }
        if Set(trio).isSubset(of: room.prefs.order) {
            group.submenu?.addItem(MenuAction("挽昼三人") { room.activate(trio, "三人") })
        }
        menu.addItem(group)
        for text in FlowHub.shared.pinned { menu.addItem(MenuAction(text, "bolt.fill") { self.launch(text) }) }
        menu.addItem(.separator())
        let labels = [
            room.prefs.hidden ? "恢复显示" : "隐藏桌宠", Voice.shared.muted ? "恢复声音" : "静音", room.prefs.pass ? "恢复互动" : "鼠标穿透",
            "召回并恢复控制",
        ]
        for i in 0...3 { menu.addItem(MenuAction(labels[i]) { self.command(i) }) }
        menu.addItem(
            MenuAction(room.prefs.paused ? "继续动画" : "暂停动画") {
                room.prefs.paused.toggle()
                self.refresh()
            })
        menu.addItem(
            MenuAction("打开角色工坊") {
                room.edit = n
                room.open(.workshop)
            })
        menu.addItem(.separator())
        if let label = memoryItem() { menu.addItem(label) }
        menu.addItem(MenuAction("导入八人包…", "person.2.badge.plus", run: CastImporter.shared.choose))
        menu.addItem(MenuAction("导入语音包…", "waveform.badge.plus", run: CastImporter.shared.chooseVoice))
        menu.addItem(MenuAction(ProjectSupport.title, "heart", run: ProjectSupport.open))
        menu.addItem(MenuAction("退出值班室") { NSApp.terminate(nil) })
    }
    func launch(_ text: String) {
        let station = Station.shared
        let files = station.items.filter { station.selected.contains($0.id) && !$0.missing }.map(\.url)
        FlowHub.shared.inputs = files
        station.hold(FlowHub.shared.inputs)
        open(.flows)
        FlowHub.shared.launch(text)
    }
    func command(_ i: Int) {
        switch i {
        case 0:
            room.prefs.hidden.toggle()
            refresh()
        case 1: Voice.shared.muted.toggle()
        case 2:
            room.prefs.pass.toggle()
            refresh()
        case 3: recall()
        case 4: open(.files)
        case 5: open(.home)
        default: break
        }
    }
    func recall() {
        room.prefs.pass = false
        room.prefs.paused = false
        room.prefs.hidden = false
        room.prefs.mode = "正常"
        room.prefs.desktop = false
        for name in room.prefs.active { room.prefs.options[name]?.lastPosition = [] }
        rebuild()
    }
    func rebuild() {
        lastRotation = instant
        for p in pets.values {
            p.resetInput()
            p.stopGameIdle()
            p.resetDance()
            p.model.retire()
        }
        for w in panels.values {
            w.orderOut(nil)
            w.contentView = nil
            w.close()
        }
        panels = [:]
        pets = [:]
        let selected = room.prefs.mode == "省电" ? Array(room.prefs.active.prefix(1)) : room.prefs.active
        for name in selected {
            let p = Companion(name)
            let w = PetWindow(pet: p)
            pets[name] = p
            panels[name] = w
            if p.model.snapshot == nil { room.warning = name + " 缺少可读立绘，请到角色工坊检查。" }
        }
        Study.shared.pet = room.primary
        Study.shared.trio = Set(selected).isSuperset(of: trio)
        FlowHub.shared.actorName = room.primary
        refresh()
        if let p = pets["叶瞬光"], room.prefs.feather && !room.invisible {
            room.prefs.feather = false
            p.show(.feather, 5)
            p.speak("日记里掉出一根羽毛……")
            p.discover("羽毛书签")
        }
    }
    func refresh() {
        let s = room.prefs
        let blocked = room.invisible || s.paused || suspended
        Voice.shared.blocked = blocked
        if !isAudit { AIHub.shared.checkMode() }
        if !isAudit {
            if room.invisible || suspended {
                Station.shared.hideFloat(temporarily: true)
            } else {
                Station.shared.restoreFloat()
            }
        }
        if blocked || s.mode == "专注" { Study.shared.stopGame() }
        for (i, n) in s.active.enumerated() {
            guard let w = panels[n], let p = pets[n] else { continue }
            p.finishWalk()
            let o = p.option
            p.reload()
            w.alphaValue = o.opacity * (s.mode == "深夜" ? 0.80 : 1)
            w.level =
                s.desktop
                ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
                : s.above ? .floating : .normal
            w.collectionBehavior =
                s.spaces ? [.canJoinAllSpaces, .stationary, .ignoresCycle] : [.moveToActiveSpace, .ignoresCycle]
            w.ignoresMouseEvents = s.pass || blocked
            let main = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 780)
            let screen = PetSize.display(for: o.lastPosition, screens: NSScreen.screens.map(\.visibleFrame), fallback: main)
            let size = p.panelSize(o.size, in: screen)
            let right = main.maxX - size.width - 12
            let columns = max(1, Int(main.width / (size.width * 0.78)))
            var pos = CGPoint(
                x: right - Double(i % columns) * size.width * 0.78,
                y: main.minY + 12 + Double(i / columns) * size.height * 0.88)
            if o.lastPosition.count == 2 { pos = CGPoint(x: o.lastPosition[0], y: o.lastPosition[1]) }
            w.placePet(CGRect(origin: pos, size: size))
            constrain(p)
            if i > 0 && collides(w, at: w.petFrame.origin) {
                for j in 0..<columns {
                    let v = CGPoint(x: right - Double(j) * size.width * 0.78, y: main.minY + 10)
                    if !collides(w, at: v) {
                        w.movePet(v)
                        break
                    }
                }
            }
            p.reload()
            p.arrange()
            p.effect.needsDisplay = true
            if blocked {
                p.resetDance()
                p.clear()
                if s.paused && !room.invisible && !suspended {
                    p.arrange()
                    p.model.update(Pose())
                }
            }
            if room.invisible || noWindows { w.orderOut(nil) } else { w.orderFrontRegardless() }
        }
        updateClock()
    }
    func collides(_ window: NSWindow, at pos: CGPoint) -> Bool {
        let f = CGRect(origin: pos, size: window.petFrame.size)
        return panels.values.contains { other in
            if other === window || !other.isVisible { return false }
            return f.insetBy(dx: f.width * 0.19, dy: 8).intersects(
                other.petFrame.insetBy(dx: other.petFrame.width * 0.19, dy: 8))
        }
    }
    func constrain(_ pet: Companion, snap: Bool = false) {
        guard let win = pet.window, let main = NSScreen.main else { return }
        let available = NSScreen.screens.map(\.visibleFrame)
        let layout = ScreenLayout.constrained(win.petFrame, screens: available, primary: main.visibleFrame)
        if win.petFrame != layout { win.placePet(layout) }
        let f = (win.screen ?? main).visibleFrame
        var pos = win.petFrame.origin
        let right = f.maxX - win.petFrame.width
        pos.x = max(f.minX, min(right, pos.x))
        pos.y = max(f.minY, min(f.maxY - win.petFrame.height, pos.y))
        if snap && room.prefs.snap {
            if pos.x - f.minX < 22 || right - pos.x < 22 || pos.y - f.minY < 22 {
                if pos.x - f.minX < 22 { pos.x = f.minX }
                if right - pos.x < 22 { pos.x = right }
                if pos.y - f.minY < 22 { pos.y = f.minY }
                pet.react("坐下", 6, 6)
            }
        }
        if snap && collides(win, at: pos) {
            pos =
                ScreenLayout.constrained(
                    CGRect(origin: pet.initial, size: win.petFrame.size), screens: available, primary: main.visibleFrame
                ).origin
        }
        win.movePet(pos)
        if snap { pet.savePosition(pos) }
    }
    @objc func screenChange() {
        power()
        refresh()
    }
    @objc func avoid() {
        let front = NSWorkspace.shared.frontmostApplication
        let id = front?.bundleIdentifier ?? ""
        let list = room.prefs.avoidApps.components(separatedBy: CharacterSet(charactersIn: ",，\n")).map {
            $0.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
        var flag = list.contains(id) || list.contains(front?.localizedName ?? "")
        if !flag, room.prefs.avoidFull, let front, front.processIdentifier != ProcessInfo.processInfo.processIdentifier,
            let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        {
            for info in windows
            where info[kCGWindowOwnerPID as String] as? pid_t == front.processIdentifier
                && info[kCGWindowLayer as String] as? Int == 0
            {
                if let b = info[kCGWindowBounds as String] as? [String: Double],
                    NSScreen.screens.contains(where: {
                        abs($0.frame.width - (b["Width"] ?? 0)) < 2 && abs($0.frame.height - (b["Height"] ?? 0)) < 2
                    })
                {
                    flag = true
                    break
                }
            }
        }
        if room.autoHidden != flag {
            room.autoHidden = flag
            refresh()
        }
    }
    func power() {
        var battery = false
        if let source = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() {
            battery = (IOPSGetProvidingPowerSourceType(source)?.takeUnretainedValue() as String?) == "Battery Power"
        }
        applyPower(
            battery: battery, low: ProcessInfo.processInfo.isLowPowerModeEnabled,
            thermal: ProcessInfo.processInfo.thermalState.rawValue)
    }
    func applyPower(battery: Bool, low: Bool, thermal: Int) {
        powerSourceBattery = battery
        energySaving = room.prefs.lowPower && (battery || low || thermal >= 2)
    }
    // The 50 Hz cels use a 60 Hz main-loop clock in the two adaptive quality
    // modes. Custom frame limits and power policies keep their own cadence.
    var displayRate: Int {
        guard !room.invisible, !room.prefs.paused, !suspended else { return 0 }
        if !energySaving, room.prefs.reactive,
            ["均衡", "高画质"].contains(room.prefs.quality), pets.values.contains(where: { $0.gameRun != nil })
        { return 60 }
        return fps
    }
    func updateClock() {
        let rate = displayRate
        guard rate != lastRate else { return }
        lastRate = rate
        clock?.invalidate()
        clock = nil
        guard rate > 0 else { return }
        let timer = Timer(timeInterval: 1 / Double(rate), repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = instant
            let regular = self.fps
            for p in self.pets.values { p.tick(now, fps: p.gameRun == nil ? regular : rate) }
        }
        timer.tolerance = 0.002
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }
    func pulse() {
        guard !suspended else { return }
        second += 1
        if !isAudit { AIHub.shared.pulse() }
        if second % 4 == 0 { avoid() }
        if second % 20 == 0 {
            power()
            updateClock()
        }
        if room.invisible || room.prefs.paused { return }
        if second % 10 == 0 {
            for n in Array(pets.keys) { room.prefs.options[n]?.seconds += 10 }
            room.prefs.minutes[FlowNaming.date("yyyy-MM-dd"), default: 0] += 10
        }
        guard !Study.shared.focusing && room.prefs.reactive else { return }
        if second % 120 == 0 && room.prefs.mode == "正常" { link() }
        if ["轮换", "随机"].contains(room.prefs.modeList) && instant - lastRotation > Double(room.prefs.rotate * 60) {
            let pool = room.prefs.order.filter { room.opt($0).pool }
            if let next = pool.first {
                let i = (pool.firstIndex(of: room.primary) ?? -1) + 1
                room.activate(
                    [
                        room.prefs.modeList == "随机"
                            ? pool.filter { $0 != room.primary }.randomElement() ?? next : pool[i % pool.count]
                    ], room.prefs.modeList)
            }
        }
    }
    func link() {
        if let master = pets["仪玄"], let student = pets["叶瞬光"] {
            master.show(.bird)
            master.speak("青溟，去还书签。")
            student.show(.book)
            student.speak("谢谢师父！")
            student.discover("师徒")
        }
        if Study.shared.trio {
            for (i, n) in trio.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 1.1) { [weak self] in
                    guard let p = self?.pets[n], !p.paused else { return }
                    p.react("挥手")
                    p.speak(["值班簿已核对。", "我来保护！", "下一班交给我！"][i])
                    p.discover("三人交班")
                }
            }
            pets["蕾米埃尔"]?.speak("还少一枚印章吧？")
        }
        if !room.prefs.melody.isEmpty {
            for p in pets.values where p.name != "千夏" {
                p.echo = room.prefs.melody.map { $0 + instant }
                p.discover("节奏模仿")
            }
        }
    }
    func open(_ target: Page) {
        if noWindows { return }
        let win: NSWindow
        if target == .workshop {
            if studio == nil { studio = makeWindow("角色工坊", Workshop(), size: CGSize(width: 960, height: 720)) }
            win = studio!
        } else if target == .files {
            if drawer == nil {
                drawer = makeWindow(
                    "随身文件站", StationPage(storage: false).padding(16), size: CGSize(width: 880, height: 620))
            }
            win = drawer!
        } else {
            room.page = target
            if center == nil { center = makeWindow("新艾利都值班室", ControlCenter(), size: CGSize(width: 1100, height: 756)) }
            win = center!
        }
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow else { return }
        if w === center { center = nil }
        if w === drawer { drawer = nil }
        if w === studio { studio = nil }
    }
    func makeWindow<V: View>(_ title: String, _ view: V, size: CGSize) -> NSWindow {
        let w = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.titled, .resizable, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered,
            defer: false)
        w.title = title
        w.delegate = self
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.isMovableByWindowBackground = true
        let host = NSHostingView(rootView: ParentView(child: view))
        host.sizingOptions = []
        w.contentView = host
        w.minSize = CGSize(width: min(size.width, 925), height: 600)
        w.center()
        w.setFrameAutosaveName("Eridu." + title)
        return w
    }
}
struct ParentView<Child: View>: View {
    @ObservedObject var session = room
    var child: Child
    @Environment(\.colorScheme) var scheme
    var body: some View {
        let pigment =
            scheme == .dark ? session.pigment : session.prefs.theme == "荧光绿" ? Color(ink: "537600") : session.pigment
        return child.background(Color(nsColor: .windowBackgroundColor)).tint(pigment).accentColor(pigment).frame(
            maxWidth: .infinity, maxHeight: .infinity
        ).preferredColorScheme(session.scheme)
    }
}
