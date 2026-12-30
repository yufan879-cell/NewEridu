import AppKit

var instant: Double { ProcessInfo.processInfo.systemUptime }
enum Overlay: String {
    case none = ""
    case stump = "木桩"
    case bird = "青溟鸟"
    case pen = "笔"
    case sun = "太阳"
    case cursor = "光标"
    case shield = "盾牌"
    case note = "谱纸"
    case card = "再戳一次"
    case flip = "换我戳你"
    case feather = "羽毛"
    case book = "日记"
    case file = "文件"
    case melon = "蜜瓜"
    case tea = "茶"
    case headphone = "耳机"
    case pile = "文件堆"
}
final class Companion: NSView, NSDraggingSource {
    let name: String
    let data: Profile
    let model = Puppet()
    let gameStage = IdleCanvas(frame: .zero)
    var gameRun: IdleRun? {
        didSet {
            if let desk = room.controller, desk.clock != nil, (oldValue == nil) != (gameRun == nil) {
                desk.updateClock()
            }
            NotificationCenter.default.post(name: .idleStageChanged, object: name)
        }
    }
    var nextGameIdle = instant + Double.random(in: 16...41)
    var gameDeck = IdleDraw()
    var dance: CelRun?
    var cue: Cue? {
        didSet {
            if oldValue?.reel == .run && cue?.reel != .run { model.pose.strideFrame = nil }
            if (oldValue?.face == false) != (cue?.face == false) {
                model.pose.stageWide = cue?.face == false
                arrange()
            }
        }
    }
    var prior: Pose? {
        didSet {
            if (oldValue?.cel != nil) != (prior?.cel != nil), dance == nil, performance?.drawings != true {
                arrange()
                effect.needsDisplay = true
            }
        }
    }
    var walkRun: WalkRun?
    var resizeAnchor: PetSize.Anchor?
    var wideStage: Bool { cue?.face == false || walkRun != nil || dance != nil || performance?.drawings == true || prior?.cel != nil }
    var queuedPose: (Int, Double, Bool)?
    var quietTurns = 0
    let effect = InkView()
    var motion = PortraitMotion()
    var performance: PerformanceRun? {
        didSet {
            if (oldValue?.drawings == true) != (performance?.drawings == true), dance == nil {
                arrange()
                effect.needsDisplay = true
            }
        }
    }
    var lastMove = -1
    private var idleDeck = [Int]()
    var lively = LivelyRoutine()
    private var stationExport: StationExport?
    private var pressedFiles = [URL]()
    var wingAt = -100.0, wingSide = 0.0
    var worn = ""
    var costumeAt = -100.0
    var option: PetOptions { room.opt(name) }
    var moving = false, hovering = false, near = false, peeking = false, draggingFile = false, dropping = false
    var down = CGPoint.zero, initial = CGPoint.zero, lastAt = CGPoint.zero, gaze = CGPoint.zero
    var pressed = false, downAt = 0.0, region = "", moved = 0.0, shakes = 0, lastSign = 0, hoverAt = 0.0
    var taps = TapSequence(), beat = [Double](), echo = [Double](), knock = 0, feathers = 0
    var action = "出场", mood = "平静", priority = 0, current = "", special = ""
    var start = instant, until = instant + 1.5, lastAction = instant, nextIdle = instant + 16, lastRender = 0.0,
        lastOverload = 0.0, nextVoice = instant + 75
    var captionRun: CaptionPages?
    var badge = Overlay.none, badgeUntil = 0.0, bubble = "", bubbleUntil = 0.0, switchUntil = 0.0
    var reactionAt = 0.0, gravityY = 0.0, speed = 0.0, drift = 0.0, lastTick = instant, lean = 0.0, arm = 0.0,
        seat = 0.0
    var repeatStroke = 0.0, lastStroke = CGPoint.zero, circle = 0.0, lastAngle: Double?, idleHistory = ""
    var comboID = 0, score = 0
    var propRect: CGRect {
        if name == "蕾米埃尔", current == "原图", prop == .feather {
            let edge = max(29, min(47, bounds.width * 0.14))
            return CGRect(x: bounds.maxX - edge - 7, y: bounds.height * 0.16, width: edge, height: edge)
        }
        return CGRect(
            x: bounds.midX + bounds.width * 0.116, y: bounds.height * 0.34, width: bounds.width * 0.29,
            height: bounds.height * 0.187)
    }
    var fileRect: CGRect {
        CGRect(x: bounds.width * 0.08, y: bounds.height * 0.22, width: bounds.width * 0.22, height: bounds.width * 0.19)
    }
    var hasFile: Bool { !Station.shared.badgeURLs.isEmpty }
    var prop: Overlay {
        if gameRun != nil { return .none }
        if badge != .none { return badge }
        if !room.prefs.buttons || walkRun != nil || performance?.drawings == true || prior?.cel != nil
            || (name == "千夏" && (instant < switchUntil || (action == option.reaction && priority >= 5)))
        {
            return .none
        }
        switch name {
        case "千夏": return .note
        case "仪玄": return .bird
        case "蕾米埃尔": return .feather
        default: return .none
        }
    }
    var paused: Bool { room.prefs.paused || room.invisible }
    init(_ name: String) {
        self.name = name
        data = Profile.get(name)
        super.init(frame: .zero)
        wantsLayer = true
        effect.owner = self
        addSubview(model)
        gameStage.isHidden = true
        addSubview(gameStage)
        addSubview(effect)
        registerForDraggedTypes(Station.dropTypes)
        reload()
    }
    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { bounds.contains(point) ? self : nil }
    override func layout() {
        super.layout()
        arrange()
    }
    func arrange() {
        effect.frame = bounds
        let h = PetSize.fittedHeight(bounds.size, aspect: model.aspect)
        var y = option.foot - h * PetSize.baselineOffset
        if room.prefs.mode == "抽屉" && !peeking { y -= h * 0.77 }
        let portrait = CGRect(x: bounds.midX - h * model.aspect * 0.5, y: y, width: h * model.aspect, height: h)
        var paint = bounds
        var live = portrait
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let run = gameRun, h > 0 {
            let pack = run.pack
            let reference = h * DesktopProjection.art * run.relativeHeight
            let sole = y + h * DesktopProjection.padding
            let entry = pack.clip.entryOffset(for: name)
            let view = IdlePlacement(pack, in: bounds, height: reference, baseline: sole, entry: entry)
            let area = view.box(pack.extent).insetBy(dx: -2, dy: -2).integral
            gameStage.frame = area
            gameStage.register(height: reference, baseline: sole - area.minY, anchor: bounds.midX - area.minX, entry: entry)
            paint = paint.union(area)
        } else {
            gameStage.frame = bounds
            if wideStage {
                let reach = max(DesktopProjection.fullAspect, model.aspect)
                live = DesktopProjection.canvas(center: bounds.midX, y: y, height: h, width: h * reach)
                paint = paint.union(live)
            }
        }
        model.desktopCanvas = wideStage && gameRun == nil
        if model.frame != live { model.frame = live }
        (superview as? DesktopStage)?.show(paint)
        CATransaction.commit()
    }
    func reload() {
        let o = option
        let desired = instant < switchUntil ? special : room.style(name)
        let frame =
            desired == OfficialPrint.style ? nil : FrameAssets.frame(name, o, action, elapsed: max(0, instant - start))
        let chosen = frame ?? o.styles[desired] ?? desired
        let look = Wardrobe.choice(name)
        let outfit = chosen == "原图" ? look.file : (chosen == OfficialPrint.style ? o.officialPrint ?? "" : "")
        model.still =
            chosen == OfficialPrint.style || frame != nil || ((!o.animate || look.staticOnly) && desired == "原图")
        if let run = gameRun, chosen != current || worn != outfit || !mayPlayGameIdle
            || (!run.manual && !permitsGameIdle) {
            stopGameIdle()
        }
        if walkRun != nil && (model.still || chosen != current || worn != outfit || !mayWalk) {
            finishWalk()
        }
        if model.still {
            resetDance()
            performance = nil
            model.pose.cel = nil
            model.pose.stageWide = false
        }
        if !o.showDrawings, cue?.reel != nil {
            cue?.reel = nil
            model.pose.cel = nil
        }
        if !o.showDrawings && (performance?.drawings == true || prior?.cel != nil) {
            prior = nil
            performance?.drawings = false
            model.pose.cel = nil
            model.pose.stageWide = false
        }
        guard current != chosen || worn != outfit else { return }
        resetDance()
        quietTurns = 0
        idleDeck.removeAll()
        gameDeck = IdleDraw()
        lively = LivelyRoutine()
        lastMove = -1
        performance = nil
        motion = PortraitMotion()
        costumeAt = -100
        wingAt = -100
        worn = outfit
        current = chosen
        model.load(name, chosen)
        if chosen == "原图" && !look.staticOnly { model.registerPortrait(look.detail) }
        if chosen == "原图", !model.still, o.showDrawings { WalkArt.prepare(look.detail) }
        arrange()
        lastRender = 0
        effect.needsDisplay = true
    }
    func point(_ pos: CGPoint) -> CGPoint {
        if let p = gamePoint(pos) { return p }
        let f = model.frame
        return CGPoint(x: (pos.x - f.minX) / max(1, f.width), y: 1 - (pos.y - f.minY) / max(1, f.height))
    }
    func area(_ pos: CGPoint) -> String {
        if fileRect.contains(pos) && hasFile { return "文件" }
        if propRect.contains(pos) && prop != .none && prop != .stump { return prop.rawValue }
        if badge == .stump { return "木桩" }
        var f = point(pos)
        if let frame = model.pose.strideFrame, frame.alpha > 0.5 {
            return frame.zone(f, in: model.frame.size, bound: option.bindings["道具"] != nil || option.voices["道具"] != nil)
        }
        if let cel = model.pose.cel, cel.alpha > 0.5 {
            let face = cel.headBox(model.frame.size)
            if face.insetBy(dx: -0.03, dy: -0.04).contains(f) { return f.y < face.midY ? "头部" : "脸部" }
            if let pin = cel.mesh.registration {
                let size = model.frame.size
                let tip = cel.projected(9, at: 38, in: size)
                let hip = cel.projected(0, at: 10, in: size)
                let tipHit =
                    hypot((tip.x - f.x) * size.width, (tip.y - f.y) * size.height) < face.width * size.width * 0.74
                let tail = cel.projected(8, at: 34, in: size)
                let feather =
                    hypot((tail.x - f.x) * size.width, (tail.y - f.y) * size.height) < face.width * size.width * 0.65
                let wingHit =
                    pin.winged
                    && (feather
                        || (abs(f.x - hip.x) > face.width * 0.88
                            && (pin.lowerWing ? f.y > face.midY + face.height : f.y < hip.y + face.height * 1.4)))
                if tipHit || wingHit {
                    let o = option
                    if o.bindings["道具"] != nil || o.voices["道具"] != nil { return "道具" }
                    if wingHit || (pin.winged && pin.side == 0) { return f.x < hip.x ? "左翼" : "右翼" }
                    return "衣装"
                }
            }
            return f.y < face.minY ? "耳朵" : "身体"
        }
        if model.desktopCanvas {
            let frame = DesktopProjection.portrait(in: model.frame, aspect: model.aspect)
            let fitted = frame.height
            f.x = (pos.x - frame.midX) / max(1, fitted * model.aspect) + 0.5
            f.y = 1 - (pos.y - frame.minY) / max(1, fitted)
        }
        let p = model.sourcePoint(CGPoint(x: (f.x - 0.5) / 0.91 + 0.5, y: (f.y - 0.5) / 0.91 + 0.5))
        // A hair accessory can sit inside the default ear or head zone.
        // Preserve manual bindings and let the center of the accessory respond.
        if name == "大挽昼", current == "原图", Wardrobe.choice(name).detail == "发饰",
            let hair = option.zones["道具"]?.rect,
            hair.insetBy(dx: hair.width * 0.17, dy: hair.height * 0.17).contains(p),
            ["耳朵", "头部", "道具"].allSatisfy({ option.bindings[$0] == nil && option.voices[$0] == nil })
        {
            return "衣装"
        }
        if model.plumeID > 0, !model.still, abs(p.x - 0.5) > (model.plumeID > 2 ? 0.195 : 0.22),
            model.plumeID > 2 ? p.y > 0.35 : p.y < 0.66,
            option.zones["道具"]?.rect.contains(p) != true,
            !option.zones.contains(where: {
                (option.bindings[$0.key] != nil || option.voices[$0.key] != nil) && $0.value.rect.contains(p)
            })
        {
            return p.x < 0.5 ? "左翼" : "右翼"
        }
        for z in ["脸部", "耳朵", "头部", "道具", "饰品", "身体"] {
            if option.zones[z]?.rect.contains(p) == true {
                if z == "道具", current == "原图", Wardrobe.collection[name] != nil,
                    option.bindings[z] == nil && option.voices[z] == nil
                {
                    return "衣装"
                }
                return z
            }
        }
        return "身体"
    }
    func containsPixel(_ pos: CGPoint) -> Bool {
        guard bounds.contains(pos) else { return false }
        if dropping { return true }
        if prop != .none && prop != .stump && propRect.contains(pos) || fileRect.contains(pos) && hasFile {
            return true
        }
        if badge == .stump {
            return abs(pos.x - bounds.midX) < bounds.width * 0.17 && pos.y >= 6 && pos.y < bounds.height * 0.32 + 15
        }

        if gameRun != nil && gameStage.alphaValue > 0.5 { return gameStage.opaque(at: convert(pos, to: gameStage)) }
        return model.opaque(at: point(pos))
    }
    func speak(_ line: String, duration: Double = 3.6, caption: Bool = false) {
        guard !paused, !line.isEmpty else { return }
        if caption { beginCaption(line, duration: duration); return }
        captionRun = nil
        bubble = "✦ " + line
        bubbleUntil = instant + max(duration, min(12, Double(line.count) * 0.145))
        effect.needsDisplay = true
    }
    func show(_ prop: Overlay, _ time: Double = 3.0) {
        guard prop == .none || !paused else { return }
        badge = prop
        badgeUntil = instant + time
        effect.needsDisplay = true
        model.isHidden = prop == .stump
    }
    func react(_ value: String, _ duration: Double = 2.1, _ level: Int = 2, mix: Bool = false) {
        guard !paused, instant >= until || level >= priority else { return }
        if dance != nil, level < 2 { return }
        stopGameIdle()
        finishWalk()
        fadeDance(at: instant)
        if until > instant && current == "原图" {
            var previous = model.pose
            if previous.cel?.mesh.registration == nil || !option.showDrawings { previous.cel = nil }
            prior = previous
        } else {
            prior = nil
        }
        cue = nil
        performance = nil
        priority = level
        start = instant
        until = start + duration
        action = value
        mood = value
        if canPlay, duration > 0.4, gestures.contains(value) || expressions.contains(value) {
            let reel = option.showDrawings && duration >= 1.7 && gestures.contains(value)
                ? GestureReel.select(value, Wardrobe.choice(name).detail) : nil
            reel?.prepare(Wardrobe.choice(name).detail)
            cue = Cue(value: value, face: !gestures.contains(value), begin: start, duration: duration, reel: reel)
        }
        effect.needsDisplay = true
        if mix && option.mix && Double.random(in: 0...1) <= option.chance {
            switchUntil = start + option.duration
            special = option.effect
            reload()
        }
        if level >= 2 {
            lastAction = start
            nextIdle = start + 16
        }
    }
    func clear() {
        stopGameIdle()
        lively = LivelyRoutine()
        finishWalk()
        resetDance()
        resetInput()
        wingAt = -100
        performance = nil
        model.pose.cel = nil
        model.pose.stageWide = false
        costumeAt = -100
        action = ""
        priority = 0
        mood = "平静"
        speed = 0
        switchUntil = 0
        captionRun = nil
        bubbleUntil = 0
        bubble = ""
        until = 0
        reactionAt = 0
        drift = 0
        gravityY = 0
        show(.none)
        echo = []
        pressed = false
        moving = false
        dropping = false
        peeking = false
        reload()
    }
    func resetInput() {
        taps.reset()
        beat = []
        comboID += 1
    }
    func discover(_ title: String) {
        guard !option.unlocked.contains(title) else { return }
        room.prefs.options[name]?.unlocked.append(title)
    }
    // Ordinary interactions keep tap counting, while explicit auditions cancel the pending combo.
    @discardableResult func performPiece(_ index: Int, faceOnly: Bool = false, explicit: Bool = false, level: Int = 4)
        -> Bool
    {
        guard !paused, current == "原图", model.original != nil, !model.still, dance == nil || level >= 2,
            let piece = Wardrobe.choice(name).stage?.piece(index),
            index != 8 || (!faceOnly && option.showDrawings && (explicit || permitsAuto)),
            explicit || instant >= until || level >= priority
        else { return false }
        if explicit {
            resetInput()
            echo = []
            reactionAt = 0
            priority = 0
            show(.none)
            bubble = ""
            bubbleUntil = 0
        }
        costumeAt = -100
        react(faceOnly ? piece.expression : piece.title, piece.duration, level)
        cue = nil
        lastMove = index
        let allow =
            explicit
            || (option.livingPoses && room.prefs.reactive && !Study.shared.focusing
                && !FlowHub.shared.isBusy && !moving && !draggingFile && !dropping)
        let drawings = allow && !faceOnly && option.showDrawings && piece.hasArt
        performance = PerformanceRun(piece: piece, faceOnly: faceOnly, begin: start, drawings: drawings)
        if drawings { ShowLibrary.prepare(piece) }
        if explicit {
            let response = ["点击", "摸头", "害羞", "点击", "开心", "连续点击", "点击", "摸头", "专属彩蛋"]
            Voice.shared.respond(name, event: response[index], fallback: "点击")
        }
        return true
    }
    func applyPerformance(at now: Double, to pose: inout Pose) {
        guard let run = performance else { return }
        if now >= run.end || model.still || current != "原图" {
            performance = nil
            return
        }
        run.piece.apply(
            now - run.begin, to: &pose, scale: option.motionScale, faceOnly: run.faceOnly,
            emotion: 0.50 + 0.65 * option.levels[4], drawings: run.drawings && dance == nil)
        if run.drawings { pose.stageWide = true }
    }
    func wardrobeEvent() {
        let costume = Wardrobe.choice(name)
        guard !paused else { return }
        resetInput()
        costumeAt = instant
        discover("衣装 · " + costume.title)
        react(costume.action, 2.18, 5)
        cue = nil
        enqueuePose(1, delay: 1.86)
        speak(option.salutation + "，" + costume.line)
        switch (name, costume.rig) {
        case ("千夏", "main"): echo = [instant, instant + 0.27, instant + 0.46]
        case ("千夏", "tea"): show(.tea, 1.3)
        case ("千夏", _): show(.headphone, 1.3)
        case ("仪玄", "original"): show(.bird)
        case ("仪玄", _): show(.tea)
        case ("星见雅", "outfit"): show(.melon)
        case ("叶瞬光", "original"): show(.pen)
        case ("大挽昼", "outfit"): show(.book)
        case ("中挽昼", "main"): echo = [instant, instant + 0.31, instant + 0.62]
        case ("小挽昼", "outfit"): show(.shield, 2.5)
        case ("蕾米埃尔", "night"): show(.card)
        case ("蕾米埃尔", _): show(.feather)
        default: break
        }
        if !costume.staticOnly {
            let cue = ["白翼": "开心", "夜翼": "专属彩蛋", "羽尖": "害羞"][costume.detail] ?? "专属彩蛋"
            Voice.shared.respond(name, event: option.voices["道具"] ?? cue, fallback: "点击")
        }
    }
    func tap(_ zone: String, at time: Double = instant) {
        guard !paused else { return }
        if room.prefs.mode == "抽屉" {
            room.prefs.mode = "正常"
            peeking = false
            room.controller?.refresh()
            return
        }
        let o = option
        room.prefs.options[name]?.touches += 1

        if zone == "文件" {
            resetInput()
            if !isAudit { Station.shared.toggleFloat(near: window?.petFrame) }
            return
        }

        if zone != taps.zone { beat = [] }
        comboID += 1
        let id = comboID
        let count = taps.add(zone, time, Voice.shared.language, o.interval)
        if !isAudit { AIHub.shared.touched(name, count: count) }
        if Study.shared.focusing && count == 1 && zone != "谱纸" {
            speak("还剩 " + Study.shared.remaining)
            return
        }
        let propHit = ["谱纸", "羽毛", "青溟鸟"].contains(zone) || [.stump, .pen, .shield, .card].contains(badge)
        defer {
            if propHit { Voice.shared.respond(name, event: o.voices[zone] ?? "开心", fallback: "点击") }
        }
        if zone == "谱纸" && name == "千夏" {
            beat.append(time)
            beat = Array(beat.suffix(9))
            react("敲笔", 0.24, 5)
            if beat.count > 1 {
                let steps = beat.map { $0 - beat[0] }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self] in
                    guard let self, self.comboID == id, !self.paused else { return }
                    self.echo = steps.map { $0 + instant }
                    room.prefs.melody = steps
                    self.discover("纸上的节奏")
                    self.speak("听听，是这个节奏吗？")
                    self.resetInput()
                }
            } else {
                speak("再敲几下，我记得住。")
            }
            return
        }
        if zone == "羽毛" {
            feathers += 1
            react("偷看")
            show(.feather)
            if feathers == 3 {
                feathers = 0
                room.prefs.feather = true
                discover("羽毛书签")
                speak("送到下一本日记里去。")
                show(.book)
            } else {
                speak("换一根更小的吧。")
            }
            return
        }
        if zone == "青溟鸟" {
            react("惊讶")
            show(.bird)
            speak("青溟，醒醒。")
            return
        }
        if badge == .stump {
            score += 1
            show(.none)
            react("偷看", 2, 5)
            speak("记你一分。共 \(score) 分。")
            resetInput()
            return
        }
        if badge == .pen && name == "大挽昼" {
            reactionAt = 0
            show(.book)
            speak("第四次，记好了。")
            resetInput()
            return
        }
        if badge == .shield && name == "小挽昼" {
            knock += 1
            if knock == 2 {
                echo = [time, time + 0.3]
                speak("收到暗号！")
                show(.shield, 1)
                knock = 0
            }
            return
        }
        if badge == .card {
            show(.flip)
            reactionAt = 0
            react("坏笑", 2, 5)
            speak("现在轮到我了。")
            resetInput()
            return
        }
        if name == "叶瞬光" && zone == "笔" {
            room.open(.memo)
            return
        }
        if count == o.clicks {
            taps.reset()
            egg()
            return
        }
        if zone == "衣装" && count == 1 {
            let sequence = taps
            wardrobeEvent()
            taps = sequence
            return
        }
        if zone == "左翼" || zone == "右翼", o.bindings[zone] == nil, wingTouch(zone == "右翼", count: count) { return }
        let head = zone == "头部" || zone == "耳朵"
        let defaultAction = count == 1 ? (head ? "害羞" : "挥手") : "惊讶"
        let specialIndex = count == 2 ? 5 : (["头部": 1, "耳朵": 2, "脸部": 3, "饰品": 4, "身体": 0][zone] ?? 6)
        if o.bindings[zone] != nil || !performPiece(specialIndex, faceOnly: zone == "脸部" && count == 1) {
            react(o.bindings[zone] ?? defaultAction, 1.55, 4)
        }
        if count == 2 && o.bindings[zone] == nil { enqueuePose(0, delay: 1.08) }
        if name == "千夏" {
            show(.none)
            speak(count == 1 ? "\(o.salutation)，等我摘下耳机。" : "嗯？又来？", duration: 1.4)
        } else if count == 2 {
            speak("嗯？")
        } else if zone == "耳朵" && name == "星见雅" {
            speak("耳朵也在修行。")
        } else if name == "仪玄" {
            if performance?.drawings != true { show(.bird) }
            speak("嘘，它装睡呢。")
        } else {
            speak("\(o.salutation)，" + data.hello)
        }
        let event = count > 1 ? "连续点击" : (head ? "摸头" : "点击")
        let voice = Voice.shared
        let selected = o.voices[zone] ?? event
        // A brief grace period keeps the opening syllable of a single tap out of a rapid combo.
        if name == "千夏", !voice.muted, !voice.silent, voice.frequency(name) > 0,
            voice.allowsReaction(name), !voice.blocked {
            let current = voice.playbackGeneration
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                guard let self, self.comboID == id, !self.paused, voice.playbackGeneration == current else { return }
                voice.respond(self.name, event: selected)
            }
        } else {
            voice.respond(name, event: selected)
        }
    }
    func egg() {
        let o = option
        discover(data.egg)
        react(o.reaction, o.duration, 5, mix: true)
        switch name {
        case "千夏":
            show(.none)
            speak("……！")
            Voice.shared.play(name, event: "讨厌", force: true)
        case "星见雅":
            show(.stump, 4)
            speak("……")
        case "仪玄":
            show(.bird)
            speak("我们两个，你在看谁？")
        case "叶瞬光":
            show(.pen, 7)
            speak("今天想写什么？点笔记下来。")
        case "大挽昼":
            show(.pen, 5)
            reactionAt = instant + 2.25
            speak("第 \(o.touches) 次。还有吗？")
        case "中挽昼":
            show(.cursor)
            echo = [instant, instant + 0.27, instant + 0.54]
            speak("看我的，一、二、三！")
        case "小挽昼":
            show(.shield, 6)
            knock = 0
            speak("咚咚，试试暗号？")
        case "蕾米埃尔":
            show(.card, 5)
            reactionAt = instant + 2.7
            speak("真的忍得住吗？")
        default: speak(data.hello)
        }
        if name != "千夏" { Voice.shared.respond(name, event: "专属彩蛋", fallback: "连续点击") }
    }
    func fileEvent(_ n: Int, _ state: String) {
        guard !paused else { return }
        if state == "废纸篓" {
            react("文件", 2, 4)
            speak(Station.shared.trashNotice, duration: 4)
            return
        }
        let crowded = n > 10 || state == "大量"
        let take = state == "取走"
        let expression = ["重复": "问号脸", "超大": "疲惫", "久放": "睡觉", "取走": "开心"][state] ?? (crowded ? "气鼓鼓" : "文件")
        react(expression, 3, 4, mix: crowded)
        show(crowded ? .pile : take ? .none : (name == "小挽昼" ? .shield : .file))
        let message =
            ["重复": "这份好像已经在了。", "超大": "好重……要抱紧。", "久放": "先替你保管着……", "取走": "呼，交给你啦。", "分享完成": "这个文件还需要我帮你留着吗？"][state]
            ?? (crowded ? "一共 \(n) 份！" : data.files)
        speak(option.salutation + "，" + message)
        if name == "千夏" && crowded && instant - lastOverload > 100 {
            Voice.shared.play(name, event: "讨厌")
            lastOverload = instant
        } else if !take {
            Voice.shared.play(name, event: "文件接收")
        }
    }
    // Draw without replacement within each costume. Avoid repeating the last
    // interactive performance when the next idle starts.
    func idlePiece(_ stage: CostumeStage) -> Int? {
        if idleDeck.isEmpty { idleDeck = stage.clips.indices.shuffled() }
        if idleDeck.last == lastMove, idleDeck.count > 1 { idleDeck.swapAt(0, idleDeck.count - 1) }
        return idleDeck.popLast()
    }
    func idle(_ now: Double) {
        let o = option
        nextIdle = now + Double.random(in: 12...25) * (1.4 - o.levels[3]) * (room.prefs.mode == "正常" ? 1 : 3)
        guard !pressed, !hovering, !Study.shared.focusing, !FlowHub.shared.isBusy else { return }
        guard dance == nil, queuedPose == nil, now > until else { return }
        if tryGameIdle(now) { return }
        defer {
            if room.prefs.mode == "正常", now >= nextVoice, o.levels[1] > 0,
               Double.random(in: 0..<1) < o.levels[1] {
                let voice = Voice.shared
                let pose = performance?.piece.expression ?? (walkRun != nil ? "奔跑" : action)
                let isFace = performance != nil || !gestures.contains(pose)
                if voice.idleMotion(name, value: pose, face: isFace) {
                    nextVoice = now + [0.0, 0, 180, 90, 30][voice.frequency(name)]
                }
            }
        }
        // Give the movement slider a chance before the random performance deck.
        if current == "原图", o.showDrawings, Double.random(in: 0..<1) < o.levels[2], takeWalk() { return }
        guard !idlePose(now) else { return }
        if o.idle == "随机", quietTurns % 8 == 2, lastMove != 8, permitsAuto, o.showDrawings,
            Voice.shared.nowActor != name, AISpeaker.shared.actor != name, performPiece(8, level: 0)
        {
            return
        }
        if o.idle == "随机", room.prefs.mode == "正常", now > until, Int.random(in: 0..<5) < 3,
            let stage = Wardrobe.choice(name).stage,
            let pick = idlePiece(stage),
            performPiece(pick, level: 0)
        {
            return
        }
        var choices = ["伸懒腰", "左右观察", "练习", "发呆", "挥手"]
        if Double.random(in: 0...1) < o.levels[5] { choices.append(contentsOf: ["偷看", "坏笑"]) }
        if Double.random(in: 0...1) < o.levels[8] && room.prefs.mode == "正常" { speak(o.salutation + "，" + data.hello) }
        if Double.random(in: 0...1) < o.levels[7] { choices = ["睡觉", "打瞌睡", "打哈欠"] }
        if o.idle != "随机" { choices = [o.idle] }
        let pick = choices.filter { $0 != idleHistory }.randomElement() ?? choices[0]
        idleHistory = pick
        if current != "原图", !model.still, !o.locked && room.prefs.mode == "正常" && !room.prefs.desktop && Double.random(in: 0...1) < o.levels[2] {
            drift = Bool.random() ? 1 : -1
            react(name == "中挽昼" ? "奔跑" : "行走", 3.2, 0)
        } else {
            react(pick, pick == "睡觉" ? 12 : 4, 0)
            if permitsAuto, o.showDrawings, cue?.reel == nil, let mesh = DemoAct.accent(name, pick) {
                startDance(mesh, at: start)
                dance?.span = min(5, until - start)
            } else if pick == "练习" {
                show(
                    [
                        "仪玄": .tea, "叶瞬光": .book, "千夏": .note, "小挽昼": .shield, "蕾米埃尔": .feather, "大挽昼": .pen,
                        "中挽昼": .cursor,
                    ][name] ?? .melon)
            }
        }
    }
    func tick(_ now: Double, fps: Int) {
        guard let win = window else { return }
        lastTick = now
        let mouse = convert(win.mouseLocationOutsideOfEventStream, from: nil)
        let hit = containsPixel(mouse)
        model.capture = bounds.insetBy(dx: -42, dy: -42).contains(mouse) || pressed
        let checking = NSEvent.pressedMouseButtons & 1 != 0 && !pressed
        let ignore = room.prefs.pass || !(hit || pressed || moving || dropping || (checking && bounds.contains(mouse)))
        if win.ignoresMouseEvents != ignore { win.ignoresMouseEvents = ignore }
        if paused {
            stopGameIdle()
            finishWalk()
            resetDance()
            return
        }
        if advanceGameIdle(now) { return }
        advanceDance(now)
        if room.prefs.mode == "抽屉" {
            let peek = bounds.contains(mouse) && (peeking || hit || mouse.y < bounds.height * 0.27)
            if peeking != peek {
                peeking = peek
                arrange()
            }
        }
        if hoverAt == 0 || hovering != hit {
            hoverAt = now
            hovering = hit
            repeatStroke = 0
        }
        near = bounds.insetBy(dx: -25, dy: -30).contains(mouse)
        if dance == nil && !pressed && hit && now - hoverAt > 4 - option.levels[6] * 2 && now - hoverAt < 5 {
            hoverAt = now + 16
            if !performPiece(6, faceOnly: true, level: 1) { react("偷看", 1.8, 1) }
        }
        if hit && !pressed && area(mouse) == "头部" {
            repeatStroke += min(20, abs(mouse.x - lastStroke.x))
            lastStroke = mouse
            if repeatStroke > 110 && now - lastAction > option.cooldown {
                repeatStroke = 0
                if !performPiece(7, level: 2) { react("害羞") }
                enqueuePose(1, delay: 1.42)
                Voice.shared.respond(name, event: "摸头")
            }
        }
        if near {
            let a = atan2(mouse.y - model.frame.midY, mouse.x - bounds.midX)
            if let old = lastAngle { circle += atan2(sin(a - old), cos(a - old)) }
            lastAngle = a
            if abs(circle) > 6.0 && now - lastAction > 1.4 {
                circle = 0
                react("晕乎乎", 2.8, 2, mix: true)
                Voice.shared.playMotion(name, value: "晕乎乎")
                discover("绕圈")
            }
        } else {
            circle = 0
            lastAngle = nil
        }
        if let run = walkRun, now >= run.end { _ = advanceWalk(now) }
        if now > until && !action.isEmpty {
            if drift != 0 { savePosition(win.petFrame.origin) }
            action = ""
            priority = 0
            mood = "平静"
            drift = 0
            effect.needsDisplay = true
        }
        if badge != .none && now > badgeUntil { show(.none) }
        if reactionAt > 0 && now > reactionAt {
            reactionAt = 0
            if badge == .pen {
                show(.sun)
                speak("留白的地方，画一颗太阳。")
            } else if badge == .card {
                show(.flip)
                react("偷看")
            }
        }
        updateCaption(now)
        if !bubble.isEmpty && now > bubbleUntil {
            bubble = ""
            effect.needsDisplay = true
        }
        if let first = echo.first, now >= first {
            echo.removeFirst()
            let followup = queuedPose
            react("敲笔", 0.17, 6)
            queuedPose = followup
            effect.needsDisplay = true
        }
        if now > switchUntil && switchUntil != 0 {
            switchUntil = 0
            reload()
        }
        if room.prefs.mode == "活泼" {
            if !tryGameIdle(now) { livelyTick(now) }
        } else if now > nextIdle {
            idle(now)
        }
        if gameRun != nil { return }
        let talking = Voice.shared.nowActor == name || AISpeaker.shared.actor == name
        let rapid = dance != nil || model.original != nil && (motion.fast(now) || talking)
        let rate = near || moving || !action.isEmpty || gravityY != 0 || rapid ? fps : max(4, fps / 4)
        guard now - lastRender >= 0.88 / Double(rate) else { return }
        let delta = min(0.25, now - lastRender)
        lastRender = now
        if !moving && !option.locked && (gravityY != 0 || (drift != 0 && ["行走", "奔跑"].contains(action))) {
            var pos = win.petFrame.origin
            let f = win.screen?.visibleFrame ?? win.petFrame
            if gravityY != 0 {
                gravityY -= 1400 * delta
                pos.y += gravityY * delta
                if pos.y <= f.minY {
                    pos.y = f.minY
                    gravityY = 0
                    react("落地", 0.46, 5)
                    savePosition(pos)
                }
            } else {
                pos.x += drift * (action == "奔跑" ? 135 : 51) * delta
                if pos.x <= f.minX || pos.x + win.petFrame.width >= f.maxX { drift *= -1 }
                pos.x = max(f.minX, min(f.maxX - win.petFrame.width, pos.x))
                if room.controller?.collides(win, at: pos) == true {
                    drift *= -1
                    pos = win.petFrame.origin
                }
            }
            win.movePet(pos)
        }
        if !option.sequences.isEmpty { reload() }
        let walking = advanceWalk(now)
        if current == OfficialPrint.style {
            model.update(Pose())
            return
        }
        if current == "原图", model.original != nil || model.still {
            if !model.isHidden {
                if model.still {
                    model.update(Pose())
                } else {
                    let f = model.desktopCanvas ? DesktopProjection.portrait(in: model.frame, aspect: model.aspect) : model.frame
                    let eye = model.viewPoint(model.original?.center ?? CGPoint(x: 200, y: 115))
                    let fx = f.minX + f.width * (0.045 + 0.91 * eye.x)
                    let fy = f.maxY - f.height * (0.045 + 0.91 * eye.y)
                    let aim =
                        near && !moving ? CGPoint(x: tanh((mouse.x - fx) / 94), y: tanh((fy - mouse.y) / 108)) : nil
                    let level = talking ? Voice.shared.speechLevel(for: name) : 0
                    var pose = motion.sample(
                        now, dt: delta, elapsed: now - start, duration: until - start,
                        action: cue != nil || performance != nil || walking != nil ? "" : action,
                        option: option, name: name, pointer: aim, speed: speed, moving: moving, level: level,
                        gentle: !room.prefs.reactive || Study.shared.focusing, fps: fps)
                    if now - costumeAt < 2.35 {
                        Wardrobe.choice(name).clip.apply(now - costumeAt, to: &pose, scale: option.motionScale)
                    }
                    renderActs(now, into: &pose)
                    if let walking {
                        pose.strideFrame = walking
                        pose.stageWide = true
                        pose.lean += walking.direction * 0.46 * (1 - walking.alpha)
                    }
                    model.update(pose)
                }
            }
            speed *= exp(-delta * 9)
            if option.reactionBadges || action == "敲笔" || badge == .cursor { effect.needsDisplay = true }
            return
        }
        let t = now.truncatingRemainder(dividingBy: 500)
        let a = now - start
        let soft = min(1, delta * 9)
        let closed = ["睡觉", "打瞌睡", "装死", "困倦"].contains(action) || (action == "练习" && ["星见雅", "仪玄"].contains(name))
        var p = Pose()
        let face = action.isEmpty && current == "表情包" ? option.face : action
        p.expression = (expressions.firstIndex(of: face) ?? -1) + 1
        p.time = t
        p.breath = sin(t * (1.15 + option.levels[0]))
        let phase = (now + data.energy * 11).truncatingRemainder(dividingBy: 4.18 + data.energy)
        p.blink = closed ? 1 : max(0, 1 - abs(phase - 0.115) / max(0.11, 1.5 / Double(rate)))
        p.ears = near ? sin(t * 9) * 0.78 : sin(t * 1.4) * 0.31
        p.hair = sin(t * 2) * 0.13 + max(-1, min(1, speed / 600))
        let weight =
            action == "晕乎乎" ? sin(a * 10) * 0.17 : (action == "偷看" || action == "惊讶" ? 0.075 : closed ? -0.04 : 0.0)
        lean += (weight + max(-0.13, min(0.13, speed * 0.00022)) - lean) * soft
        p.lean = lean
        speed *= 0.79
        let target = action == "左右观察" ? sin(t * 4) : min(1, max(-1, (mouse.x - bounds.midX) / 200))
        gaze.x += (target - gaze.x) * soft
        gaze.y += (min(1, max(-1, (model.frame.maxY - mouse.y) / 200)) - gaze.y) * soft
        p.gaze = gaze
        let desired = ["挥手", "敲笔", "专注", "练习", "文件", "伸懒腰", "气鼓鼓", "成功", "开心", "得意"].contains(action)
        arm += ((desired ? 0.65 + 0.46 * sin(a * (action == "敲笔" ? 33 : 9)) : 0.0) - arm) * soft
        p.arm = arm
        if moving || ["行走", "奔跑", "拎起"].contains(action) {
            p.walk = sin(t * (action == "奔跑" ? 17 : 10))
            p.hop = abs(p.walk) * 0.014
        }
        if ["跳跃", "开心", "成功", "出场", "惊讶", "气鼓鼓"].contains(action) && a < 0.56 {
            p.hop = sin(a * Double.pi / 0.56) * 0.044
        }
        let sitting = action == "坐下" || action == "睡觉" || action == "落地"
        seat += ((sitting ? (action == "落地" ? 0.28 : 0.6) : 0) - seat) * soft
        p.seat = seat
        p.blush = ["害羞", "气鼓鼓", "脸红", "生气"].contains(face) ? 0.4 + 0.7 * option.levels[4] : 0
        p.stone = face == "石化" ? 1 : 0
        if !model.isHidden { model.update(model.still ? Pose() : p) }
        if !action.isEmpty || !echo.isEmpty { effect.needsDisplay = true }
    }
    func savePosition(_ pos: CGPoint) { room.prefs.options[name]?.lastPosition = [pos.x, pos.y] }
    override func mouseDown(with event: NSEvent) {
        guard !paused else { return }
        down = window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
        lastAt = down
        initial = window?.petFrame.origin ?? .zero
        pressed = true
        downAt = instant
        region = area(convert(event.locationInWindow, from: nil))
        stopGameIdle()
        pressedFiles = region == "文件" ? Station.shared.badgeURLs : []
        finishWalk()
        moved = 0
        shakes = 0
        lastSign = 0
        gravityY = 0
    }
    override func mouseDragged(with event: NSEvent) {
        guard pressed, !paused, let window else { return }
        let now = window.convertPoint(toScreen: event.locationInWindow)
        let d = CGPoint(x: now.x - down.x, y: now.y - down.y)
        moved = max(moved, hypot(d.x, d.y))
        guard moved > 5 else { return }
        if !moving {
            resetInput()
            fadeDance(at: instant)
        }
        if region == "文件" {
            pressed = false
            let files = pressedFiles
            pressedFiles = []
            guard !files.isEmpty, files == Station.shared.badgeURLs else {
                speak("文件已变化，请重新拖动。")
                return
            }
            stationExport = Station.shared.exportDrag(files, frame: fileRect)
            stationExport?.start(source: self, event: event)
            return
        }
        guard !option.locked else { return }
        moving = true
        let dx = now.x - lastAt.x
        if abs(dx) > 2 {
            let sign = dx > 0 ? 1 : -1
            if sign != lastSign { shakes += 1 }
            lastSign = sign
        }
        speed = dx * 70
        lastAt = now
        window.movePet(CGPoint(x: initial.x + d.x, y: initial.y + d.y))
        if action != "拎起" {
            react("拎起", 20, 5)
            Voice.shared.respond(name, event: "拎起", fallback: "点击")
        }
    }
    override func mouseUp(with event: NSEvent) {
        guard pressed else { return }
        pressedFiles = []
        pressed = false
        if moving {
            moving = false
            resetInput()
            room.controller?.constrain(self, snap: true)
            if room.prefs.gravity { gravityY = -1 }
            let shake = shakes >= 5 && instant - downAt < 2.4
            if shake {
                react("晕乎乎", 3, 6, mix: true)
                Voice.shared.playMotion(name, value: "晕乎乎")
                discover("晃动")
            } else if action != "坐下" {
                react("落地", 0.48, 6)
            }
        } else if moved <= 5 {
            if region != "文件" && region != "谱纸" {
                if event.modifierFlags.contains(.shift), poseCard(0) { return }
                if event.modifierFlags.contains(.option), poseCard(1) { return }
            }
            if instant - downAt > 0.58 {
                if current == "原图" && Wardrobe.collection[name] != nil {
                    wardrobeEvent()
                    return
                }
                resetInput()
                react("害羞")
                speak("嗯，我在。")
                enqueuePose(1, delay: 1.42)
                Voice.shared.respond(name, event: "摸头")
            } else {
                tap(region)
            }
        }
    }
    override func rightMouseDown(with event: NSEvent) {
        resetInput()
        room.controller?.context(self, event)
    }
    var acceptsResize: Bool { !pressed && !moving && !draggingFile && !dropping && stationExport == nil }
    override func magnify(with event: NSEvent) {
        guard acceptsResize, !event.phase.contains(.cancelled) else { return }
        room.resizePet(name, to: option.size * (1 + event.magnification))
    }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        guard let drag = stationExport, drag.matches(session) else { return }
        stationExport = nil
        drag.finish(operation)
        if operation == .copy { fileEvent(drag.count, "取走") } else if operation != .delete { speak("文件还在这儿。") }
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let offered = Station.offeredOperation(sender)
        guard !offered.isEmpty else { return [] }
        dropping = true
        react("文件", 6, 4)
        effect.needsDisplay = true
        return offered
    }
    override func draggingExited(_ sender: NSDraggingInfo?) {
        dropping = false
        until = 0
        effect.needsDisplay = true
    }
    override func draggingEnded(_ sender: NSDraggingInfo) {
        dropping = false
        effect.needsDisplay = true
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropping = false
        guard !Station.offeredOperation(sender).isEmpty else { return false }
        room.controller?.receiver = name
        return Station.shared.receiveDrop(sender)
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
        -> NSDragOperation
    { isAudit && context == .outsideApplication ? [] : (stationExport?.mask(context, allowStationBin: !isAudit) ?? .copy) }
}

extension Companion: StationOutbound {}
