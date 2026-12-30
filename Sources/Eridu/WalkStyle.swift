import Foundation
import simd

/// Stride is the spacing between consecutive footfalls in units of the
/// character's own height. Cadence counts footfalls per second, not frames.
struct WalkStyle {
    let title: String
    let step, cadence, clearance, toeOff, lean, sway, swing, bend, follow: Double
    init(
        _ name: String, _ spacing: Double, _ pace: Double, _ lift: Double, _ push: Double,
        _ pitch: Double, _ roll: Double, _ arms: Double, _ elbow: Double, _ trail: Double
    ) {
        title = name
        step = spacing
        cadence = pace
        clearance = lift
        toeOff = push
        lean = pitch
        sway = roll
        swing = arms
        bend = elbow
        follow = trail
    }
    static let all: [String: WalkStyle] = [
        "刀鞘": .init("听风巡步", 0.222, 1.66, 0.036, 19, 2.3, 1.1, 13, 11, 0.80),
        "掌心": .init("落花缓行", 0.180, 1.43, 0.032, 15, 1.1, 1.6, 11, 17, 1.04),
        "青溟": .init("听鸟云步", 0.232, 1.60, 0.044, 23, 1.9, 1.7, 17, 16, 1.22),
        "鬓边": .init("墨袖徐行", 0.193, 1.51, 0.031, 17, 0.6, 1.2, 14, 17, 0.96),
        "剑柄": .init("剑穗快步", 0.245, 1.99, 0.059, 26, 4.7, 1.9, 21, 29, 1.44),
        "裙摆": .init("提裙小跑", 0.219, 2.16, 0.066, 28, 3.2, 2.3, 18, 31, 1.68),
        "披风": .init("执枪巡行", 0.252, 1.46, 0.043, 22, 1.4, 0.9, 12, 12, 1.03),
        "发饰": .init("晴夜漫步", 0.229, 1.71, 0.036, 19, -0.4, 2.1, 16, 14, 1.26),
        "袖口": .init("蓄力疾行", 0.274, 2.54, 0.082, 31, 9.0, 2.6, 30, 55, 1.67),
        "指尖": .init("反拍蹦步", 0.231, 2.26, 0.074, 29, 4.4, 3.1, 23, 38, 1.78),
        "手套": .init("小盾巡逻", 0.173, 2.11, 0.052, 24, 2.7, 2.2, 22, 19, 1.20),
        "袖边": .init("铃铛蹦步", 0.184, 2.38, 0.069, 25, 3.1, 3.6, 26, 26, 1.73),
        "扩音器": .init("列队踏拍", 0.221, 1.97, 0.062, 26, 3.8, 2.3, 22, 25, 1.44),
        "铃铛": .init("轻铃碎步", 0.205, 2.05, 0.056, 24, 3.5, 2.5, 21, 27, 1.49),
        "手心": .init("应援弹步", 0.214, 2.19, 0.068, 27, 4.3, 2.9, 24, 36, 1.68),
        "白翼": .init("白羽轻步", 0.192, 1.58, 0.042, 22, 0.7, 1.9, 18, 14, 1.42),
        "夜翼": .init("掠影猫步", 0.199, 1.47, 0.030, 16, 1.8, 2.0, 14, 19, 0.90),
        "羽尖": .init("踏浪舞步", 0.212, 1.88, 0.058, 30, 0.3, 2.1, 22, 20, 1.54),
    ]
    func steps(for duration: Double) -> Int { max(3, Int((duration * cadence).rounded(.towardZero))) }
}

struct WalkContact {
    // Contact points are measured on the ground. During support, x is a
    // constant *world* coordinate minus the pelvis's actual displacement.
    let x, rise, pitch: Double
    let planted: Bool
}
struct WalkClock {
    let count: Int
    let index: Int
    let u, spacing, distance, leading, phase, effort, beat: Double
    let style: WalkStyle
    let height: Double
    init(_ gait: WalkStyle, height: Double, count: Int, progress: Double, spacing: Double? = nil) {
        self.style = gait
        self.height = height
        self.count = max(count, 2)
        let phase = min(Double(self.count), max(0, progress))
        self.phase = phase
        let k = min(self.count - 1, Int(phase))
        index = k
        let u = phase - Double(k)
        self.u = u
        let step = spacing ?? gait.step * height
        self.spacing = step
        let last = k == self.count - 1
        let origin = Double(k) - 0.5
        distance = step * (k == 0 ? u * u / 2 : last ? origin + u - u * u / 2 : origin + u)
        effort = softEdge(min(phase, Double(self.count) - phase) / 0.87)
        let wave = sin(.pi * (phase - 0.5))
        leading = wave * effort
        beat = cos(phase * 2 * Double.pi) * effort
    }

    func foot(_ front: Bool) -> WalkContact {
        let k = index
        let first = k == 0
        let last = k == count - 1
        let plant = (k % 2 == 1) == front
        let push = (last ? 0 : style.toeOff) * softEdge((u - 0.74) / 0.26)
        let heel = (first ? 0 : 6.5) * (1 - softEdge(u / 0.163))
        if plant {
            return WalkContact(
                x: spacing * Double(k) - distance, rise: 0, pitch: (push - heel) * Double.pi / 180, planted: true)
        }
        let start = first ? 0 : k - 1
        let end = last ? k : k + 1
        // The outgoing toe remains the pivot during push-off. Rock back onto
        // the heel for the landing, then transfer weight to the new support.
        let across = softEdge((u - 0.073) / 0.865)
        let x = spacing * (Double(start) + Double(end - start) * across) - distance
        let arc = max(0, min(1, (u - 0.06) / 0.90))
        let y = pow(sin(Double.pi * arc), 2) * (1.21 - 0.43 * arc)
        let up = style.clearance * height * y * ((first || last) ? 0.78 : 1.0)
        let fold = first ? softEdge(u / 0.28) * 0.6 : 1
        let toe = style.toeOff * fold * (1 - softEdge((u - 0.16) / 0.56))
        let rock = last ? 0 : 6.5 * softEdge((u - 0.58) / 0.26)
        return WalkContact(x: x, rise: up, pitch: (toe - rock) * Double.pi / 180, planted: false)
    }
}
