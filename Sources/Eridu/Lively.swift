import AppKit

/// Per-pet state. The existing render clock owns the schedule, so no timer can
/// survive a handover, a window rebuild or a suspended desktop.
struct LivelyRoutine {
    enum Move: Equatable {
        case costume(Int), pose(Int), gesture(String), face(String)
    }
    var moveAt = 0.0
    var voiceAt = 0.0
    var spoken = 0
    private(set) var previous: Move?
    private var deck: [Move] = []
    private var options: [Move] = []

    mutating func draw(from pool: [Move]) -> Move? {
        if deck.isEmpty || pool != options {
            options = pool
            deck = pool.shuffled()
            if deck.count > 1, deck.last == previous { deck.swapAt(0, deck.count - 1) }
        }
        previous = deck.popLast()
        return previous
    }

    static func interval(_ rate: Int) -> ClosedRange<Double> {
        switch rate {
        case 4: return 10...16
        case 3: return 17...26
        default: return 28...42
        }
    }
}

extension Companion {
    func actWithVoice(_ value: String, face: Bool = false) {
        guard !paused else { return }
        react(value, 3, 6, mix: face)
        Voice.shared.playMotion(name, value: value, face: face)
    }

    func livelyMoves() -> [LivelyRoutine.Move] {
        guard current != OfficialPrint.style, !model.still else { return [] }
        var pool = gestures.map(LivelyRoutine.Move.gesture)
        pool += ["大笑", "微笑", "星星眼", "偷看", "坏笑", "兴奋", "问号脸"].map(LivelyRoutine.Move.face)
        if canPlay, let stage = Wardrobe.choice(name).stage {
            pool += stage.clips.indices.map(LivelyRoutine.Move.costume)
            if permitsAuto && option.showDrawings {
                if stage.spotlight != nil { pool.append(.costume(8)) }
                pool += [.pose(0), .pose(1)]
            }
        }
        return pool
    }

    func livelyTick(_ now: Double) {
        guard room.prefs.mode == "活泼", !paused, !Voice.shared.blocked else { return }
        if lively.moveAt == 0 {
            let offset = 0.65 * Double(room.prefs.active.firstIndex(of: name) ?? 0)
            lively.moveAt = now + 1.6 + offset
            lively.voiceAt = now + 2.5 + offset
        }
        guard now >= min(lively.moveAt, lively.voiceAt) else { return }
        // A resting pointer over the pet is fine. Only actual input takes the stage.
        guard !pressed, !moving, !dropping, !draggingFile, gravityY == 0, !model.isHidden,
            !Study.shared.focusing, !FlowHub.shared.isBusy, echo.isEmpty, reactionAt == 0,
            now >= switchUntil, now - lastAction > 1.5 else {
            lively.moveAt = max(lively.moveAt, now + 0.8)
            lively.voiceAt = max(lively.voiceAt, now + 3)
            return
        }
        // Chatter and movement have independent deadlines. Long lines can span several motions.
        if now >= lively.voiceAt {
            let voice = Voice.shared
            let rate = voice.frequency(name)
            // Let story dialogue lead. Occasionally choose a recording that also
            // fits the current action, without adding a second playback timer.
            var matching: (value: String, face: Bool)?
            if lively.spoken % 3 == 2, now < until {
                if let cue { matching = (cue.value, cue.face) }
                else if let performance { matching = (performance.piece.expression, true) }
                else if !action.isEmpty { matching = (action, !gestures.contains(action)) }
            }
            if rate < 2 || option.levels[1] <= 0 || voice.muted || voice.silent {
                lively.voiceAt = now + 4
            } else if voice.chatter(name, matching: matching) {
                lively.spoken += 1
                let pace = max(0.85, min(1.3, 1.1 - option.levels[1] * 0.5))
                lively.voiceAt = now + Double.random(in: LivelyRoutine.interval(rate)) * pace
            } else {
                lively.voiceAt = now + Double.random(in: 3...6)
            }
        }
        guard now >= lively.moveAt else { return }
        lively.moveAt = now + 0.5
        guard now >= until, dance == nil, queuedPose == nil, walkRun == nil, performance == nil,
              cue == nil else { return }
        let pool = livelyMoves()
        guard let selection = lively.draw(from: pool) else {
            lively.moveAt = now + 3
            return
        }
        switch selection {
        case .costume(let slot):
            guard performPiece(slot, level: 0) else { return }
        case .pose(let slot):
            guard permitsAuto, let mesh = CelMesh.find(name, look: Wardrobe.choice(name), slot) else { return }
            startDance(mesh, at: now)
        case .gesture(let value):
            react(value, DemoAct.duration(value, faceOnly: false), 0)
        case .face(let value):
            react(value, DemoAct.duration(value, faceOnly: true), 0)
        }
        let pause = Double.random(in: 0.7...1.6) * (1.6 - option.levels[3])
        lively.moveAt = max(now, until, dance?.end ?? 0) + pause
    }
}
