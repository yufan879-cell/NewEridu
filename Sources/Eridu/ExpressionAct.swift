import Foundation

/// Local facial performance. Call after body motion so a held expression can
/// take over a resting blink, then release it without affecting the skeleton.
enum ExpressionAct {
    // Blend an existing voice envelope and the jaw keyframe without an
    // abrupt change of velocity when one overtakes the other. The fourth
    // power keeps the larger opening dominant, with exact zero/full stops.
    static func jawOpening(_ voice: Double, _ key: Double) -> Double {
        guard key > 0 else { return voice }
        guard voice > 0 else { return min(1, key) }
        let a = min(1, voice), b = min(1, key)
        let v = a * a * a * a, k = b * b * b * b
        return max(a, b, sqrt(sqrt(v + (1 - v) * k)))
    }

    private struct Manner {
        let pace, glance, jaw, warmth, asymmetry: Double
        let singleEye: Bool
        init(
            _ pace: Double, _ glance: Double, _ jaw: Double, _ warmth: Double, _ asymmetry: Double, single: Bool = false
        ) {
            self.pace = pace
            self.glance = glance
            self.jaw = jaw
            self.warmth = warmth
            self.asymmetry = asymmetry
            self.singleEye = single
        }
    }

    // A costume's facing, available eye, and temperament determine which eye
    // leads, how long she holds a look, and how broad her smile can become.
    private static let manners: [String: Manner] = [
        "刀鞘": .init(0.82, -0.68, 0.78, 0.75, 0.67),
        "掌心": .init(0.93, 0.77, 0.86, 0.91, 0.82),
        "青溟": .init(0.78, 0.70, 0.88, 0.76, 0.62),
        "鬓边": .init(0.86, -0.76, 0.82, 0.82, 0.88),
        "剑柄": .init(1.03, -0.91, 0.93, 0.96, 0.80),
        "裙摆": .init(0.96, 0.79, 0.91, 1.14, 0.74),
        "披风": .init(0.85, 0.82, 0.94, 0.78, 0.91),
        "发饰": .init(0.89, -0.71, 0.84, 0.93, 0.87),
        "袖口": .init(1.06, -0.91, 0.98, 0.94, 1.04),
        "指尖": .init(1.15, 1.00, 1.02, 1.02, 1.10),
        "手套": .init(1.18, 0.97, 1.12, 1.04, 0.89, single: true),
        "袖边": .init(1.24, -0.92, 1.04, 1.10, 1.04, single: true),
        "扩音器": .init(1.14, 0.92, 1.08, 1.03, 1.01),
        "铃铛": .init(1.11, 0.87, 1.12, 1.07, 1.05),
        "手心": .init(1.19, -0.96, 1.07, 1.18, 1.12),
        "白翼": .init(0.92, -0.85, 0.95, 0.94, 0.99),
        "夜翼": .init(0.85, 0.86, 0.89, 0.84, 1.14),
        "羽尖": .init(1.09, -0.98, 1.03, 1.12, 0.96),
    ]
    private static let fallback = Manner(1, 0.8, 1, 1, 1)

    static func apply(_ value: String, detail: String, phase: Double, strength: Double, to p: inout Pose) {
        guard let i = expressions.firstIndex(of: value), phase.isFinite, strength.isFinite else { return }
        let id = i + 1
        let t = min(1, max(0, phase))
        let gain = min(1.4, max(0, strength))
        let m = manners[detail] ?? fallback
        func unit(_ x: Double) -> Double { min(1, max(0, x)) }
        func smooth(_ x: Double) -> Double {
            let q = unit(x)
            return q * q * (3 - 2 * q)
        }
        func beat(_ at: Double, _ width: Double) -> Double {
            smooth(1 - abs(t - at) / width)
        }
        let attack: Double
        switch value {
        case "震惊", "豆豆眼", "生气", "装死": attack = 0.095
        case "流泪", "困倦", "脸红", "灵魂出窍": attack = 0.30
        default: attack = 0.19
        }
        let envelope = smooth(t * m.pace / attack) * smooth((1 - t) / 0.22)
        let weight = envelope * min(1, gain)
        p.expression = id
        p.expressionWeight = weight
        p.expressionPhase = t
        guard weight > 0 else { return }

        let drift = sin((t * m.pace - 0.12) * 2 * .pi)
        let pulse = sin((t * m.pace - 0.13) * 6 * .pi)
        let lift = beat(0.27 / m.pace, 0.15)
        let late = smooth((t * m.pace - 0.36) / 0.27)
        let quick = beat(0.27 / m.pace, 0.08) + 0.68 * beat(0.69, 0.07)
        let s = m.glance < 0 ? -1.0 : 1.0
        var lid = 0.0
        var wink = 0.0
        var brow = 0.0
        var raised = 0.0
        var widen = 0.0
        var grin = 0.0
        var smirk = 0.0
        var jaw = 0.0
        var red = 0.0
        var glint = 0.0
        var tear = 0.0
        var x = 0.12 * drift
        var y = -0.06 * pulse
        switch value {
        case "开心":
            lid = 0.10 + 0.22 * lift
            brow = -0.29
            grin = 0.94
            jaw = 0.34 + 0.15 * pulse + 0.14 * lift
            red = 0.50
            glint = 0.83
            y = -0.18
        case "大笑":
            lid = 1
            brow = -0.54
            grin = 1.16
            red = 0.72
            jaw = 0.83 + 0.17 * sin(m.pace * t * 24)
            tear = 0.27 * late
        case "微笑":
            lid = 0.25 + 0.50 * beat(0.62 / m.pace, 0.18)
            brow = -0.18
            grin = 0.74 + 0.1 * drift
            smirk = 0.16
            glint = 0.52
            red = 0.24
            y = 0.06
        case "害羞":
            lid = 0.28 + 0.61 * quick
            brow = -0.63
            raised = 0.17
            grin = 0.41
            red = 0.94
            glint = 0.36
            x = -0.94 + 0.56 * late
            y = 0.65 - 0.34 * late
        case "脸红":
            widen = 0.45 + 0.24 * lift
            brow = -0.38
            jaw = 0.19 + pulse * 0.07
            x = 0.32 * drift
            y = 0.22
            red = 1.27
            glint = 0.88
        case "傲娇":
            lid = 0.27
            wink = 0.21 * late
            brow = 0.53
            raised = 0.69
            grin = -0.48 + 0.64 * late
            smirk = -0.48
            x = 0.98 - 0.42 * late
            y = -0.24
            red = 0.67
        case "生气":
            lid = 0.09
            brow = 1.25
            raised = 0.13 * pulse
            grin = -0.86
            jaw = 0.26 + 0.31 * lift + 0.13 * pulse
            red = 0.52
            y = -0.09
        case "气鼓鼓":
            lid = 0.27 + 0.08 * pulse
            brow = 0.92
            grin = -0.96
            red = 1.04
            smirk = 0.24 * drift
            x = -0.56 * late
            y = -0.18
        case "委屈":
            lid = 0.12 + 0.08 * drift
            brow = -0.98
            grin = -0.88
            red = 0.43
            tear = 0.88
            glint = 1
            x = -0.14
            y = -0.48 + 0.15 * pulse
        case "流泪":
            lid = 0.27 + 0.53 * quick
            brow = -1.1
            grin = -0.92
            red = 0.68
            tear = 1
            glint = 1
            jaw = 0.38 + 0.13 * pulse
            y = 0.38
        case "无语":
            lid = 0.51 + 0.055 * drift
            brow = 0.08
            raised = 0.26
            grin = -0.17
            x = 0.82 * (1 - 2 * late)
            y = -0.38
        case "黑线":
            lid = 0.42
            brow = -0.18
            raised = 0.32 + 0.16 * pulse
            grin = -0.47
            smirk = 0.53
            x = -0.42
            y = 0.31
        case "豆豆眼":
            widen = 0.46
            brow = -0.18
            jaw = 0.20 * lift
            x = -0.78 + 1.56 * late
            y = 0.22 * drift
        case "星星眼":
            widen = 0.84 + 0.10 * pulse
            brow = -0.43
            glint = 1
            red = 0.58
            grin = 0.69
            jaw = 0.44 + 0.12 * pulse
            y = -0.22
        case "问号脸":
            lid = 0.09
            wink = 0.21
            raised = 1.11
            brow = -0.19
            widen = 0.52
            x = 0.74 * drift
            y = -0.48
            smirk = -0.58
            jaw = 0.32 - 0.18 * late
        case "震惊":
            widen = 1.12 + 0.22 * lift
            brow = -0.64
            jaw = 0.83 + 0.16 * lift - 0.17 * late
            x = 0.08 * pulse
            y = -0.13
            glint = 0.64
        case "石化":
            widen = 0.79
            brow = -0.28
            jaw = 0.56 + 0.15 * lift
            x = 0
            y = -0.12
        case "灵魂出窍":
            lid = 0.12 + 0.15 * late
            brow = -0.79
            jaw = 0.56 + 0.08 * pulse
            x = 0.06 * drift
            y = -0.96
        case "疲惫":
            lid = 0.46 + 0.16 * late
            wink = 0.08
            brow = -0.59
            grin = -0.62
            jaw = 0.29 * beat(0.56, 0.22)
            x = -0.32
            y = 0.52
        case "困倦":
            lid = 0.38 + 0.48 * smooth(t * 1.5) - 0.23 * beat(0.67, 0.12)
            brow = -0.31
            jaw = 0.74 * beat(0.49, 0.31)
            y = 0.61
            tear = 0.36
        case "打瞌睡":
            lid = 1 - 0.39 * beat(0.75 / m.pace, 0.085)
            brow = -0.15
            grin = 0.08
            jaw = 0.16 + 0.14 * drift
            red = 0.18
            y = 0.36
        case "得意":
            lid = 0.26 + 0.38 * lift
            wink = 0.18
            brow = 0.20
            raised = 0.52
            grin = 0.84
            smirk = 0.86
            x = 0.54
            y = 0.16
            glint = 0.54
        case "坏笑":
            lid = 0.11
            wink = 0.89 - 0.67 * smooth((t - 0.67) / 0.16)
            brow = 0.18
            raised = 0.76
            grin = 0.96
            smirk = 1.12
            jaw = 0.27 + 0.10 * pulse
            x = -0.42
            glint = 0.94
        case "晕乎乎":
            widen = 0.51
            brow = -0.35
            grin = -0.17
            jaw = 0.30 + 0.12 * pulse
            red = 0.63
            x = sin(14 * t)
            y = cos(14 * t) * 0.72
        case "装死":
            brow = -0.11
            grin = -0.23
            smirk = 0.48
            jaw = 0.22 + 0.08 * drift
            x = 0
            y = 0
        case "偷看":
            lid = 0.89 - 0.76 * smooth((t - 0.15) / 0.17) + 0.53 * beat(0.75, 0.11)
            wink = 1
            raised = 0.78
            grin = 0.33
            smirk = 0.26
            x = 0.95 - 0.62 * late
            y = -0.17
            red = 0.42
            glint = 0.72
        case "兴奋":
            widen = 0.64 + 0.22 * pulse
            brow = -0.44
            grin = 1.09
            jaw = 0.71 + 0.19 * pulse
            red = 0.79
            x = 0.32 * drift
            y = -0.40
            glint = 1
        default: return
        }
        func blend(_ base: Double, _ target: Double) -> Double { base + (target - base) * weight }
        let amp = max(1, gain)
        let leadLeft = m.singleEye ? id == 23 : s < 0
        let tilt = raised * m.asymmetry * (leadLeft ? 1 : -1)
        let shut = unit(lid + wink)
        // The renderer uses max(blink, lid). Interpolate the visible lid
        // position so a blink handed off to a laugh stays fully closed.
        let restingBlink = unit(p.blink)
        p.leftLid = blend(max(p.leftLid, restingBlink), unit((leadLeft ? shut : lid) * amp))
        p.rightLid = blend(max(p.rightLid, restingBlink), unit((leadLeft ? lid : shut) * amp))
        p.blink *= 1 - weight
        p.brows = blend(p.brows, brow * min(amp, 1.14))
        p.leftBrow = blend(p.leftBrow, tilt)
        p.rightBrow = blend(p.rightBrow, -tilt)
        p.widen = blend(p.widen, min(1.44, widen * amp))
        p.smile = blend(p.smile, grin * min(1.14, m.jaw * amp))
        p.smirk = blend(p.smirk, smirk * m.asymmetry * s)
        p.speech = jawOpening(p.speech, unit(jaw * m.jaw * gain) * envelope)
        p.gaze.x = blend(p.gaze.x, x * m.glance)
        p.gaze.y = blend(p.gaze.y, y)
        p.blush = blend(p.blush, min(1.36, red * m.warmth * amp) * smooth(t / 0.32))
        p.gleam = blend(p.gleam, unit(glint * (0.93 + 0.07 * pulse) * amp))
        p.tears = blend(p.tears, tear * smooth(t / 0.40))
        if id == 17 { p.stone = blend(p.stone, 1) }
    }
}
