import Foundation

/// One complete performance, sampled in normalized time. No timers or per-pet
/// history: the desk, an audition and a resumed frame can use the same pose.
enum GestureAct {
    /// Lead side in screen space, anticipation offset, elbow travels, spring,
    /// torso travel and the response time of loose fabric. On a drawing with
    /// the main hand over the face, the unobstructed forearm leads instead.
    private struct Style {
        let side, advance, reach, support, spring, turn, delay: Double
        let greeting, delight: String
        let reverse: Bool
        init(
            _ side: Double, _ advance: Double, _ reach: Double, _ support: Double, _ spring: Double,
            _ turn: Double, _ delay: Double, _ greeting: String, _ delight: String, _ reverse: Bool = false
        ) {
            self.side = side
            self.advance = advance
            self.reach = reach
            self.support = support
            self.spring = spring
            self.turn = turn
            self.delay = delay
            self.greeting = greeting
            self.delight = delight
            self.reverse = reverse
        }
    }

    private static let styles: [String: Style] = [
        "刀鞘": .init(-1, 0.042, 1.12, 0.80, 0.86, 0.85, 0.041, "微笑", "开心"),
        "掌心": .init(-1, -0.016, 0.98, 0.90, 0.94, 0.94, 0.058, "开心", "得意"),
        "青溟": .init(-1, -0.053, 1.14, 0.97, 0.83, 1.05, 0.082, "微笑", "开心"),
        "鬓边": .init(1, -0.026, 0.93, 0.86, 0.91, 0.88, 0.071, "微笑", "坏笑"),
        "剑柄": .init(-1, 0.031, 1.14, 1.04, 1.08, 1.09, 0.046, "开心", "兴奋", true),
        "裙摆": .init(-1, -0.033, 1.05, 0.87, 0.98, 0.98, 0.073, "害羞", "开心"),
        "披风": .init(1, -0.043, 0.78, 1.12, 0.84, 1.00, 0.089, "微笑", "得意", true),
        "发饰": .init(1, -0.058, 0.77, 0.73, 0.87, 0.79, 0.085, "微笑", "开心"),
        "袖口": .init(-1, 0.022, 1.08, 1.05, 1.05, 1.08, 0.052, "坏笑", "得意", true),
        "指尖": .init(1, 0.038, 0.96, 0.82, 1.10, 0.76, 0.044, "得意", "大笑"),
        "手套": .init(-1, 0.054, 1.13, 0.91, 1.16, 1.06, 0.049, "开心", "大笑"),
        "袖边": .init(-1, 0.033, 0.75, 0.84, 1.12, 0.78, 0.066, "兴奋", "开心"),
        "扩音器": .init(-1, 0.045, 0.85, 0.81, 1.07, 0.82, 0.046, "兴奋", "大笑"),
        "铃铛": .init(-1, 0.025, 0.79, 0.74, 1.09, 0.80, 0.052, "微笑", "开心"),
        "手心": .init(1, 0.018, 0.83, 0.85, 1.13, 0.72, 0.058, "开心", "兴奋"),
        "白翼": .init(1, -0.048, 1.08, 0.95, 1.00, 0.84, 0.077, "微笑", "开心"),
        "夜翼": .init(-1, -0.021, 0.97, 0.90, 0.93, 0.87, 0.071, "坏笑", "得意"),
        "羽尖": .init(-1, 0.008, 1.00, 0.91, 1.03, 0.96, 0.080, "害羞", "微笑"),
    ]

    private static func ease(_ x: Double) -> Double {
        let k = min(1, max(0, x))
        return k * k * (3 - 2 * k)
    }
    private static func limit(_ x: Double, _ bound: Double) -> Double {
        min(bound, max(-bound, x))
    }

    /// Pick a readable silhouette before undoing the outfit's timing offset.
    static func thumbnailPhase(_ value: String, detail: String) -> Double {
        guard let style = styles[detail] else { return 0.5 }
        let peak: Double
        switch value {
        case "挥手": peak = 0.21 + 0.29 / (2.8 + (style.spring - 0.82) * 3.6)
        case "跳跃": peak = 0.455
        case "开心": peak = 0.29
        case "害羞": peak = 0.47
        case "惊讶": peak = 0.23
        case "专注": peak = 0.43
        case "睡觉": peak = 0.46
        case "得意": peak = 0.37
        case "文件": peak = 0.75
        case "成功": peak = 0.31
        case "失败": peak = 0.58
        case "生气": peak = 0.305
        case "气鼓鼓": peak = 0.53
        case "晕乎乎": peak = 0.55
        case "坐下": peak = 0.47
        case "练习": peak = 0.33
        case "伸懒腰": peak = 0.41
        case "奔跑": peak = 2.47 / (3.1 + style.spring * 1.68)
        default: return 0.5
        }
        var phase = peak
        for _ in 0..<5 { phase = peak - style.advance * 4 * phase * (1 - phase) }
        return phase
    }

    static func apply(_ value: String, detail: String, phase: Double, strength: Double, to p: inout Pose) {
        guard phase > 0, phase < 1, strength.isFinite, strength > 0, let style = styles[detail] else { return }
        let t = phase + style.advance * 4 * phase * (1 - phase)
        guard let now = perform(value, detail, style, t) else { return }
        let a = min(1.35, strength)
        let k = now.body
        let lagTime = max(0, (t - style.delay) / (1 - style.delay))
        let last = lagTime > 0 ? (perform(value, detail, style, lagTime)?.body ?? Pose()) : Pose()
        let focus = min(a, 1) * ease(t / 0.14) * ease((1 - t) / 0.17)
        p.gestureWeight = focus
        let speech = p.speech
        if !now.face.isEmpty {
            ExpressionAct.apply(now.face, detail: detail, phase: t, strength: a * now.intensity, to: &p)
        }
        p.gaze.x += (k.gaze.x - p.gaze.x) * focus
        p.gaze.y += (k.gaze.y - p.gaze.y) * focus
        p.blink = max(p.blink, k.blink * min(1, 2 * a))
        p.speech = max(speech, p.speech, min(1, k.speech * a))
        p.gleam = max(p.gleam, k.gleam * min(1, a))
        p.brows += k.brows * a
        p.breath += k.breath * a
        p.roll += limit(k.roll * a, 1.85)
        p.nod += limit(k.nod * a, 1.92)
        p.lean += limit(k.lean * a * style.turn, 1.65)
        p.spine += limit(k.spine * a * style.turn, 1.08)
        p.hipRoll += limit(k.hipRoll * a, 1.55)
        p.knee += limit(k.knee * a, 1.65)
        p.seat += min(2.88, max(0, k.seat * a))
        p.walk += limit(k.walk * a, 1.95)
        p.hop += min(0.042, max(0, k.hop * min(1.05, a * style.spring)))
        let main = style.reverse ? k.otherArm : k.arm
        let second = style.reverse ? k.arm : k.otherArm
        p.arm += limit(main * style.reach * a, 1.94)
        p.otherArm += limit(second * style.support * a, 1.65)
        p.wrist += limit(k.wrist * style.side * a * (style.reverse ? -0.76 : 1), 1.58)

        // Suspension and follow-through use a second sample of the actual
        // choreography. A landing or a sudden stop rebounds in the opposite direction.
        let lag = last.lean - k.lean + 0.6 * (last.spine - k.spine)
        let vertical = (last.hop - k.hop) * 19 + (k.seat - last.seat) * 0.41
        p.ears += limit((k.ears + 0.36 * vertical - 0.27 * k.roll) * a, 1.5)
        p.hair += limit((last.hair + 0.7 * lag - 0.3 * k.lean + style.side * vertical * 0.33) * a, 1.35)
        p.fringe += limit(((last.roll - k.roll) * 0.68 + lag * 0.24 + 0.5 * last.hair) * a, 1.28)
        p.ornament += limit((last.ornament + 0.69 * lag + (last.arm - k.arm) * 0.36) * a, 1.44)
        p.trail += limit((last.trail + 0.45 * lag) * a, 1.45)
    }

    private struct Take {
        let body: Pose
        let face: String
        let intensity: Double
    }

    private static func perform(_ value: String, _ detail: String, _ style: Style, _ t: Double) -> Take? {
        // Accents have independent attacks, holds and releases. Flight uses a
        // ballistic arc; knees take up the impact after the feet touch down.
        func hold(_ start: Double, _ peak: Double, _ release: Double, _ end: Double) -> Double {
            ease((t - start) / (peak - start)) * ease((end - t) / (end - release))
        }
        func hit(_ start: Double, _ peak: Double, _ end: Double) -> Double {
            hold(start, peak, peak, end)
        }
        func flight(_ start: Double, _ end: Double) -> Double {
            let f = max(0, min(1, (t - start) / (end - start)))
            return 4 * f * (1 - f)
        }
        let side = style.side
        let open = hold(0, 0.22, 0.76, 1)
        let prepare = hit(0, 0.135, 0.28)
        let settle = hit(0.68, 0.84, 1)
        let accent = hit(0.19, 0.4, 0.66)
        let answer = hit(0.43, 0.68, 0.9)
        let tau = 2 * Double.pi
        var k = Pose()
        var face = ""
        var intensity = 0.93
        switch value {
        case "挥手":
            // The hand leads the wave. The shoulder follows in a smaller arc.
            let up = hold(0.09, 0.27, 0.72, 0.94)
            let angle = (t - 0.21) * tau * (2.8 + (style.spring - 0.82) * 3.6)
            let wave = hold(0.17, 0.28, 0.69, 0.85)
            k.arm = 1.27 * up + 0.61 * sin(angle - 0.65) * wave - 0.48 * prepare
            k.otherArm = -0.49 * up + 0.46 * prepare + 0.34 * settle
            k.wrist = 1.44 * sin(angle) * wave + 0.34 * up
            k.roll = side * (1.05 * up - 0.33 * prepare - 0.37 * settle)
            k.nod = 0.86 * hit(0.03, 0.19, 0.33) - 0.37 * up + 0.68 * settle
            k.lean = side * (0.97 * up - 0.66 * prepare + 0.19 * wave * sin(angle))
            k.spine = side * (0.75 * up - 0.25 * answer)
            k.hipRoll = -0.6 * k.lean
            k.knee = side * (0.46 * up + 0.28 * settle)
            k.seat = 0.46 * prepare + 0.33 * settle
            k.gaze.x = side * 0.54 * prepare
            k.gaze.y = -0.25 * up
            k.ears = wave * cos(angle) * 0.48
            face = style.greeting

        case "跳跃":
            let coil = hold(0, 0.16, 0.2, 0.285)
            let air = flight(0.275, 0.65)
            let launch = hit(0.15, 0.31, 0.47)
            let land = hit(0.62, 0.705, 0.865)
            let tuck = hold(0.29, 0.4, 0.53, 0.65)
            k.hop = 0.041 * air + 0.005 * flight(0.79, 0.9)
            k.seat = 1.54 * coil + 1.87 * land + 0.21 * hit(0.88, 0.92, 1)
            k.knee = side * (1.28 * coil - 1.52 * tuck + 1.44 * land)
            k.walk = side * (1.71 * tuck - 0.59 * coil - 0.78 * land)
            k.arm = -1.04 * coil + 1.74 * air + 0.82 * launch - 0.87 * land
            k.otherArm = -0.74 * coil + 1.43 * tuck + 0.53 * launch - 0.64 * land
            k.wrist = -coil + 1.13 * air - 0.69 * land
            k.lean = side * (0.74 * air - 0.46 * coil - 0.58 * land)
            k.spine = side * (0.63 * launch - 0.49 * land)
            k.hipRoll = -side * (1.08 * tuck - 0.74 * land)
            k.roll = side * (0.93 * air - 0.62 * land)
            k.nod = 1.25 * coil - 1.48 * launch - 0.46 * air + 1.49 * land - 0.39 * settle
            k.ears = 1.17 * launch - 0.83 * land
            k.gaze.y = -0.89 * launch - 0.5 * air + 0.77 * land
            k.blink = 0.95 * hit(0.64, 0.705, 0.76)
            face = "兴奋"

        case "开心":
            let bounce = flight(0.18, 0.39) + 0.74 * flight(0.48, 0.68)
            let dip = hit(0, 0.14, 0.2) + hit(0.37, 0.435, 0.5) + hit(0.67, 0.73, 0.87)
            let sway = side * (1.05 * hit(0.11, 0.29, 0.47) - hit(0.41, 0.59, 0.8) + 0.48 * settle)
            k.hop = 0.019 * bounce
            k.seat = 0.76 * dip
            k.knee = 0.69 * sway
            k.arm = 0.67 * open + 1.02 * bounce + 0.33 * side * sway - 0.38 * dip
            k.otherArm = 0.7 * open + 0.74 * bounce - 0.53 * side * sway
            k.wrist = 0.82 * side * sway + 0.55 * bounce
            k.roll = 1.39 * sway
            k.nod = 0.87 * dip - 0.77 * bounce
            k.lean = 1.03 * sway
            k.spine = 0.69 * sway
            k.hipRoll = -0.89 * sway
            k.ears = bounce - 0.6 * dip
            k.speech = 0.5 * bounce
            k.gaze.y = -0.31 * bounce
            face = style.delight

        case "害羞":
            let hide = hold(0.09, 0.35, 0.63, 0.93)
            let peek = hit(0.5, 0.67, 0.78)
            k.roll = side * (0.46 * prepare - 1.42 * hide + 0.58 * peek)
            k.nod = 1.47 * hide - 0.86 * peek + 0.46 * settle
            k.lean = side * (0.41 * prepare - 1.22 * hide + 0.36 * peek)
            k.spine = -side * 0.64 * hide
            k.hipRoll = 0.86 * side * hide
            k.knee = side * (1.14 * hide - 0.24 * peek)
            k.walk = -side * 0.86 * hide
            k.seat = 0.81 * hide
            k.arm = 1.29 * hide + 0.33 * settle - 0.45 * peek
            k.otherArm = 0.81 * hide - 0.39 * peek
            k.wrist = -1.03 * hide + 0.47 * peek
            k.gaze.x = side * (-0.93 * open + 1.54 * peek)
            k.gaze.y = 0.78 * hide - 1.26 * peek
            k.blink = hit(0.19, 0.32, 0.48)
            k.ears = -0.95 * hide + 0.81 * peek
            face = "害羞"

        case "惊讶":
            let shock = hit(0.08, 0.19, 0.4)
            let recoil = hold(0.12, 0.24, 0.46, 0.77)
            let check = hit(0.41, 0.675, 0.94)
            k.hop = 0.024 * flight(0.135, 0.37)
            k.seat = 0.94 * hit(0.35, 0.41, 0.57)
            k.roll = side * (1.26 * check - 0.97 * shock)
            k.nod = -1.47 * shock - 0.65 * recoil + 0.62 * check
            k.lean = side * (-1.39 * recoil + 1.12 * check)
            k.spine = side * (-0.83 * shock + 0.82 * check)
            k.hipRoll = -0.62 * k.lean
            k.knee = side * (shock - 0.72 * check)
            k.walk = -side * 1.24 * shock
            k.arm = 1.06 * shock + 0.91 * recoil - 0.24 * check
            k.otherArm = 1.51 * recoil - 0.47 * check
            k.wrist = 1.4 * shock - 0.67 * check
            k.ears = 1.24 * shock - 0.67 * check
            k.gaze.x = side * (0.67 * open - 0.57 * check)
            k.gaze.y = -0.67 * shock + 0.31 * check
            k.speech = 0.86 * shock
            face = "震惊"

        case "专注":
            // The eyes scan first; the neck catches up at the line break.
            let read = hold(0.08, 0.33, 0.73, 0.96)
            let track = ease((t - 0.22) / 0.27) - ease((t - 0.49) / 0.075) + ease((t - 0.56) / 0.22)
            let mark = hit(0.42, 0.52, 0.61) + hit(0.69, 0.77, 0.86)
            k.gaze.x = side * (1.37 * track - 0.62) * open
            k.gaze.y = 0.64 * read + 0.19 * mark
            k.roll = side * (-0.58 * accent + 0.79 * answer - 0.25 * settle)
            k.nod = 1.03 * read + 0.64 * mark - 0.48 * prepare
            k.lean = side * (0.95 * read - 0.72 * prepare)
            k.spine = side * (0.64 * read + 0.23 * mark)
            k.hipRoll = -0.53 * k.lean
            k.knee = 0.63 * side * read
            k.seat = 0.51 * read
            k.arm = 1.21 * read - 0.79 * mark
            k.otherArm = 0.75 * read
            k.wrist = 0.97 * read - 1.38 * mark
            k.brows = 0.56 * read
            k.blink = hit(0.465, 0.515, 0.56)
            k.gleam = 0.64 * read

        case "睡觉":
            let curl = hold(0.085, 0.37, 0.77, 1)
            let sigh = sin((t - 0.35) * tau * 2.35) * curl
            let drop = hit(0.16, 0.29, 0.44)
            k.roll = side * (1.44 * curl + 0.19 * sigh - 0.42 * prepare)
            k.nod = 1.13 * curl + 0.79 * drop + 0.26 * sigh
            k.lean = side * (1.08 * curl + 0.14 * sigh)
            k.spine = side * (0.78 * curl - 0.11 * sigh)
            k.hipRoll = -0.66 * k.lean
            k.knee = -side * 0.91 * curl
            k.walk = side * 0.79 * curl
            k.seat = 1.53 * curl + 0.34 * drop
            k.arm = 1.14 * curl + 0.27 * sigh
            k.otherArm = 0.8 * curl - 0.21 * sigh
            k.wrist = -0.84 * curl
            k.breath = -0.79 * sigh
            k.ears = -0.92 * curl + 0.46 * hit(0.67, 0.72, 0.8)
            k.blink = hold(0.09, 0.23, 0.84, 0.99)
            k.speech = 0.6 * prepare
            face = "困倦"

        case "得意":
            let pose = hold(0.15, 0.36, 0.71, 0.95)
            let up = hit(0.18, 0.32, 0.55) + 0.49 * hit(0.55, 0.63, 0.76)
            k.arm = 1.13 * pose + 0.56 * up - 0.43 * prepare
            k.otherArm = -0.97 * pose + 0.48 * prepare
            k.wrist = 1.22 * up - 0.77 * pose
            k.roll = side * (1.21 * pose - 0.6 * prepare - 0.31 * settle)
            k.nod = 0.81 * prepare - 1.15 * pose - 0.53 * up + 0.47 * settle
            k.lean = -side * (1.11 * pose - 0.6 * prepare)
            k.spine = 0.86 * side * pose
            k.hipRoll = -1.43 * side * pose
            k.knee = side * (1.12 * pose + 0.27 * up)
            k.walk = -side * pose
            k.seat = 0.66 * prepare + 0.38 * settle
            k.breath = 0.94 * pose
            k.ears = 0.91 * up
            k.gaze.x = -0.61 * side * pose
            k.gaze.y = 0.43 * pose - 0.47 * up
            face = "得意"

        case "文件":
            // Reach, take the weight with both hands, inspect, then offer it back.
            let reach = hit(0.015, 0.22, 0.39)
            let take = hold(0.2, 0.38, 0.6, 0.78)
            let offer = hit(0.58, 0.75, 0.96)
            let stamp = hit(0.43, 0.51, 0.59)
            k.lean = side * (1.2 * reach - 0.69 * take + 1.13 * offer)
            k.spine = side * (0.89 * reach - 0.31 * take + 0.61 * offer)
            k.hipRoll = -0.73 * k.lean
            k.knee = side * (0.9 * reach - 0.56 * take + 0.68 * offer)
            k.seat = 1.15 * reach + 0.42 * stamp + 0.56 * offer
            k.arm = -0.93 * reach + 1.39 * take - 0.74 * stamp + 1.68 * offer
            k.otherArm = -0.58 * reach + 1.17 * take - 0.72 * offer
            k.wrist = -1.14 * reach + 1.06 * take - 1.53 * stamp + 0.74 * offer
            k.roll = side * (0.89 * reach - 0.58 * take + 0.78 * offer)
            k.nod = 1.13 * reach + 0.53 * take + 0.86 * stamp - 0.66 * offer + 0.47 * settle
            k.gaze.x = side * (0.87 * reach - 0.39 * stamp)
            k.gaze.y = 0.93 * reach + 0.75 * take - 0.31 * offer
            k.blink = 0.87 * stamp
            face = "微笑"
            intensity = 0.56 + 0.4 * offer

        case "成功":
            let load = hit(0, 0.16, 0.27)
            let punch = hold(0.15, 0.3, 0.61, 0.89)
            let cheer = hit(0.41, 0.51, 0.65)
            let bow = hit(0.69, 0.815, 1)
            k.seat = load + 0.74 * hit(0.37, 0.44, 0.54) + 0.83 * bow
            k.hop = 0.025 * flight(0.2, 0.413)
            k.arm = 1.84 * punch - load - 0.83 * cheer - 0.59 * bow
            k.otherArm = 0.53 * load - 0.73 * punch + 1.97 * cheer + 0.74 * bow
            k.wrist = 0.97 * punch - 1.46 * cheer
            k.lean = side * (1.18 * punch - 1.62 * cheer - 0.85 * load)
            k.spine = side * (0.68 * punch - 0.83 * cheer)
            k.hipRoll = -0.78 * k.lean
            k.knee = side * (0.9 * load - 1.13 * punch + 0.64 * bow)
            k.walk = side * 1.24 * punch
            k.roll = -side * (1.12 * punch - 1.56 * cheer)
            k.nod = 0.71 * load - 1.17 * punch + 0.94 * cheer + 1.48 * bow
            k.ears = 1.08 * punch - 0.74 * bow
            k.gaze.y = -0.49 * punch + 0.74 * bow
            k.blink = bow
            k.speech = 0.79 * cheer
            face = "星星眼"

        case "失败":
            let flinch = hit(0, 0.13, 0.29)
            let droop = hold(0.15, 0.38, 0.68, 0.97)
            let shake = sin((t - 0.39) * tau * 4.2) * hold(0.31, 0.43, 0.59, 0.73)
            k.lean = side * (0.85 * flinch - 1.16 * droop + 0.24 * shake)
            k.spine = side * (0.54 * flinch - 0.83 * droop)
            k.hipRoll = -0.66 * k.lean
            k.knee = side * 1.24 * droop
            k.walk = -side * 0.91 * droop
            k.seat = 1.71 * droop + 0.37 * accent
            k.arm = 1.17 * flinch - 0.98 * droop + 0.92 * settle
            k.otherArm = 0.96 * flinch - 0.83 * droop
            k.wrist = -1.15 * droop + 0.49 * shake
            k.roll = side * (-0.82 * droop + 0.86 * shake)
            k.nod = 1.64 * droop - 1.04 * flinch - 0.55 * settle
            k.ears = -1.26 * droop + 0.34 * shake
            k.gaze.y = 0.93 * droop
            k.gaze.x = -side * (0.52 * droop + 0.34 * shake)
            k.blink = 0.79 * accent
            face = "委屈"

        case "生气":
            let wind = hit(0, 0.18, 0.31) + 0.73 * hit(0.36, 0.5, 0.63)
            let stamp = hit(0.21, 0.305, 0.45) + 0.89 * hit(0.535, 0.63, 0.8)
            let tremble = sin(tau * t * 8) * open
            k.hop = 0.009 * wind
            k.seat = 1.47 * stamp
            k.knee = side * (1.35 * wind - 0.96 * stamp)
            k.walk = side * (1.73 * wind - 0.59 * stamp)
            k.arm = 1.54 * wind - 1.04 * stamp + 0.28 * tremble
            k.otherArm = -0.78 * open + 0.66 * stamp
            k.wrist = 1.19 * wind - 0.97 * stamp
            k.lean = side * (1.37 * stamp - 0.67 * wind)
            k.spine = side * (0.47 * open + 0.48 * stamp)
            k.hipRoll = -0.78 * k.lean
            k.roll = side * (0.87 * stamp - 0.66 * wind + 0.18 * tremble)
            k.nod = 1.32 * stamp - 0.89 * wind
            k.gaze.y = -0.53 * stamp
            k.speech = 0.65 * stamp
            k.ears = -0.73 * open + 0.46 * tremble
            face = "生气"

        case "气鼓鼓":
            let puff = hold(0.07, 0.22, 0.67, 0.91)
            let turn = hold(0.23, 0.4, 0.72, 0.96)
            let peek = hit(0.55, 0.69, 0.81)
            k.breath = 1.34 * puff - 0.65 * settle
            k.lean = side * (0.79 * prepare - 1.36 * turn)
            k.spine = side * (0.61 * prepare - 0.73 * turn)
            k.hipRoll = -0.89 * k.lean
            k.knee = side * turn
            k.walk = -side * 0.83 * turn
            k.seat = 0.76 * prepare + 0.41 * settle
            k.roll = side * (0.7 * prepare - 1.42 * turn + 0.56 * peek)
            k.nod = -1.23 * turn + 0.61 * peek + 0.42 * settle
            k.arm = 1.1 * puff - 0.64 * turn
            k.otherArm = 1.14 * turn - 0.52 * prepare
            k.wrist = -1.31 * puff + 0.58 * peek
            k.ears = -0.86 * turn + 0.48 * peek
            k.gaze.x = side * (-0.92 * turn + 1.78 * peek)
            k.gaze.y = -0.37 * turn
            k.blink = hit(0.24, 0.34, 0.49)
            face = "气鼓鼓"

        case "晕乎乎":
            let a = tau * (t * 2.75 - 0.55 * t * t)
            let swing = side * sin(a) * open
            let tilt = side * sin(a - 0.8) * open
            let dip = (0.5 - 0.5 * cos(a * 2)) * open
            k.lean = 1.52 * swing
            k.spine = 0.83 * tilt
            k.hipRoll = -1.06 * swing
            k.knee = 1.02 * tilt
            k.walk = -0.94 * swing
            k.seat = 0.88 * dip + 0.42 * settle
            k.roll = 1.65 * side * sin(a - 1.32) * open
            k.nod = 1.27 * cos(a) * open
            k.arm = 0.67 * open + 1.03 * swing
            k.otherArm = 0.68 * open - 0.89 * swing
            k.wrist = 1.16 * side * tilt
            k.ears = 0.84 * swing
            k.gaze = CGPoint(x: 0.93 * cos(a + 0.6), y: 0.78 * sin(a + 0.6))
            face = "晕乎乎"

        case "坐下":
            // Transfer the weight to one hip, fold the free knee, settle on
            // contact, then lean over the feet before extending the legs.
            let sit = hold(0.13, 0.4, 0.705, 0.956)
            let sitBack = hit(0.07, 0.23, 0.41)
            let contact = hit(0.32, 0.405, 0.55)
            let rise = hit(0.64, 0.786, 0.936)
            k.seat = 2.34 * sit + 0.42 * contact + 0.35 * rise
            k.knee = side * (1.41 * sit + 0.44 * sitBack - 0.72 * rise)
            k.walk = -side * (1.47 * sit + 0.42 * rise)
            k.hipRoll = side * (-1.14 * sit + 0.74 * rise)
            k.lean = side * (0.95 * sit - 1.19 * sitBack - 1.3 * rise)
            k.spine = side * (0.6 * sit - 0.88 * sitBack - 0.96 * rise)
            k.arm = 1.37 * sitBack - 0.83 * sit + 1.42 * rise
            k.otherArm = -0.58 * sitBack + 0.88 * sit + 0.42 * rise
            k.wrist = 1.07 * sitBack - 0.92 * sit + 0.93 * rise
            k.roll = side * (1.14 * sit - 0.62 * sitBack - 0.84 * rise)
            k.nod = 1.21 * sitBack + 0.82 * contact - 0.53 * sit + 1.37 * rise
            k.gaze.y = 0.84 * sitBack - 0.34 * sit + 0.82 * rise
            k.blink = 0.79 * contact
            face = "微笑"
            intensity = 0.77

        case "伸懒腰":
            let lift = hold(0.13, 0.35, 0.67, 0.9)
            let reach = side * (hit(0.21, 0.41, 0.56) - hit(0.47, 0.65, 0.83))
            k.arm = 1.57 * lift + 0.42 * side * reach - 0.63 * prepare
            k.otherArm = 1.32 * lift - 0.54 * side * reach - 0.38 * prepare
            k.wrist = 1.1 * lift - 0.46 * side * reach
            k.lean = 1.34 * reach
            k.spine = 0.94 * reach
            k.hipRoll = -1.21 * reach
            k.knee = -0.73 * reach
            k.seat = 0.93 * prepare + 0.79 * settle
            k.roll = 1.18 * reach
            k.nod = 1.03 * prepare - 1.47 * lift + 1.16 * settle
            k.breath = 1.47 * lift - 0.64 * settle
            k.ears = 1.2 * lift - 0.48 * settle
            k.blink = hold(0.17, 0.33, 0.61, 0.8)
            k.gaze.y = -0.68 * lift
            k.speech = 0.73 * accent
            face = "困倦"
            intensity = 0.58

        case "奔跑":
            // Left and right contacts are half a cycle apart. Arms and hips
            // oppose the legs, and the lifted foot tucks under the knee.
            let run = hold(0.055, 0.195, 0.81, 0.965)
            let angle = tau * (t * (3.1 + style.spring * 1.68) - 0.22)
            let stride = sin(angle) * run
            let lift = sin(angle) * sin(angle) * run
            let pump = sin(angle - 0.38) * run
            let brake = hit(0.79, 0.92, 1)
            k.walk = side * 1.87 * stride
            k.knee = side * (1.32 * cos(angle - 0.56) * run - 0.74 * prepare + 0.79 * brake)
            k.hop = 0.016 * lift
            k.seat = 0.73 * (run - lift) + 0.89 * prepare + 1.06 * brake
            k.hipRoll = side * 1.22 * stride
            k.lean = side * (0.89 * run + 0.48 * pump - 0.86 * brake)
            k.spine = side * (0.78 * run - 0.33 * stride - 0.61 * brake)
            k.roll = side * (-0.46 * run + 0.47 * pump)
            k.nod = 0.82 * prepare + 0.76 * run - 0.68 * lift + 0.92 * brake
            k.arm = -1.59 * pump + 0.53 * prepare + 0.92 * brake
            k.otherArm = 1.44 * pump - 0.48 * prepare - 0.81 * brake
            k.wrist = -1.04 * stride
            k.trail = -side * (0.88 * run + 0.42 * pump)
            k.hair = -side * (0.71 * run + 0.18 * lift)
            k.ears = -0.78 * run + 0.5 * lift
            k.gaze.x = 0.79 * side * run
            k.gaze.y = -0.24 * run
            k.brows = 0.53 * run
            k.speech = 0.28 * lift
            face = "开心"
            intensity = 0.44

        case "练习":
            let cut = hit(0.21, 0.33, 0.5)
            let counter = hit(0.46, 0.58, 0.79)
            let finish = hit(0.67, 0.78, 0.97)
            let sweep = cut - counter + 0.52 * finish
            k.roll = side * (0.92 * sweep - 0.63 * prepare)
            k.nod = 0.7 * prepare + 0.64 * cut - 0.69 * counter + 0.92 * finish
            k.gaze.x = side * (0.79 * sweep - 0.5 * prepare)
            k.gaze.y = 0.58 * prepare - 0.39 * counter
            k.lean = side * (1.21 * sweep - 0.87 * prepare)
            k.spine = side * 0.81 * sweep
            k.hipRoll = -0.86 * k.lean
            k.knee = side * (1.14 * sweep - 0.62 * prepare)
            k.walk = -side * 1.15 * sweep
            k.seat = 0.66 * prepare + 0.77 * cut + 0.59 * finish
            k.arm = 1.56 * sweep - 0.72 * prepare
            k.otherArm = -1.37 * sweep + 0.69 * finish
            k.wrist = 1.17 * sweep
            k.gleam = open
            switch detail {
            case "刀鞘":  // Crouch, draw, hold the line, return to the scabbard.
                let draw = hold(0.21, 0.314, 0.55, 0.72)
                k.arm = -1.11 * prepare + 1.76 * draw - 0.84 * finish
                k.otherArm = -1.22 * draw + 0.75 * finish
                k.lean = side * (1.42 * draw - 1.04 * prepare - 0.53 * finish)
                k.seat = 1.43 * prepare + 1.16 * draw
                k.blink = finish
                k.brows = 0.72 * draw
            case "掌心":
                let toss = flight(0.29, 0.69)
                k.gaze.y = -0.95 * toss + 0.58 * finish
                k.nod = -1.31 * toss + 1.1 * finish
                k.arm = 1.69 * cut - 1.08 * counter + 1.32 * finish
                k.wrist = -prepare + 1.47 * cut - 1.15 * finish
                face = "微笑"
            case "青溟":
                k.arm = 1.54 * open - 0.43 * answer
                k.otherArm = 1.38 * answer - 0.82 * accent
                k.walk = 1.63 * open
                k.knee = -1.47 * open
                k.lean = -0.84 * open
                k.blink = 0.86 * accent
                k.gaze.y = -0.94 * answer
            case "鬓边":
                k.arm = 1.29 * accent - 0.73 * answer
                k.wrist = 1.42 * sin(2 * tau * t) * open
                k.otherArm = 1.44 * answer
                k.roll = -1.16 * accent + 1.02 * answer
                k.blink = answer
                face = "微笑"
            case "剑柄":
                k.otherArm = 1.54 * cut + 1.21 * counter - 1.13 * prepare - 0.72 * finish
                k.arm = 1.44 * counter - 1.12 * cut
                k.hop = 0.021 * flight(0.37, 0.6)
                k.seat = 1.18 * cut + 1.34 * hit(0.6, 0.655, 0.73)
                k.brows = 0.69 * open
            case "裙摆":
                k.arm = 1.38 * open + 0.26 * sweep
                k.hipRoll = 1.43 * sweep
                k.seat = 1.57 * finish
                k.nod = 1.34 * finish - 0.79 * accent
                face = "害羞"
            case "披风":
                k.lean = 1.41 * accent - 1.29 * answer
                k.spine = -0.91 * accent + 0.96 * answer
                k.trail = -1.41 * accent + 1.32 * answer
                k.ornament = 1.25 * answer
                face = "得意"
            case "发饰":
                k.arm = 1.22 * accent - 0.41 * cut + 0.94 * answer
                k.ornament = 1.32 * sweep
                k.roll = -1.29 * accent + 0.81 * finish
                k.blink = counter
                face = "微笑"
            case "袖口":
                k.otherArm = 1.39 * counter + 0.69 * prepare
                k.wrist = 1.36 * sweep
                k.hop = 0.016 * flight(0.22, 0.49)
                k.ornament = -1.28 * sweep
                face = "得意"
            case "指尖":
                let count = cos((t - 0.22) * tau * 4.3) * open
                k.wrist = 1.52 * count
                k.arm = 0.57 * open + 0.88 * count
                k.otherArm = -1.24 * count
                k.nod = -0.97 * count
                face = "坏笑"
            case "手套":
                k.arm = 1.64 * cut + 1.52 * finish - 0.89 * counter
                k.otherArm = 1.46 * counter - cut
                k.seat = 0.99 * counter + 0.8 * prepare
                k.hop = 0.024 * flight(0.64, 0.86)
                face = "开心"
            case "袖边":
                k.arm = 1.38 * open + 0.48 * sweep
                k.otherArm = 1.27 * open - 0.71 * sweep
                k.hop = 0.021 * (flight(0.2, 0.38) + flight(0.47, 0.65))
                k.roll = 1.34 * sweep
                face = "大笑"
            case "扩音器":
                let beat = sin((t - 0.28) * 3.75 * tau) * open
                k.arm = 1.2 * open + 0.54 * beat
                k.otherArm = 1.42 * beat
                k.nod = -1.08 * beat
                k.speech = 0.89 * max(0, beat)
                k.hop = 0.014 * max(0, beat)
                face = "兴奋"
            case "铃铛":
                let chime = sin((t - 0.18) * 2.4 * tau) * open
                k.nod = 0.74 * prepare - 1.02 * cut + 0.73 * finish
                k.arm = 0.73 * open + 0.43 * chime
                k.ornament = 1.01 * chime
                k.otherArm = 1.11 * counter - 0.53 * finish
                k.wrist = 0.57 * chime
                k.blink = 0.78 * finish
                face = "微笑"
            case "手心":
                k.arm = 1.87 * cut + 1.73 * counter - 1.05 * prepare
                k.otherArm = 1.24 * finish
                k.wrist = 1.36 * (cut + counter) - 0.75 * finish
                k.blink = finish
                face = "开心"
            case "白翼":
                k.arm = 1.39 * open + 0.34 * sweep
                k.otherArm = 1.21 * open - 0.56 * sweep
                k.ears = 1.34 * accent - 0.97 * answer
                k.hop = 0.026 * flight(0.23, 0.74)
                face = "微笑"
            case "夜翼":
                k.arm = -1.08 * accent + 1.64 * answer
                k.ears = -1.22 * accent + 1.32 * answer
                k.seat = 1.42 * accent
                k.hop = 0.018 * flight(0.51, 0.8)
                face = "坏笑"
            default:  // 羽尖
                k.trail = 1.34 * sweep
                k.hair = 1.13 * sweep
                k.arm = 1.28 * accent + 0.47 * answer
                k.otherArm = 1.44 * answer
                k.roll = -1.33 * sweep
                face = "微笑"
            }
        default: return nil
        }

        // Individual follow-through applies to the common repertoire too.
        let energy = value == "睡觉" ? 0.22 : 1
        let response = (accent - answer) * energy
        switch detail {
        case "刀鞘":
            k.ears += 0.69 * (prepare - settle)
            k.otherArm -= 0.31 * accent
        case "掌心":
            k.wrist += 0.42 * response
            k.ears += 0.53 * response
        case "青溟":
            k.otherArm += 0.38 * response
            k.ornament += 0.7 * answer
        case "鬓边":
            k.hair -= 0.41 * response
            k.wrist -= 0.35 * answer
        case "剑柄":
            k.trail += 0.57 * response
            k.otherArm += 0.33 * prepare
        case "裙摆":
            k.hipRoll += 0.35 * response
            k.trail -= 0.58 * response
        case "披风":
            k.trail -= 0.72 * response
            k.hair -= 0.37 * response
        case "发饰":
            k.ornament += 0.89 * response
            k.roll += 0.21 * response
        case "袖口":
            k.ornament -= 0.64 * response
            k.otherArm += 0.39 * answer
        case "指尖":
            k.wrist -= 0.44 * response
            k.knee += 0.27 * response
        case "手套":
            k.otherArm += 0.41 * response
            k.nod += 0.29 * settle
        case "袖边":
            k.arm -= 0.38 * response
            k.ornament += 0.56 * response
        case "扩音器":
            k.nod += 0.37 * response
            k.wrist += 0.32 * accent
        case "铃铛":
            k.roll -= 0.29 * response
            k.wrist += 0.26 * accent
            k.ears += 0.44 * answer
        case "手心":
            k.lean += 0.26 * response
            k.otherArm -= 0.41 * response
        case "白翼":
            k.ears += 0.64 * response
            k.ornament += 0.47 * answer
        case "夜翼":
            k.ears -= 0.62 * response
            k.roll -= 0.29 * response
        default:
            k.hair += 0.41 * response
            k.trail += 0.56 * response
        }
        return Take(body: k, face: face, intensity: intensity)
    }
}
