import AppKit

/// Each route contains whole footsteps, including the step that brings the
/// feet back together. Side and stride are chosen before leaving idle.
struct WalkRun {
    let art: WalkArt
    let begin, origin, direction, height, spacing: Double
    let count: Int
    static let turn = 0.19
    var duration: Double { 2 * Self.turn + Double(count) / art.gait.cadence }
    var end: Double { begin + duration }
    var destination: Double { origin + direction * Double(count - 1) * spacing }
    func frame(_ time: Double) -> WalkFrame {
        let age = time - begin
        let progress = (age - Self.turn) * art.gait.cadence
        let clock = WalkClock(
            art.gait, height: art.rig.height, count: count,
            progress: progress, spacing: spacing / height * art.rig.height)
        let alpha = softEdge((min(age, duration - age) - 0.044) / 0.116)
        return WalkFrame(art: art, clock: clock, direction: direction, alpha: alpha)
    }
    func x(_ time: Double) -> Double {
        origin + direction * frame(time).clock.distance * height / art.rig.height
    }

    // Check the full movement interval after a skipped timer event, including
    // obstacles that appeared after the initial route was selected.
    static func canTravel(from start: CGPoint, to end: CGPoint, blocked: (CGPoint) -> Bool) -> Bool {
        let dx = end.x - start.x
        let n = max(1, Int(ceil(abs(dx) / 8)))
        for k in 1...n {
            if blocked(CGPoint(x: start.x + dx * Double(k) / Double(n), y: end.y)) { return false }
        }
        return true
    }

    static func plan(
        _ art: WalkArt, at time: Double, rect: CGRect, floor: CGRect, height: Double,
        preferred: Double, blocked: (CGPoint) -> Bool
    ) -> Self? {
        guard height > 5, floor.width >= rect.width else { return nil }
        let g = art.gait
        let ideal = height * g.step
        let goal = g.steps(for: 3.38)
        var best: WalkRun?
        for side in [preferred, -preferred] {
            let room = max(0, side > 0 ? floor.maxX - rect.maxX : rect.minX - floor.minX)
            let limit = min(room, ideal * Double(goal - 1))
            var travel = 0.0
            while travel < limit {
                let distance = min(travel + max(1, min(8, rect.width * 0.1)), limit)
                let target = CGPoint(x: rect.minX + side * distance, y: rect.minY)
                if blocked(target) { break }
                travel = distance
            }
            let n = min(goal, 1 + Int(ceil(travel / ideal)))
            guard n >= 3, n > (best?.count ?? 0) else { continue }
            best = Self(
                art: art, begin: time, origin: rect.minX, direction: side, height: height,
                spacing: min(ideal, travel / Double(n - 1)), count: n)
            if n == goal { break }
        }
        return best
    }
}

extension Companion {
    var walkSize: CGSize { CGSize(width: bounds.width * 0.91, height: PetSize.fittedHeight(bounds.size, aspect: model.aspect)) }
    var mayWalk: Bool {
        canPlay && option.showDrawings && !option.locked && !room.prefs.desktop
            && room.prefs.reactive && !Study.shared.focusing && !moving && !pressed && gravityY == 0
            && !dropping && !draggingFile && !model.isHidden
    }

    @discardableResult func takeWalk(manual: Bool = false, preferred: Double = Bool.random() ? 1 : -1) -> Bool {
        guard mayWalk, let win = window, let visible = win.screen?.visibleFrame,
            manual || (instant >= until && dance == nil && queuedPose == nil),
            let art = WalkArt.find(Wardrobe.choice(name).detail)
        else { return false }
        let run = WalkRun.plan(
            art, at: instant, rect: win.petFrame, floor: visible,
            height: WalkFrame.height(walkSize), preferred: preferred
        ) { point in
            room.controller?.collides(win, at: point) == true
        }
        guard let run else {
            if manual { speak("这边有点挤，给我留两步的空位吧。") }
            return false
        }
        if manual {
            clear()
            resetInput()
            nextIdle = run.end + 13
        }
        react(name == "中挽昼" ? "奔跑" : "行走", run.duration, manual ? 2 : 0)
        start = run.begin
        until = run.end
        cue = nil
        prior = nil
        drift = 0
        costumeAt = -100
        walkRun = run
        if manual { Voice.shared.playMotion(name, value: "奔跑") }
        lastRender = 0
        arrange()
        effect.needsDisplay = true
        return true
    }

    func finishWalk(save: Bool = true) {
        guard walkRun != nil else { return }
        walkRun = nil
        if save, let win = window { savePosition(win.petFrame.origin) }
        if ["行走", "奔跑"].contains(action) {
            action = ""
            mood = "平静"
            priority = 0
            until = 0
        }
        model.pose.strideFrame = nil
        model.pose.stageWide = false
        lastRender = 0
        arrange()
        effect.needsDisplay = true
    }

    // AppKit rounds window origins on some screens. Compensate for subpixel
    // quantization in the rendered pose, instead of accumulating drift.
    func advanceWalk(_ now: Double) -> WalkFrame? {
        guard let run = walkRun, let win = window else { return nil }
        guard mayWalk, Wardrobe.choice(name).detail == run.art.key,
            abs(run.height - WalkFrame.height(walkSize)) < 1,
            let floor = win.screen?.visibleFrame
        else {
            finishWalk()
            return nil
        }
        let x = run.x(now)
        let pos = CGPoint(x: x, y: win.petFrame.minY)
        guard x >= floor.minX - 0.01, x + win.petFrame.width <= floor.maxX + 0.01,
            WalkRun.canTravel(
                from: win.petFrame.origin, to: pos, blocked: { room.controller?.collides(win, at: $0) == true })
        else {
            finishWalk()
            return nil
        }
        if abs(x - win.petFrame.minX) > 0.01 { win.movePet(pos) }
        if now >= run.end {
            finishWalk()
            return nil
        }
        var frame = run.frame(now)
        frame.compensation = (x - win.petFrame.minX) / run.height
        return frame
    }
}
