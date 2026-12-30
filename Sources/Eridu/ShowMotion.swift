import Foundation

/// Direct the two drawings like animation keys. The timing, rebound and
/// follow-through belong to the gesture. The character's existing body and
/// expression tracks keep playing underneath and drive the local joints.
enum ShowMotion {
    private enum Gesture {
        case listen, gather, cut, turn, bow, watch, flick, rest, offer, drift, catchPetal, flap
        case inspect, draw, dust, stretch, brace, takeOff, lean, laugh, strut, nod, clap, sway
        case hide, peek, whisper, hail, sing, curl, skirt, dance, stamp
    }
    private struct Beat {
        let gesture: Gesture
        let hit: Double
        let sign: Double
        init(_ gesture: Gesture, _ hit: Int) {
            self.gesture = gesture
            self.hit = Double(abs(hit)) / 100
            sign = hit < 0 ? -1 : 1
        }
    }
    private static let score: [String: [Beat]] = [
        "刀鞘": [
            .init(.listen, -36), .init(.gather, -42), .init(.turn, -39), .init(.listen, -43), .init(.bow, 41),
            .init(.watch, -45), .init(.cut, -44), .init(.rest, 37),
        ],
        "掌心": [
            .init(.offer, -46), .init(.turn, 42), .init(.bow, -38), .init(.catchPetal, -51), .init(.flick, -36),
            .init(.watch, 41), .init(.curl, 44), .init(.rest, -40),
        ],
        "青溟": [
            .init(.catchPetal, -45), .init(.flap, -38), .init(.watch, -36), .init(.gather, 44), .init(.flick, 41),
            .init(.listen, 37), .init(.hail, -43), .init(.drift, 46),
        ],
        "鬓边": [
            .init(.inspect, 40), .init(.turn, 43), .init(.draw, -41), .init(.dust, -38), .init(.lean, 42),
            .init(.flick, 45), .init(.stretch, -37), .init(.listen, 39),
        ],
        "剑柄": [
            .init(.gather, 42), .init(.inspect, 40), .init(.brace, -39), .init(.cut, 46), .init(.hide, -34),
            .init(.takeOff, 44), .init(.drift, 43), .init(.rest, 38),
        ],
        "裙摆": [
            .init(.bow, -39), .init(.strut, 42), .init(.lean, -46), .init(.stretch, 39), .init(.watch, 41),
            .init(.flick, -43), .init(.skirt, -39), .init(.hide, 37),
        ],
        "披风": [
            .init(.brace, -40), .init(.turn, 43), .init(.lean, -44), .init(.gather, 47), .init(.bow, 40),
            .init(.offer, 45), .init(.watch, -40), .init(.nod, 42),
        ],
        "发饰": [
            .init(.inspect, 42), .init(.dust, -39), .init(.watch, -44), .init(.drift, -39), .init(.turn, -43),
            .init(.laugh, 39), .init(.bow, -43), .init(.stretch, 40),
        ],
        "袖口": [
            .init(.stamp, -35), .init(.dust, 40), .init(.strut, -42), .init(.brace, -38), .init(.flick, 39),
            .init(.turn, 35), .init(.stamp, 36), .init(.peek, -43),
        ],
        "指尖": [
            .init(.strut, 40), .init(.turn, -36), .init(.clap, 37), .init(.flick, 35), .init(.sway, 33),
            .init(.lean, -38), .init(.curl, 40), .init(.dance, 42),
        ],
        "手套": [
            .init(.offer, -37), .init(.watch, 42), .init(.nod, -38), .init(.clap, 36), .init(.hide, -37),
            .init(.peek, 46), .init(.brace, -42), .init(.rest, 38),
        ],
        "袖边": [
            .init(.hail, 36), .init(.stamp, -35), .init(.dance, 40), .init(.turn, -43), .init(.skirt, 42),
            .init(.peek, -44), .init(.laugh, 39), .init(.rest, 37),
        ],
        "扩音器": [
            .init(.sing, -41), .init(.listen, 40), .init(.nod, 35), .init(.hail, -38), .init(.sing, -36),
            .init(.sway, -32), .init(.gather, 43), .init(.bow, 41),
        ],
        "铃铛": [
            .init(.hail, -36), .init(.listen, 42), .init(.offer, -43), .init(.skirt, 41), .init(.hail, 40),
            .init(.gather, 44), .init(.inspect, -41), .init(.bow, -39),
        ],
        "手心": [
            .init(.hail, -39), .init(.dance, 42), .init(.strut, -38), .init(.sway, 35), .init(.flick, 42),
            .init(.offer, 39), .init(.turn, -36), .init(.bow, -39),
        ],
        "白翼": [
            .init(.offer, 43), .init(.flap, -38), .init(.flap, 47), .init(.peek, -41), .init(.bow, 39),
            .init(.dance, -40), .init(.drift, 41), .init(.rest, -39),
        ],
        "夜翼": [
            .init(.bow, -43), .init(.peek, 47), .init(.drift, -42), .init(.offer, 38), .init(.turn, -41),
            .init(.whisper, 44), .init(.curl, -39), .init(.watch, 46),
        ],
        "羽尖": [
            .init(.bow, 41), .init(.sway, -34), .init(.dance, 42), .init(.drift, -44), .init(.stamp, 45),
            .init(.offer, -39), .init(.listen, 42), .init(.turn, -43),
        ],
    ]
    static func hit(_ detail: String, _ slot: Int) -> Double {
        guard let row = score[detail], row.indices.contains(slot) else { return 0.4 }
        return row[slot].hit
    }
    static func perform(
        _ detail: String, _ slot: Int, _ clip: ActingClip, _ t: Double,
        _ gain: Double, _ p: inout Pose
    ) {
        guard let row = score[detail], row.indices.contains(slot), t > 0, t < 1 else { return }
        let beat = row[slot]
        let seconds = t * clip.duration
        let remaining = clip.duration - seconds
        // One very short handoff at either end. At the action accent switch
        // drawings on the movement itself. No long dissolve between faces.
        let edge = min(seconds, remaining)
        let wait = min(0.116, clip.duration * 0.052)
        let alpha = softEdge((edge - wait) / 0.092)
        guard alpha > 0, let pair = ShowLibrary.pair(detail, slot, title: clip.title) else { return }
        let d = beat.sign
        let hit = beat.hit
        let dt = (t - hit) * clip.duration
        func bell(_ center: Double, _ half: Double) -> Double {
            softEdge(1 - abs(t - center) / half)
        }
        let prep = bell(hit - 0.087, 0.155)
        let release = bell(hit + 0.066, 0.133)
        let settle = bell(hit + 0.21, 0.14)
        let lead = softEdge((t - 0.08) / 0.15) * softEdge((0.94 - t) / 0.18)
        let drive = release - prep * 0.74 - settle * 0.32
        let turn = softEdge((t - hit + 0.085) / 0.16) * softEdge((0.93 - t) / 0.18)
        let pulse = sin((t - hit) * 4 * Double.pi)
        let slow = sin(seconds * 2.9 - 0.6)
        let lag = sin(seconds * 3.4 - 1.4)
        let flow = 0.58 * lag + 0.42 * sin((t - hit - 0.073) * 4 * Double.pi)
        var useB = t >= hit
        var a = CelAct()
        a.body = d * (0.64 * slow + 1.55 * drive) + p.lean * 0.86
        a.head = 1.25 * lag + p.roll * 1.24 + d * (0.86 * settle - 0.87 * release)
        a.dip = 0.006 * p.nod + 0.006 * p.knee + 0.011 * prep - 0.004 * slow
        a.yaw = (p.spine * 2.8 + 3.2 * d * pulse) * lead
        a.arms = [
            p.arm * 1.38 + d * drive, p.wrist * 1.95 - 0.5 * lag,
            p.otherArm * 1.58 - d * drive, p.ornament * 1.21 + 0.87 * lag,
        ]
        a.prop = 1.12 * p.wrist + 1.1 * flow
        a.trail = -1.38 * p.hair - d * (1.92 * flow + 1.38 * settle)
        a.pink = p.blush
        a.lid = max(0, min(p.leftLid, p.rightLid))
        a.wink = max(0, p.leftLid)
        a.mouth = p.smile * 0.09
        let repeated = ["两拍摇摆", "左右摆肩", "左右招手", "交替摆臂", "拍拍手套", "拍掌预备", "尾尖点拍", "原地点步"]
        var distance = abs(dt)
        if repeated.contains(clip.title) {
            useB = (t >= hit && t < hit + 0.175) || t >= hit + 0.348
            distance = min(distance, min(abs(t - hit - 0.175), abs(t - hit - 0.348)) * clip.duration)
        }
        switch beat.gesture {
        case .listen:
            a.head += d * (3.9 * turn + 1.4 * settle)
            a.arms.w -= 3 * turn
            a.yaw += d * 5.2 * lead
        case .gather:
            a.dip += 0.019 * release + 0.008 * turn
            a.arms += SIMD4(-2.8, 2.0, 2.8, -2.0) * drive
            a.trail -= 2.5 * settle
        case .cut:
            a.arms += SIMD4(-3.1, 4.8, 3.2, -4.5) * drive * d
            a.prop += d * (6.4 * drive - 1.65 * settle)
            a.yaw += d * 9 * drive
        case .turn:
            a.yaw += d * (14 * drive + 3.2 * turn)
            a.head -= d * 3.3 * drive
            a.trail += d * (3.8 * prep - 4.5 * release - 1.8 * settle)
        case .bow:
            a.dip += 0.026 * turn + 0.009 * release
            a.body += 2.45 * d * turn
            a.head += d * 3.1 * turn
            a.lid = max(a.lid, turn)
        case .watch:
            a.head += d * (3 * turn - 1.4 * prep)
            a.yaw += d * 6.9 * turn
            a.dip -= 0.013 * turn
        case .flick, .dust:
            let flick = drive + (beat.gesture == .dust ? 0.71 : 0.45) * bell(hit + 0.24, 0.068)
            a.arms += SIMD4(-1.8, 5.0, 1.2, -4.9) * flick * d
            a.prop += 5.4 * d * flick
        case .rest:
            a.dip += 0.011 * turn + 0.006 * slow
            a.head += 3.1 * d * turn + 0.9 * slow
            a.lid = max(a.lid, turn)
            a.arms *= 0.53
        case .offer:
            a.head += 2.8 * d * turn
            a.dip += 0.012 * release
            a.arms += SIMD4(2.6, -4.2, -2.6, 4.2) * (0.3 * turn + 0.7 * drive)
        case .drift, .skirt:
            a.body += 1.85 * d * slow
            a.trail += 3.6 * d * lag
            a.prop -= 2.1 * d * lag
            a.arms += SIMD4(1.8, 2.3, -1.8, -2.3) * pulse
        case .catchPetal:
            a.head += 2.9 * d * turn
            a.arms += SIMD4(-2.5, 3.8, 2.5, -3.8) * drive
            a.dip += 0.013 * release
        case .flap:
            a.trail -= d * (4.0 * drive + 2 * flow)
            a.prop += d * (3.8 * drive + 2 * flow)
            a.dip -= 0.013 * release
        case .inspect:
            a.head += 3.2 * d * turn
            a.arms += SIMD4(1.6, 2.5, -1.6, -2.5) * pulse
            a.dip += 0.009 * turn
        case .draw:
            a.prop += d * 5.2 * drive
            a.arms.x -= 3.4 * drive
            a.arms.y += 6.3 * drive
            a.dip += 0.017 * release
        case .stretch:
            a.dip -= 0.014 * turn
            a.body += d * 2.9 * turn
            a.arms += SIMD4(-2.3, 1, 2.3, -1) * lead
        case .brace, .lean:
            a.body += d * (2.6 * turn + 1.8 * drive)
            a.dip += 0.021 * release + 0.008 * turn
            a.trail += 2.6 * d * settle
        case .takeOff:
            let flight = max(0, min(1, (t - 0.09) / (hit - 0.09)))
            a.lift = 0.063 * 4 * flight * (1 - flight)
            a.dip += 0.029 * release - 0.009 * settle
            a.trail -= 4.7 * drive
        case .laugh:
            let laugh = sin(dt * 17) * turn
            a.dip += 0.008 * laugh
            a.head += d * (3.0 * turn + 1.1 * laugh)
            a.mouth += 0.22 * turn
        case .strut, .stamp:
            a.dip += 0.019 * release - 0.007 * settle
            a.travel = 0.016 * d * (turn - prep)
            a.body += d * 1.4 * drive
        case .nod:
            let nod = release + 0.62 * bell(hit + 0.25, 0.084) - 0.47 * prep
            a.head += d * 2.2 * nod
            a.dip += 0.02 * nod
        case .clap:
            a.arms += SIMD4(-2, 3.5, 2, -3.5) * cos((t - hit) * 18.0)
            a.dip += 0.014 * bell(hit + 0.35, 0.09)
        case .sway:
            let sway = sin((t - hit + 0.082) * 18.05) * lead
            a.body += d * 2.75 * sway
            a.head -= d * 1.82 * sway
            a.trail -= d * 2.9 * sway
        case .hide, .peek:
            a.head += d * 3.5 * turn
            a.dip += (beat.gesture == .hide ? 0.017 : -0.01) * turn
            a.travel = 0.02 * d * turn
        case .whisper:
            a.head += d * 2.4 * turn
            a.dip += 0.018 * turn
            a.mouth += 0.12 * (1 + cos(seconds * 16)) * turn
        case .hail:
            let wave = sin((t - hit) * 23) * turn
            a.arms += SIMD4(2, -5.4, -2, 5.4) * wave * d
            a.head += d * 2.7 * release
        case .sing:
            a.mouth += (0.2 + 0.18 * sin(seconds * 15)) * turn
            a.dip += 0.013 * pulse
            a.arms.y += d * 3 * drive
        case .curl:
            a.trail += d * 4.25 * flow
            a.prop -= d * 3.0 * flow
            a.arms += SIMD4(1.8, -3.0, -1.8, 3.0) * turn
        case .dance:
            a.yaw += d * 9.3 * drive
            a.trail += 3.4 * d * flow
            a.dip += 0.013 * prep + 0.009 * settle
            if clip.title == "空中击拍" {
                let flight = min(1, max(0, (t - hit) / 0.32))
                a.lift = 0.052 * 4 * flight * (1 - flight)
            }
        }
        let mesh = useB ? pair.second : pair.first
        if mesh.registration?.winged == true {
            let flutter = 2.5 * lag + 1.45 * p.wingBalance + 1.9 * drive
            a.trail += flutter
            a.prop -= flutter
        }
        ShowLibrary.approach(
            detail, slot: slot, key: useB ? 1 : 0, neighbor: useB ? 0 : 1,
            u: distance / 0.165, act: &a)
        let intensity = min(1.12, gain)
        let accent = ShowAccent(detail: detail, slot: slot, title: clip.title, age: dt, sign: d, intensity: intensity)
        p.cel = CelFrame(mesh: mesh, act: a, alpha: alpha, intensity: intensity, entrance: 0, accent: accent)
    }
}
