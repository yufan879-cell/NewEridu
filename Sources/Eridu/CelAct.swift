import Foundation

/// Angles in degrees in each joint's local frame. A leg is the *unloaded* leg.
/// The planted foot stays in drawing space except during a ballistic jump.
struct CelAct {
    var body = 0.0, head = 0.0, yaw = 0.0, dip = 0.0, lift = 0.0, travel = 0.0
    var arms = SIMD4<Double>.zero, leg = SIMD2<Double>.zero
    var trail = 0.0, prop = 0.0, lid = 0.0, wink = 0.0, mouth = 0.0, pink = 0.0
    static func sample(_ title: String, _ t: Double, duration: Double) -> Self {
        let x = t / duration
        func step(_ v: Double) -> Double {
            let s = min(1, max(0, v))
            return s * s * (3 - 2 * s)
        }
        func beat(_ at: Double, _ half: Double) -> Double { step(1 - abs((x - at) / half)) }
        func arc(_ at: Double, _ width: Double) -> Double {
            let u = (t - at * duration) / width
            return max(0, 4 * u * (1 - u))
        }
        let bounce = beat(0.24, 0.16)
        let second = beat(0.59, 0.16)
        let hold = step((x - 0.12) / 0.27) * step((0.89 - x) / 0.25)
        let pulse = sin(2 * .pi * (x - 0.14))
        let air = sin(t * 2.65 - 0.6)
        let lag = sin(t * 3.15 - 1.28)
        let swing = sin(2 * .pi * (x - 0.2) * 2.5)
        let nod = beat(0.33, 0.22) + 0.48 * beat(0.63, 0.14)
        let flap = cos(t * 4.8 + 0.27)
        var a = Self()
        a.body = 0.85 * air
        a.dip = -0.006 * air
        a.head = -1.5 * lag
        a.trail = 3.5 * lag
        a.prop = 2.4 * air
        a.lid = beat(0.71, 0.024)
        a.mouth = 0.13 * air
        switch title {
        case "踏步突进":
            let slash = beat(0.35, 0.17) - 0.58 * bounce
            a.body -= 4.0 * slash
            a.head += 3.2 * slash
            a.arms = [3, -6, 4, -4] * slash
            a.prop = 8 * slash
            a.leg = [-3, 5] * slash
            a.travel = -0.046 * slash
            a.trail += 6 * beat(0.46, 0.2)
            a.dip += 0.029 * slash
        case "静坐听风":
            a.dip += 0.014 * nod
            a.head += 5.8 * hold
            a.yaw = 11 * pulse
            a.arms = [-2, 2, 2, -2] * air
            a.prop = 7 * beat(0.55, 0.055) - 4 * beat(0.65, 0.048)
            a.trail = -4.8 * air
            a.mouth += 0.36 * beat(0.44, 0.21)
        case "拂袖答礼":
            a.body += 3.4 * nod
            a.dip += 0.024 * nod
            a.head += 5 * nod
            a.arms = [-4, 7, -7, -5] * hold
            a.prop += 5 * lag
            a.trail += 4 * swing
        case "接花轻跃":
            let flight = arc(0.29, 0.78)
            a.lift = 0.081 * flight
            a.dip += 0.03 * (bounce + second)
            a.body += 3 * pulse
            a.head -= 6 * flight
            a.prop = 12 * pulse
            a.arms = [5, 8, -4, 6] * flight
            a.leg = [6, -9] * flight
            a.trail += 6 * swing
            a.mouth += flight
        case "低身喂鸟":
            a.body -= 4 * nod
            a.dip += 0.023 * nod
            a.head -= 4 * bounce
            a.arms = [4, -9, -3, 4] * nod
            a.prop = 7 * flap + 3 * second
            a.mouth += 0.46 * second
            a.trail += 4 * pulse
        case "金鸡独立":
            a.body += 2.8 * pulse
            a.head -= 5 * pulse
            a.leg = [4, -7] * swing
            a.arms = [3, 4, -6, 5] * hold
            a.prop = -6 * lag
            a.trail += 2 * flap
        case "悬空打坐":
            a.lift = 0.046 + 0.035 * air
            a.head -= 4 * second
            a.arms = [-3, 3, 3, -3] * air
            a.prop = 9 * flap
            a.trail = -5 * lag
            a.leg = [2, -2] * lag
        case "抱拳见礼":
            a.body -= 3 * hold
            a.head -= 6 * nod
            a.dip += 0.036 * nod
            a.arms = [-3, -4, 3, 4] * hold
            a.prop += 8 * swing
            a.lid = beat(0.42, 0.087)
        case "双手守剑":
            a.body += 3.7 * bounce - 2 * second
            a.head -= 5 * hold
            a.arms = [-3, 4, 3, 2] * pulse
            a.prop = -5 * pulse
            a.trail = 7 * lag
            a.leg = [-2, 3] * second
            a.lid = beat(0.49, 0.035)
        case "倚剑小憩":
            a.head += 6 * nod
            a.dip += 0.016 * nod
            a.arms = [2, -3, -2, 3] * air
            a.prop = 1.4 * air
            a.trail = 6 * lag
            a.mouth += 0.74 * beat(0.56, 0.2)
        case "提裙旋舞":
            a.yaw = 18 * pulse
            a.body += 4 * swing
            a.head -= 4 * pulse
            a.arms = [4, 5, -5, -5] * swing
            a.leg = [6, -6] * pulse
            a.trail = 6 * lag
            a.prop = -7 * air
            a.lift = 0.042 * arc(0.36, 0.67)
        case "掩面脸红":
            a.body -= 2.5 * pulse
            a.head -= 6 * nod
            a.pink = hold
            a.dip += 0.016 * nod
            a.arms = [-4, -5, 4, 5] * hold
            a.lid = beat(0.42, 0.13)
            a.trail = 7 * swing
            a.prop -= 4 * lag
        case "举杖指路":
            a.body += 3 * pulse
            a.head -= 6 * hold
            a.yaw = 10 * hold
            a.arms = [4, -4, -6, -8] * nod
            a.prop = -6 * nod
            a.trail = -5 * pulse
            a.mouth += 0.5 * nod
        case "坐读手记":
            a.head -= 5 * pulse
            a.dip += 0.014 * second
            a.prop = 5 * nod
            a.arms = [-3, 5, 2, -6] * nod
            a.leg = [2, 6] * swing
            a.trail = 2.7 * air
        case "举臂舒展":
            a.dip -= 0.021 * hold
            a.body -= 3.8 * pulse
            a.head += 5 * pulse
            a.arms = [5, 6, -5, -6] * hold
            a.trail += 3 * air
            a.mouth += 0.67 * nod
        case "俯身招手":
            a.body -= 3.7 * nod
            a.head += 6 * hold
            a.dip += 0.022 * nod
            a.arms = [3 * nod, 13 * sin(13 * t) * hold, -2 * nod, 2 * hold]
            a.wink = beat(0.57, 0.082)
            a.prop += 4 * swing
            a.mouth = 0.64 * nod
        case "疾步冲刺":
            let step = sin(t * 12)
            a.dip += 0.013 * cos(t * 24)
            a.body -= 2.7 * step
            a.travel = -0.038 * pulse
            a.arms = [6, -7, -6, 6] * step
            a.leg = [-6, 9] * step
            a.trail = 4 * step - 4 * lag
            a.prop = 6 * step
        case "眨眼比耶":
            a.head -= 7 * hold
            a.wink = beat(0.35, 0.13) + beat(0.64, 0.068)
            a.arms = [3, 9, -2, 3] * swing
            a.body += 2.6 * nod
            a.prop += 6 * swing
            a.mouth = 0.68 * hold
            a.pink = 0.67 * hold
        case "抱臂不服":
            a.yaw = -16 * hold
            a.body += 3 * hold
            a.head -= 6 * hold
            a.dip -= 0.012 * bounce
            a.arms = [3, -2, -3, 2] * nod
            a.leg = [2, -5] * swing
            a.trail = 8 * swing
            a.lid = beat(0.31, 0.074)
            a.mouth = -0.5 * hold
        case "跃起欢呼":
            let flight = arc(0.23, 0.78) + 0.68 * arc(0.57, 0.61)
            a.lift = 0.087 * flight
            a.dip += 0.032 * (beat(0.21, 0.067) + beat(0.51, 0.06) + beat(0.8, 0.06))
            a.arms = [7, 4, -7, -4] * flight
            a.leg = [5, -10] * flight
            a.trail = -8 * lag
            a.head -= 5 * swing
            a.mouth = 0.87 * flight
        case "盾后探头":
            a.body -= 5.2 * hold
            a.head -= 6 * swing
            a.prop = 4 * hold
            a.arms = [3, 4, 1, -3] * nod
            a.lid = beat(0.28, 0.029) + beat(0.37, 0.021)
            a.pink = 0.7 * hold
            a.mouth += 0.75 * second
        case "举盾守护":
            a.body += 3 * nod
            a.dip += 0.024 * nod
            a.head -= 4 * hold
            a.prop = -5 * nod
            a.leg = [-3, 4] * nod
            a.arms = [-5, -7, 3, 3] * nod
        case "雀跃小跑":
            let skip = sin(9 * t)
            a.lift = 0.039 * max(0, skip)
            a.body -= 3 * skip
            a.head += 5 * swing
            a.arms = [6, -8, -7, 5] * skip
            a.leg = [6, -9] * skip
            a.prop = -5 * skip
            a.trail = 5 * skip
        case "蜷身打盹":
            a.dip += 0.021 * nod
            a.head += 7 * nod
            a.arms = [2, -3, -2, 3] * nod
            a.prop = 2 * air
            a.trail = 3 * lag
            a.mouth += 0.58 * beat(0.42, 0.16)
        case "捧茶浅尝":
            let sip = arc(0.22, 0.75)
            a.body += 1.8 * nod
            a.head += 4.6 * sip - 1.9 * pulse
            a.arms = [-1.4, 2.6, 1.4, -2.7] * sip
            a.pink = 0.52 * hold
            a.prop = -2.7 * sip
            a.mouth = 0.23 * pulse
            a.trail += 3.8 * lag
        case "提裙行礼":
            a.body += 3.5 * swing
            a.dip += 0.039 * hold
            a.head -= 4.8 * nod
            a.arms = [2.1, -4.9, -1.9, 3.7] * pulse
            a.leg = [1.3, -2.6] * lag
            a.trail += 4.3 * swing
            a.pink = 0.61 * hold
        case "放声唱歌":
            let rhythm = sin(9 * t)
            a.body += 3 * rhythm
            a.dip += 0.009 * rhythm
            a.head -= 6 * pulse
            a.arms = [4, -5, -6, 5] * rhythm
            a.leg = [4, -7] * swing
            a.mouth = 0.6 * sin(16 * t) + 0.32
            a.prop = -4 * rhythm
            a.trail = 6 * swing
        case "抱臂鼓脸":
            a.body -= 3 * hold
            a.head += 6 * hold
            a.yaw = 13 * pulse
            a.pink = 0.87 * hold
            a.dip += 0.015 * nod
            a.arms = [-3, 2, 3, -2] * nod
            a.trail = 7 * swing
            a.mouth = -0.6 * hold
        case "双手比心":
            a.body -= 2 * swing
            a.head += 5.5 * nod
            a.arms = [-4, 2, 4, -2] * nod
            a.wink = beat(0.51, 0.11)
            a.pink = hold
            a.mouth += 0.6 * nod
            a.trail = -5 * swing
        case "纵身应援":
            let flight = arc(0.26, 0.84)
            a.lift = 0.088 * flight
            a.dip += 0.024 * (bounce + beat(0.56, 0.07))
            a.arms = [4, 6, -6, -5] * (flight + 0.35 * swing)
            a.leg = [-5, 8] * flight
            a.trail = 6 * lag
            a.prop = 5 * flap
            a.head += 4 * swing
            a.mouth = 0.52 * sin(14 * t)
        case "落地行礼":
            a.lift = 0.058 * step((0.36 - x) / 0.23)
            a.dip += 0.031 * beat(0.42, 0.12)
            a.body -= 3.6 * nod
            a.head -= 6 * hold
            a.arms = [-5, 7, 5, -7] * hold
            a.trail = 6 * lag
            a.prop = -6 * lag
            a.leg = [3, -4] * pulse
        case "旋身展翼":
            a.yaw = -19 * pulse
            a.lift = 0.043 + 0.029 * air
            a.body += 4 * pulse
            a.head -= 5 * pulse
            a.trail = 10 * lag
            a.prop = -10 * lag
            a.arms = [6, -8, -6, 8] * swing
            a.leg = [-4, 7] * swing
            a.wink = beat(0.62, 0.069)
        case "掩唇偷笑":
            let laugh = sin(t * 13) * hold
            a.dip += 0.009 * laugh
            a.body += 2.7 * hold
            a.head += 6 * hold - 2 * laugh
            a.arms = [-3, 4, 2, 5] * hold
            a.trail = -6 * lag
            a.prop = 6 * lag
            a.pink = 0.72 * hold
        case "暗夜足尖舞":
            a.body -= 4 * swing
            a.head += 6 * swing
            a.yaw = 16 * pulse
            a.dip -= 0.019 * nod
            a.arms = [-4, 6, 4, -6] * swing
            a.trail = -8 * air
            a.prop = 8 * air
            a.leg = [5, -7] * pulse
        case "回眸浅笑":
            a.yaw = 15 * hold
            a.body += 3.3 * hold
            a.head -= 7 * hold
            a.pink = 0.69 * hold
            a.arms = [3, -5, -2, 4] * nod
            a.leg = [3, 4] * swing
            a.trail = 5 * air
            a.prop = -5 * air
            a.mouth += 0.48 * nod
            a.lid = beat(0.33, 0.037)
        case "牵手邀舞":
            a.dip += 0.016 * nod
            a.body += 3.7 * nod
            a.head -= 5.6 * hold
            a.arms = [4, 3, -6, -8] * nod
            a.leg = [3, -5] * swing
            a.trail = 6 * lag
            a.prop = -6 * lag
            a.wink = beat(0.69, 0.077)
            a.mouth += 0.48 * hold
        default: break
        }
        return a
    }
}
