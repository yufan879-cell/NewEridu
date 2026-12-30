import Foundation

/// Each costume's long take uses a fixed camera, a single registration line and
/// eight successive drawings. The exposure times are authored independently of
/// display FPS. Values are a percentage of the performance, not frame numbers.
struct Spotlight {
    let name: String
    let base: Int
    let duration: Double
    let exposure: [Double]
    let peak: Int
    let direction: Double

    init(_ name: String, _ base: Int, _ seconds: Double, _ peak: Int, _ direction: Double, _ hold: [Int]) {
        self.name = name
        self.base = base
        duration = seconds
        self.peak = peak
        self.direction = direction
        exposure = ([0] + hold + [100]).map { Double($0) * 0.01 }
    }
    static let scores: [String: Spotlight] = [
        "刀鞘": Spotlight("霜华归鞘", 4, 3.76, 4, -1, [19, 29, 37, 44, 61, 74, 82]),
        "掌心": Spotlight("花信入袖", 3, 4.18, 5, -1, [16, 29, 40, 54, 65, 75, 84]),
        "青溟": Spotlight("青溟归腕", 0, 4.06, 5, -1, [17, 26, 38, 45, 54, 67, 80]),
        "鬓边": Spotlight("墨落成圆", 2, 3.24, 4, 1, [19, 33, 40, 48, 55, 67, 80]),
        "剑柄": Spotlight("剑穗流光", 1, 3.18, 5, -1, [17, 29, 40, 48, 55, 66, 82]),
        "裙摆": Spotlight("暖霞花步", 6, 3.44, 5, 1, [17, 29, 39, 46, 54, 66, 81]),
        "披风": Spotlight("长夜守望", 1, 4.08, 4, 1, [17, 29, 39, 47, 60, 69, 82]),
        "发饰": Spotlight("晴夜散步", 4, 3.67, 5, -1, [16, 28, 40, 48, 57, 70, 82]),
        "袖口": Spotlight("急停敬礼", 0, 2.78, 6, -1, [18, 27, 35, 42, 54, 64, 78]),
        "指尖": Spotlight("反拍定格", 7, 2.84, 5, 1, [16, 27, 38, 49, 58, 68, 79]),
        "手套": Spotlight("四叶守护", 6, 3.46, 5, -1, [16, 24, 33, 45, 58, 70, 82]),
        "袖边": Spotlight("小帽子敬礼", 0, 3.31, 4, 1, [17, 27, 36, 45, 59, 68, 79]),
        "扩音器": Spotlight("全场回应", 4, 3.13, 3, -1, [16, 27, 36, 51, 60, 73, 82]),
        "铃铛": Spotlight("午后三拍", 3, 3.36, 4, -1, [15, 29, 40, 53, 66, 76, 85]),
        "手心": Spotlight("心跳接力", 1, 3.04, 4, 1, [17, 28, 39, 48, 60, 70, 81]),
        "白翼": Spotlight("白羽初绽", 1, 3.84, 4, 1, [16, 29, 38, 46, 58, 68, 81]),
        "夜翼": Spotlight("月下藏影", 1, 4.02, 5, -1, [17, 28, 37, 51, 61, 70, 82]),
        "羽尖": Spotlight("潮汐圆舞", 2, 3.64, 5, 1, [17, 29, 38, 45, 53, 64, 81]),
    ]
    func position(_ phase: Double) -> Int {
        min(7, max(0, (exposure.lastIndex(where: { $0 <= phase }) ?? 0)))
    }
    func time(_ frame: Int) -> Double {
        let i = max(0, min(7, frame))
        return duration * 0.5 * (exposure[i] + exposure[i + 1])
    }
    func perform(_ detail: String, _ clip: ActingClip, _ t: Double, _ strength: Double, _ p: inout Pose) {
        let i = position(t)
        let age = t * duration
        let alpha = softEdge((min(t, 1 - t) * duration - 0.108) / 0.089)
        guard alpha > 0, let pair = ShowLibrary.pair(detail, 8 + i / 2, title: name) else { return }
        let mesh = i % 2 == 0 ? pair.first : pair.second
        let u = (t - exposure[i]) / (exposure[i + 1] - exposure[i])
        let d = direction
        func beat(_ n: Int, _ w: Double) -> Double {
            softEdge(1 - abs((t - exposure[n]) / w))
        }
        func span(_ start: Int, _ end: Int) -> Double {
            softEdge((t - exposure[start] + 0.06) / 0.12) * softEdge((exposure[end] + 0.06 - t) / 0.12)
        }
        func jump(_ start: Int, _ end: Int, _ height: Double) -> Double {
            let x = min(1, max(0, (t - exposure[start]) / (exposure[end] - exposure[start])))
            return height * 4 * x * (1 - x)
        }
        let lag = sin((t - 0.078) * 4 * Double.pi)
        let motion = sin(age * 3.1)
        let wind = cos((t - 0.075) * 2 * Double.pi)
        let shift = sin(u * Double.pi)
        let strike = sin((u - 0.32) * Double.pi) * shift
        let breathe = sin(age * 3.91)
        var a = CelAct()
        a.body = 0.82 * motion + 0.84 * d * strike + p.lean * 0.6
        a.yaw = d * (2.3 * lag + 2.4 * strike)
        a.dip = -0.004 * breathe + 0.005 * strike
        a.head = 1.7 * lag - 1.34 * d * strike + p.roll * 0.87
        a.arms = [
            0.8 * p.arm + 1.37 * strike, 1.8 * lag + 0.5 * p.wrist, -1.24 * strike + 0.72 * p.otherArm, -1.31 * lag,
        ]
        a.trail = d * (-2.2 * lag - 1.3 * wind + 0.8 * p.hair)
        a.prop = -d * 1.28 * strike
        a.pink = min(0.44, p.blush)
        a.lid = beat(2, 0.021) * (i == 1 || i == 2 ? 1 : 0)
        a.mouth = 0.10 * shift
        var event = peak
        switch detail {
        case "刀鞘":
            a.dip += 0.014 * beat(2, 0.094) + 0.025 * span(5, 6)
            a.arms += SIMD4(1.7, -3, -1.7, 3) * (beat(4, 0.12) - beat(6, 0.1))
            a.head += 2.4 * span(5, 6)
            a.lid = max(a.lid, span(5, 6))
            a.prop += 3.4 * strike
        case "掌心":
            a.head -= 3.6 * span(2, 4) - 2.1 * span(5, 7)
            a.arms.y -= 2.2 * sin(t * 15)
            a.dip += 0.013 * beat(4, 0.07)
            event = 3
        case "青溟":
            a.arms.y -= 3.75 * beat(4, 0.065) - 1.7 * beat(5, 0.1)
            a.dip += 0.013 * beat(4, 0.054)
            a.head -= 3.8 * span(5, 7)
            a.prop += 3.6 * cos(age * 16) * span(1, 4)
            event = 4
        case "鬓边":
            let sweep = sin((t - 0.31) * 11) * span(2, 6)
            a.body += 2.6 * sweep
            a.yaw -= 9.5 * sweep
            a.arms += SIMD4(-1.9, 3.4, 1.8, -3.7) * sweep
            a.prop += 4.3 * sweep
            a.dip -= 0.014 * beat(3, 0.09) - 0.017 * beat(5, 0.075)
            event = 3
        case "剑柄":
            a.yaw += 12 * sin(t * 19.5) * span(2, 6)
            a.trail -= 4.1 * span(3, 5) + 1.6 * lag
            a.prop += 3.3 * strike
            a.head += 2.7 * span(6, 7)
        case "裙摆":
            a.yaw += 13 * strike * span(2, 6)
            a.trail -= 4.2 * span(2, 6)
            a.dip += 0.02 * beat(1, 0.08) + 0.019 * beat(7, 0.084)
            a.lift = jump(3, 5, 0.013)
            a.arms.w += 3.05 * lag
        case "披风":
            a.trail += 4.3 * sin((t - 0.12) * 9) * span(1, 6)
            a.yaw += 11 * span(2, 5)
            a.dip += 0.014 * beat(6, 0.09)
            a.head += 2.5 * beat(6, 0.076)
        case "发饰":
            a.yaw -= 8.3 * span(2, 4)
            a.trail += 4.4 * sin(t * 10) * span(2, 6)
            a.head -= 3.2 * span(4, 7)
            a.arms.w += 4.7 * beat(6, 0.085)
        case "袖口":
            a.lift = jump(2, 3, 0.03) + jump(3, 4, 0.026)
            a.body -= 2.7 * span(1, 4) - 2.1 * beat(4, 0.063)
            a.dip += 0.016 * beat(1, 0.08) + 0.021 * beat(5, 0.076)
            a.trail += 4.3 * beat(4, 0.09) - 3.9 * beat(5, 0.078)
            a.wink = span(7, 8)
        case "指尖":
            let rock = sin((t - 0.1) * Double.pi * 9)
            a.body += 2.3 * rock
            a.dip += 0.009 * rock + 0.016 * beat(6, 0.063)
            a.trail -= 3.5 * cos(t * 24)
            a.lift = jump(5, 6, 0.054)
        case "手套":
            a.dip += 0.019 * beat(3, 0.1) + 0.012 * beat(4, 0.1)
            a.head -= 3.5 * span(4, 6)
            a.arms.w -= 4.35 * sin(t * 41) * span(6, 7)
            a.prop = 0.0
            event = 3
        case "袖边":
            a.lift = jump(2, 3, 0.054)
            a.dip += 0.019 * beat(3, 0.076) + 0.022 * beat(6, 0.1)
            a.head += 3.7 * span(4, 5) - 2.1 * beat(6, 0.1)
            a.trail += 2.1 * lag
        case "扩音器":
            a.body -= 2.0 * span(3, 5)
            a.dip += 0.013 * beat(2, 0.087) + 0.017 * beat(5, 0.076)
            a.trail += 3.6 * sin(t * 17.1)
            a.arms.y += 3.7 * beat(3, 0.09)
            a.lift = jump(6, 7, 0.035)
            a.mouth = 0.35 * span(3, 5)
        case "铃铛":
            a.dip += 0.012 * beat(2, 0.079) + 0.019 * beat(5, 0.088)
            a.head -= 2.45 * span(3, 5)
            a.lift = jump(5, 6, 0.039)
            a.arms += SIMD4(1.8, -3.5, -2.1, 3.1) * span(4, 6)
            a.trail += 3.6 * lag - 1.6 * cos(t * 19.2)
            a.wink = span(6, 7)
        case "手心":
            a.body += 2.55 * sin((t - 0.05) * 21.4)
            a.dip += 0.018 * beat(4, 0.081) + 0.016 * beat(7, 0.069)
            a.wink = span(4, 5)
            a.lift = jump(5, 6, 0.047)
            a.trail -= 2.7 * cos(t * 22)
        case "白翼":
            a.dip += 0.015 * beat(2, 0.078) + 0.019 * beat(5, 0.091)
            a.lift = jump(3, 5, 0.057)
            let flap = 5.1 * sin((t - 0.23) * 10.6)
            a.trail += flap
            a.prop -= flap
            a.arms += SIMD4(2.1, 1.4, -2.1, -1.4) * span(3, 5)
        case "夜翼":
            a.trail -= 3.6 * lag + 1.9 * strike
            a.prop += 3.6 * lag + 1.9 * strike
            a.head -= 3.6 * span(3, 5)
            a.yaw += 6.5 * span(1, 4)
            a.dip += 0.015 * beat(3, 0.136)
        case "羽尖":
            a.dip += 0.014 * beat(1, 0.072) + 0.02 * beat(6, 0.082)
            a.lift = jump(2, 5, 0.023)
            a.yaw += 12.1 * strike * span(2, 5)
            a.trail += 3.5 * lag
            a.prop -= 3.5 * lag
            a.head -= 2.3 * beat(5, 0.093)
        default: break
        }
        let gap = (exposure[i + 1] - exposure[i]) * duration
        ShowLibrary.approach(
            detail, slot: 8, key: i, neighbor: u < 0.5 ? i - 1 : i + 1,
            u: min(u, 1 - u) * gap / min(0.172, gap * 0.5), act: &a)
        let effect = ShowAccent(
            detail: detail, slot: base, title: name, age: (t - exposure[event]) * duration,
            sign: d, intensity: strength)
        p.cel = CelFrame(mesh: mesh, act: a, alpha: alpha, intensity: min(1.12, strength), entrance: 0, accent: effect)
    }
}
