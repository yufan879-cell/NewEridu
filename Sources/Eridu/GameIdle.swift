import AppKit
import QuartzCore

extension Notification.Name {
    static let idleStageChanged = Notification.Name("NewEridu.IdleStageChanged")
}

/// Shuffle independently for each pet. A new cycle cannot repeat the last
/// performance if this look has more than one.
struct IdleDraw {
    private var look = [GameIdle]()
    private var remaining = [GameIdle]()
    private var last: GameIdle?
    mutating func pick(_ options: [GameIdle]) -> GameIdle? {
        guard !options.isEmpty else { return nil }
        if look != options {
            look = options
            remaining.removeAll()
            last = nil
        }
        if remaining.isEmpty {
            remaining = look.shuffled()
            if remaining.count > 1 && remaining.last == last {
                remaining.swapAt(remaining.count - 1, Int.random(in: 0..<(remaining.count - 1)))
            }
        }
        last = remaining.popLast()
        return last
    }
}

/// The quiet pose remains loaded. A gesture may interrupt any frame.
struct IdleRun {
    let pack: IdlePack
    let begin: Double
    let manual: Bool
    let relativeHeight: CGFloat
    var end: Double { begin + pack.duration }
    // The two views are composited front over back. Linear complementary
    // opacities expose 25% of the wallpaper halfway through a handoff.
    // Keep at least 95% coverage wherever both drawings are opaque and
    // still let parts which travel outside the silhouette fade smoothly.
    static let dissolve = 0.108
    static func portraitOpacity(under front: Double) -> Double {
        (1 - front) / (1 - 0.92 * front)
    }
    func blend(_ now: Double) -> Double {
        softEdge(min(now - begin, end - now) / Self.dissolve)
    }
}
extension Companion {
    var availableGameIdles: [GameIdle] {
        GameIdle.choices(name, detail: Wardrobe.choice(name).detail)
    }
    var mayPlayGameIdle: Bool {
        room.prefs.reactive && !paused && !moving && !pressed && !dropping && !draggingFile
            && room.controller?.suspended != true
    }
    var permitsGameIdle: Bool {
        option.gameIdles && option.showDrawings && option.idle == "随机" && permitsAuto
            && mayPlayGameIdle && room.prefs.quality != "省电" && room.controller?.energySaving != true
    }
    /// Check this only at a gap between performances. Never let several
    /// visible pets call the same ensemble onto the desk at the same time.
    @discardableResult func tryGameIdle(_ now: Double) -> Bool {
        guard now >= nextGameIdle, gameRun == nil, now > until, !hovering,
              now > switchUntil, dance == nil, queuedPose == nil, walkRun == nil,
              performance == nil, cue == nil, echo.isEmpty, reactionAt == 0, badge == .none,
              bubble.isEmpty, !model.isHidden, permitsGameIdle, now - lastAction > 3,
              Voice.shared.nowActor != name, AISpeaker.shared.actor != name,
              room.controller?.pets.values.contains(where: { $0.gameRun != nil }) != true else { return false }
        let choices = availableGameIdles
        let eligible = choices.filter { $0.reel != nil }
        if let selected = gameDeck.pick(eligible), playGameIdle(selected, manual: false, at: now) { return true }
        nextGameIdle = now + 45
        return false
    }

    @discardableResult func playGameIdle(_ clip: GameIdle, manual: Bool = true, at now: Double = instant) -> Bool {
        guard mayPlayGameIdle, manual || permitsGameIdle,
            availableGameIdles.contains(clip), let pack = clip.reel else { return false }
        stopGameIdle()
        finishWalk()
        resetDance()
        performance = nil
        model.pose.cel = nil
        model.pose.stageWide = false
        if manual {
            resetInput()
            echo.removeAll()
            switchUntil = 0
            captionRun = nil
            bubbleUntil = 0
            bubble = ""
            reactionAt = 0
            gravityY = 0
            show(.none)
            reload()
        }
        let reference = clip.standingHeight(for: name, main: pack.height)
        let run = IdleRun(pack: pack, begin: now, manual: manual, relativeHeight: pack.height / reference)
        gameRun = run
        action = clip.title
        mood = "平静"
        start = now
        until = run.end
        priority = 2
        lastAction = now
        drift = 0
        costumeAt = -100
        wingAt = -100
        lastAngle = nil
        circle = 0
        nextIdle = run.end + Double.random(in: 11...23)
        nextGameIdle = run.end + Double.random(in: 95...175)
        hoverAt = now
        repeatStroke = 0
        arrange()
        gameStage.alphaValue = 0
        gameStage.isHidden = false
        gameStage.play(pack, at: 0, rate: idleRate)
        model.update(Pose())
        effect.needsDisplay = true
        return true
    }

    private var idleRate: Int { room.controller?.lastRate ?? 60 }

    func stopGameIdle() {
        guard let run = gameRun else { return }
        gameRun = nil
        gameStage.stop()
        gameStage.isHidden = true
        arrange()
        model.alphaValue = 1
        if action == run.pack.clip.title {
            action = ""
            until = 0
            priority = 0
            mood = "平静"
        }
        nextIdle = min(nextIdle, instant + 19)
        lastRender = 0
        hoverAt = instant
        if room.prefs.mode == "活泼" { lively.moveAt = instant + 0.9 }
        effect.needsDisplay = true
    }

    @discardableResult func advanceGameIdle(_ now: Double) -> Bool {
        guard let run = gameRun else { return false }
        guard now < run.end, mayPlayGameIdle, !gameStage.failed, badge == .none, !model.isHidden,
              availableGameIdles.contains(run.pack.clip),
              run.manual || permitsGameIdle && Voice.shared.nowActor != name && AISpeaker.shared.actor != name
        else {
            stopGameIdle()
            return false
        }
        let frame = run.pack.frame(at: now - run.begin)
        gameStage.play(run.pack, at: frame, rate: idleRate)
        let fade = gameStage.ready ? run.blend(now) : 0
        if gameStage.alphaValue != fade {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            gameStage.alphaValue = fade
            model.alphaValue = IdleRun.portraitOpacity(under: fade)
            CATransaction.commit()
        }
        updateCaption(now)
        if !bubble.isEmpty && now > bubbleUntil {
            bubble = ""
            effect.needsDisplay = true
        }
        return true
    }

    func gamePoint(_ pos: CGPoint) -> CGPoint? {
        guard let run = gameRun, gameStage.alphaValue > 0.5, let map = gameStage.placement else { return nil }
        let h = max(1, run.pack.height * map.scale / run.relativeHeight)
        let local = convert(pos, to: gameStage)
        let rect = CGPoint(x: (local.x - map.center) / (h * max(0.25, model.aspect)),
                           y: (local.y - map.floor) / h)
        // area(_:) later removes the normal portrait's 4.5% border.
        return CGPoint(x: 0.5 + 0.91 * rect.x, y: 0.955 - 0.91 * rect.y)
    }
}

extension Desk {
    func idleSubmenu(_ n: String, _ pet: Companion?) -> NSMenuItem? {
        let clips = GameIdle.choices(n, detail: Wardrobe.choice(n).detail)
        guard !clips.isEmpty else { return nil }
        let parent = NSMenuItem(title: "游戏待机", action: nil, keyEquivalent: "")
        let menu = NSMenu()
        menu.autoenablesItems = false
        parent.submenu = menu
        let actor = pet ?? pets[n]
        if let run = actor?.gameRun {
            menu.addItem(MenuAction("结束 · " + run.pack.clip.title, "stop.fill") { [weak actor] in
                actor?.stopGameIdle()
            })
            menu.addItem(.separator())
        }
        for clip in clips {
            let item = MenuAction(clip.title, "play.fill") { [weak actor] in
                actor?.playGameIdle(clip)
            }
            item.isEnabled = actor?.mayPlayGameIdle == true && clip.reel != nil
            item.toolTip = clip.scene + " · 逐帧演出，播完恢复当前装扮"
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let auto = MenuAction("加入随机待机") {
            let binding = room.bind(n, \.gameIdles)
            binding.wrappedValue.toggle()
        }
        auto.state = room.opt(n).gameIdles ? .on : .off
        auto.toolTip = "仅在正常或活泼模式播放当前衣装的游戏待机。其他模式可在面板预览。"
        menu.addItem(auto)
        menu.addItem(MenuAction("逐帧预览…", "film") {
            room.edit = n
            room.open(.motion)
        })
        return parent
    }
}

