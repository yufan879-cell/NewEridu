import Foundation

/// Each pose is expressed in the local coordinates of the costume rig. Face and
/// body tracks can be auditioned separately. A neutral pose is implicit at both ends.
struct ActingClip: Decodable {
    var title, expression: String
    var detail: String?
    var slot: Int?
    var hasArt: Bool {
        guard let detail, let slot else { return false }
        return ShowLibrary.available(detail, slot)
    }
    var duration: Double
    let knots: [Double], keys: [[Double]], face: [Double]
    var valid: Bool {
        duration >= 1 && duration <= 6 && keys.count == 5 && knots.count == 5
            && knots.allSatisfy { $0 > 0 && $0 < 1 } && zip(knots, knots.dropFirst()).allSatisfy { $0 < $1 }
            && keys.allSatisfy { $0.count == 12 && $0.allSatisfy { abs($0) <= 2 } }
            && face.count == 13 && face.allSatisfy { abs($0) <= 2 }
    }
    func joint(_ axis: Int, _ u: Double) -> Double {
        if u <= 0 || u >= 1 { return 0 }
        var i = 0
        while i < knots.count && knots[i] < u { i += 1 }
        func value(_ j: Int) -> Double { (0..<5).contains(j) ? keys[j][axis] : 0 }
        func at(_ j: Int) -> Double { j < 0 ? 0 : (j >= 5 ? 1 : knots[j]) }
        // Monotone cubic interpolation avoids broken wrists / overshoot on short holds.
        func slope(_ j: Int) -> Double {
            if !(0..<5).contains(j) { return 0 }
            let a = (value(j) - value(j - 1)) / (at(j) - at(j - 1))
            let b = (value(j + 1) - value(j)) / (at(j + 1) - at(j))
            return a * b > 0 ? 2 * a * b / (a + b) : 0
        }
        let w = at(i) - at(i - 1)
        let x = (u - at(i - 1)) / w
        let blend = x * x * (3 - 2 * x)
        return value(i - 1) * (1 - blend) + value(i) * blend + w * x * (1 - x) * ((1 - x) * slope(i - 1) - x * slope(i))
    }
    func apply(
        _ seconds: Double, to p: inout Pose, scale: Double, faceOnly: Bool = false, emotion: Double = 1,
        drawings: Bool = true
    ) {
        let t = seconds / duration
        if !faceOnly, drawings, hasArt { p.stageWide = true }
        guard t > 0 && t < 1 else { return }
        func smooth(_ x: Double) -> Double {
            let k = max(0, min(1, x))
            return k * k * (3 - 2 * k)
        }
        let envelope = smooth(t / min(knots[1], 0.24)) * smooth((1 - t) / 0.23)
        let gaze = smooth(t / 0.12) * smooth((1 - t) / 0.20)
        let a = min(1.35, scale)
        if !faceOnly {
            // Follow-through has to converge to neutral at the last key.
            func ch(_ i: Int, _ lag: Double = 0) -> Double { joint(i, (t - lag) / (1 - lag)) * a }
            p.roll += ch(0) * 1.70
            p.nod += ch(1) * 1.80
            p.arm += ch(2) * 1.63
            p.otherArm += ch(3, 0.03) * 1.55
            p.wrist += ch(4, 0.016) * 1.35
            p.lean += ch(5) * 1.67
            p.hipRoll += ch(6, 0.025) * 1.24
            p.knee += ch(7) * 1.28
            p.ornament += ch(8, 0.054) * 1.34
            p.hair += ch(9, 0.065) * 1.47
            p.ears += ch(10, 0.028) * 1.40
            p.spine += ch(11) * 1.25
            p.seat += max(0, ch(7)) * 0.64
            p.fringe += (ch(0, 0.093) - ch(0)) * 0.56 + ch(9, 0.10) * 0.48
            SignatureBody.apply(title, detail: detail ?? "", phase: t, scale: a, to: &p)
        }
        let ex = min(1.38, max(0, emotion * 1.17))
        p.gaze.x += (face[9] - p.gaze.x) * gaze
        p.gaze.y += (face[10] - p.gaze.y) * gaze
        p.leftLid = face[0] * envelope
        p.rightLid = face[1] * smooth((t - 0.018) / 0.17) * smooth((1 - t) / 0.21)
        p.leftBrow += face[2] * ex * envelope
        p.rightBrow += face[3] * ex * envelope
        p.smile += (face[4] * ex - p.smile) * envelope
        p.smirk = face[5] * ex * envelope
        p.speech = max(p.speech, face[6] * envelope * (0.88 + 0.12 * cos(t * 18)))
        p.widen += face[7] * ex * envelope
        p.blush = max(p.blush, face[8] * ex * smooth(t / 0.36) * smooth((1 - t) / 0.22))
        p.gleam = face[11] * envelope
        p.tears = face[12] * smooth(t / 0.47) * smooth((1 - t) / 0.23)
        SignatureFace.apply(title, detail: detail ?? "", phase: t, strength: emotion, to: &p)
        if !faceOnly, drawings, let detail, let slot {
            if slot == 8 {
                Spotlight.scores[detail]?.perform(detail, self, t, a, &p)
            } else {
                ShowMotion.perform(detail, slot, self, t, a, &p)
            }
        }
    }
}

struct CostumeStage: Decodable {
    let rig: [Double]
    var clips: [ActingClip]
    var spotlight: ActingClip? {
        guard let detail = clips.first?.detail, let score = Spotlight.scores[detail],
            clips.indices.contains(score.base), (8...11).allSatisfy({ ShowLibrary.available(detail, $0) })
        else { return nil }
        var act = clips[score.base]
        act.slot = 8
        act.title = score.name
        act.duration = score.duration
        return act
    }
    func piece(_ slot: Int) -> ActingClip? {
        if slot == 8 { return spotlight }
        return clips.indices.contains(slot) ? clips[slot] : nil
    }
    @LibraryCached static var all: [String: CostumeStage] = {
        let source: [String: CostumeStage]? = loadJSON(resources.appendingPathComponent("Stage.json"))
        var indexed = source ?? [:]
        for (key, var chart) in indexed {
            for i in chart.clips.indices {
                chart.clips[i].detail = key
                chart.clips[i].slot = i
            }
            indexed[key] = chart
        }
        return indexed.filter { row in
            row.value.rig.count == 12 && row.value.rig.allSatisfy { abs($0) < 4096 }
                && row.value.clips.count == 8 && row.value.clips.allSatisfy { $0.valid }
        }
    }()
}
extension Costume {
    var stage: CostumeStage? { staticOnly ? nil : CostumeStage.all[detail] }
}
struct PerformanceRun {
    var piece: ActingClip
    var faceOnly: Bool
    var begin: Double
    var drawings: Bool = false
    var end: Double { begin + piece.duration }
}

extension Room {
    func audition(_ name: String, _ index: Int, faceOnly: Bool = false) {
        guard !invisible, !prefs.paused, Wardrobe.choice(name).stage != nil else { return }
        if style(name) != "原图" { chooseStyle(name, "原图") }
        if !prefs.active.contains(name) { activate([name]) }
        guard let pet = controller?.pets[name] else { return }
        if !pet.performPiece(index, faceOnly: faceOnly, explicit: true, level: 5) {
            warning = "请在外观与画风中启用这套服装的局部动画。"
        }
    }
}
