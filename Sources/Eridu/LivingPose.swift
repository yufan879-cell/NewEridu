import AppKit

extension PortraitRig {
    var closeup: CGRect {
        let side = Double(constants[20]) * 1.31
        return CGRect(x: center.x - side * 0.5, y: center.y - side * 0.4, width: side, height: side)
    }
}

enum DemoAct {
    // Match a movement only when the authored silhouette depicts that gesture.
    static let accents: [String: [String]] = [
        "刀鞘": ["练习", "坐下"], "掌心": ["挥手", "跳跃"], "青溟": ["坐下", "练习"], "鬓边": ["坐下", "练习"],
        "剑柄": ["专注", "睡觉"], "裙摆": ["开心", "害羞"], "披风": ["得意", "坐下"], "发饰": ["伸懒腰", "挥手"],
        "袖口": ["奔跑", "得意"], "指尖": ["气鼓鼓", "开心"], "手套": ["害羞", "练习"], "袖边": ["奔跑", "睡觉"],
        "扩音器": ["练习", "气鼓鼓"], "手心": ["开心", "跳跃"], "白翼": ["成功", "伸懒腰"], "夜翼": ["得意", "练习"],
        "羽尖": ["开心", "挥手"], "铃铛": ["得意", "开心"],
    ]
    static func accent(_ name: String, _ value: String) -> CelMesh? {
        let look = Wardrobe.choice(name)
        guard let i = accents[look.detail]?.firstIndex(of: value) else { return nil }
        return CelMesh.find(name, look: look, i)
    }

    static func duration(_ value: String, faceOnly: Bool) -> Double {
        if faceOnly { return ["打瞌睡", "流泪", "灵魂出窍"].contains(value) ? 3.55 : 2.82 }
        return ["跳跃": 2.12, "惊讶": 2.25, "睡觉": 4.87, "练习": 3.53, "奔跑": 3.1, "伸懒腰": 3.55][value] ?? 2.94
    }
    static func apply(
        _ value: String, faceOnly: Bool, detail: String, phase: Double, option: PetOptions, to p: inout Pose
    ) {
        if faceOnly {
            ExpressionAct.apply(value, detail: detail, phase: phase, strength: 0.5 + 0.65 * option.levels[4], to: &p)
        } else {
            GestureAct.apply(value, detail: detail, phase: phase, strength: option.motionScale, to: &p)
        }
    }
}

func softEdge(_ x: Double) -> Double {
    let y = min(1, max(0, x))
    return y * y * (3 - 2 * y)
}

struct CelRun {
    let mesh: CelMesh
    let begin: Double
    var span: Double?
    var stop: Double?
    var end: Double { min(begin + (span ?? mesh.duration), (stop ?? .infinity) + 0.24) }
    func apply(_ time: Double, scale: Double, to p: inout Pose) {
        let age = max(0, time - begin)
        let left = begin + (span ?? mesh.duration) - time
        guard time >= begin - 0.02 && time < end else { return }
        let t = min(age, left)
        let weight = softEdge((t - 0.157) / 0.169) * softEdge((end - time) / 0.224)
        let gain = min(1.16, scale)
        // Pass through a knee bend and eyelid closure, not a cut on a held frame.
        let brace = softEdge(t / 0.18) * (1 - softEdge((t - 0.18) / 0.19))
        let turn = mesh.index == 0 ? -1.0 : 1.0
        let release = softEdge((t - 0.16) / 0.21) * (1 - softEdge((t - 0.37) / 0.24))
        if stop == nil || age < 0.38 {
            p.seat += 0.94 * brace * gain
            p.lean += 0.56 * brace * turn * gain
            p.nod += 0.67 * brace * gain
            p.blink = max(p.blink, brace)
            p.hair -= 0.78 * brace * turn * gain
            p.arm += 0.58 * brace * gain
        }
        var act = CelAct.sample(mesh.title, age * mesh.duration / (span ?? mesh.duration), duration: mesh.duration)
        act.dip += 0.028 * brace - 0.013 * release
        act.head += turn * (3.5 * brace - 1.8 * release)
        act.trail -= turn * 4.0 * release
        act.lid = max(act.lid, brace)
        p.cel = CelFrame(mesh: mesh, act: act, alpha: weight, intensity: gain, entrance: 1 - softEdge(t / 0.46))
    }
}

struct Cue {
    let value: String
    let face: Bool
    let begin, duration: Double
    var reel: GestureReel? = nil
}

extension Pose {
    mutating func join(_ last: Pose, at t: Double) {
        let a = softEdge(t / 0.18)
        func lerp(_ x: Double, _ y: Double) -> Double { x + (y - x) * a }
        for key in [
            \Pose.arm, \.gestureWeight, \.otherArm, \.wrist, \.lean, \.roll, \.nod, \.seat, \.knee, \.hipRoll, \.spine,
            \.hop, \.walk, \.fringe, \.hair, \.ears, \.wingBalance, \.ornament, \.trail, \.blink, \.smile, \.blush,
            \.widen, \.brows, \.smirk, \.leftLid, \.rightLid, \.leftBrow, \.rightBrow, \.tears, \.gleam, \.stone,
        ] {
            self[keyPath: key] = lerp(last[keyPath: key], self[keyPath: key])
        }
        gaze.x = lerp(last.gaze.x, gaze.x)
        gaze.y = lerp(last.gaze.y, gaze.y)
        if a < 0.5 && last.expression != 0 {
            expression = last.expression
            expressionPhase = last.expressionPhase
            expressionWeight = (1 - 2 * a) * last.expressionWeight
        } else if last.expression != expression {
            expressionWeight *= max(0, 2 * a - 1)
        }
    }
}

extension Companion {
    var canPlay: Bool {
        current == "原图" && model.original != nil && !model.still && !paused && Wardrobe.choice(name).stage != nil
    }
    var permitsAuto: Bool {
        canPlay && option.livingPoses && !pressed && !moving && !dropping && !draggingFile && gravityY == 0
            && room.prefs.reactive && !Study.shared.focusing && !FlowHub.shared.isBusy
    }
    @discardableResult func demo(_ value: String, faceOnly: Bool) -> Bool {
        guard canPlay, (faceOnly ? expressions : gestures).contains(value) else { return false }
        resetInput()
        echo = []
        show(.none)
        reactionAt = 0
        priority = 0
        drift = 0
        costumeAt = -100
        let seconds = DemoAct.duration(value, faceOnly: faceOnly)
        react(value, seconds, 6)
        priority = 2
        let reel = option.showDrawings && !faceOnly ? GestureReel.select(value, Wardrobe.choice(name).detail) : nil
        cue = Cue(value: value, face: faceOnly, begin: start, duration: seconds, reel: reel)
        if !faceOnly, option.showDrawings, reel == nil, let mesh = DemoAct.accent(name, value) {
            if dance != nil {
                queuedPose = (mesh.index, start + 0.245, true)
            } else {
                startDance(mesh, at: start)
                dance?.span = seconds
            }
        }
        return true
    }
    func resetDance() {
        queuedPose = nil
        cue = nil
        prior = nil
        if dance != nil {
            dance = nil
            model.pose.cel = nil
            arrange()
        }
    }
    func fadeDance(at time: Double) {
        queuedPose = nil
        if let old = dance, time - old.begin < 0.16 {
            dance = nil
            arrange()
        } else if dance?.stop == nil {
            dance?.stop = time
        }
    }
    func startDance(_ mesh: CelMesh, at time: Double) {
        dance = CelRun(mesh: mesh, begin: time)
        queuedPose = nil
        drift = 0
        lastRender = 0
        arrange()
    }
    @discardableResult func poseCard(_ i: Int) -> Bool {
        guard canPlay, let mesh = CelMesh.find(name, look: Wardrobe.choice(name), i) else { return false }
        let now = instant
        // Repeated shortcuts release the held silhouette before changing rigs.
        if dance != nil {
            fadeDance(at: now)
            queuedPose = (i, now + 0.25, true)
        } else {
            let blending = until > now && !action.isEmpty
            let previous = model.pose
            clear()
            if blending {
                start = now
                prior = previous
                prior?.cel = nil
            }
            startDance(mesh, at: now)
        }
        lastAction = now
        nextIdle = now + 18
        Voice.shared.respond(name, event: i == 0 ? "开心" : "专属彩蛋", fallback: "点击")
        return true
    }
    func enqueuePose(_ i: Int, delay: Double) {
        guard permitsAuto else { return }
        queuedPose = (i, instant + delay, false)
    }
    func advanceDance(_ now: Double) {
        if let playing = dance, now >= playing.end || !canPlay {
            dance = nil
            model.pose.cel = nil
            arrange()
        }
        if let (i, when, manual) = queuedPose, now >= when {
            queuedPose = nil
            guard now - when < 1.5, manual ? canPlay : permitsAuto, !moving,
                let mesh = CelMesh.find(name, look: Wardrobe.choice(name), i)
            else { return }
            startDance(mesh, at: now)
            if manual, let cue, !cue.face, DemoAct.accents[mesh.detail]?[i] == cue.value,
                cue.begin + cue.duration - now > 1.5
            {
                dance?.span = cue.begin + cue.duration - now
            }
            nextIdle = max(nextIdle, now + mesh.duration + 7)
        }
    }
    @discardableResult func idlePose(_ now: Double) -> Bool {
        guard option.idle == "随机", now > until, dance == nil, queuedPose == nil, permitsAuto,
            !hovering, Voice.shared.nowActor != name
        else { return false }
        defer { quietTurns += 1 }
        guard quietTurns % 2 == 0 else { return false }
        let look = Wardrobe.choice(name)
        let calmFirst = ["掌心", "青溟", "鬓边", "指尖", "手套", "手心", "白翼", "夜翼", "羽尖"].contains(look.detail)
        let i = (quietTurns / 2 + (calmFirst ? 0 : 1)) % 2
        guard let mesh = CelMesh.find(name, look: look, i) else { return false }
        startDance(mesh, at: now)
        return true
    }
    func renderActs(_ now: Double, into p: inout Pose) {
        applyPerformance(at: now, to: &p)
        if let cue {
            let phase = (now - cue.begin) / cue.duration
            if phase >= 1 {
                self.cue = nil
            } else {
                DemoAct.apply(
                    cue.value, faceOnly: cue.face, detail: Wardrobe.choice(name).detail, phase: phase, option: option,
                    to: &p)
                if let reel = cue.reel, dance == nil, option.showDrawings {
                    reel.apply(Wardrobe.choice(name).detail, phase: phase, scale: option.motionScale, pose: &p)
                }
            }
        }
        if model.plumeID > 0, dance == nil { wingMotion(now, into: &p) }
        if let prior {
            let age = now - start
            let switching = prior.cel != nil && (performance?.drawings == true || cue?.reel != nil)
            if age >= (switching ? 0.215 : 0.18) {
                self.prior = nil
            } else {
                p.join(prior, at: age)
                if var outgoing = prior.cel, dance == nil {
                    p.stageWide = true
                    // A fast retap cuts directly at the next gesture's first
                    // beat. Let a portrait-only gesture ease out of the drawing.
                    if switching {
                        if var next = p.cel, next.alpha > 0.35 {
                            next.alpha = max(next.alpha, outgoing.alpha)
                            p.cel = next
                        } else {
                            p.cel = outgoing
                        }
                    } else {
                        outgoing.alpha *= 1 - softEdge(age / 0.14)
                        if outgoing.alpha > 0 { p.cel = outgoing }
                    }
                }
            }
        }
        dance?.apply(now, scale: option.motionScale, to: &p)
    }
}
