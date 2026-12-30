import Foundation

/// A second, additive pass over the original 13 facial channels of ActingClip.
/// All times are local to a single performance. A glance anticipates the hand,
/// the lids catch up, and colour in the cheeks lingers past the gesture.
enum SignatureFace {
    private enum Accent {
        case listen, aim, edge, study, scan, turn, still, bow, smirk, laugh
        case surprise, glow, shy, pout, kind, mist, leftWink, rightWink, yawn, nap
        case rhythm, call, sing, whisper, tease, shade, peek, invite
    }

    private struct Cue {
        let accent: Accent
        let prepare, apex, settle: Double
        let from, to: CGPoint
        let drive: Double

        // Three timing marks from the corresponding body track. Signed eye
        // coordinates and drive are percentages, with positive Y down the page.
        init(
            _ accent: Accent, _ prepare: Double, _ apex: Double, _ settle: Double,
            _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ amount: Double
        ) {
            self.accent = accent
            self.prepare = prepare
            self.apex = apex
            self.settle = settle
            self.from = CGPoint(x: x0 * 0.01, y: y0 * 0.01)
            self.to = CGPoint(x: x1 * 0.01, y: y1 * 0.01)
            self.drive = amount * 0.01
        }
    }

    // Match the performance title and active costume together. The same
    // expression name may have a different intent on another costume.
    private static let cues: [String: [String: Cue]] = [
        "刀鞘": [
            "探耳听风": .init(.listen, 0.28, 0.40, 0.55, -73, 14, 63, -62, 88),
            "沉肩蓄力": .init(.aim, 0.21, 0.33, 0.55, 3, 75, 4, -8, 94),
            "扶柄侧身": .init(.edge, 0.28, 0.52, 0.63, 49, 20, -91, -17, 87),
            "俯身辨声": .init(.listen, 0.32, 0.45, 0.64, 17, -46, 91, 7, 80),
            "收刀礼": .init(.bow, 0.17, 0.45, 0.72, -73, 17, 5, 3, 77),
            "目送飞叶": .init(.scan, 0.28, 0.52, 0.63, -66, -72, 80, 27, 94),
            "转腕试锋": .init(.study, 0.21, 0.33, 0.55, -69, 64, -15, 24, 88),
            "闭目调息": .init(.still, 0.35, 0.46, 0.69, 0, 64, 0, 17, 70),
        ],
        "掌心": [
            "轻抬花枝": .init(.smirk, 0.32, 0.45, 0.64, 38, 68, 10, -6, 88),
            "随花回首": .init(.turn, 0.34, 0.57, 0.74, 66, 0, -20, -28, 87),
            "拂袖见礼": .init(.bow, 0.28, 0.52, 0.63, -24, 23, -15, -5, 95),
            "掌心接花": .init(.glow, 0.21, 0.33, 0.55, 49, -82, -10, 68, 99),
            "耳尖轻抖": .init(.pout, 0.28, 0.40, 0.55, 44, -69, -42, 4, 94),
            "抬眼望雪": .init(.mist, 0.17, 0.45, 0.72, -50, -55, 58, -78, 85),
            "双手收拢": .init(.shy, 0.17, 0.45, 0.72, -11, 5, -90, 42, 93),
            "垂眸听雪": .init(.still, 0.35, 0.46, 0.69, 37, 75, -28, 38, 78),
        ],
        "青溟": [
            "引鸟停肩": .init(.kind, 0.32, 0.45, 0.64, 12, -80, -95, 23, 80),
            "回腕放飞": .init(.scan, 0.28, 0.52, 0.63, -76, 14, 83, -89, 89),
            "循声抬眸": .init(.surprise, 0.20, 0.40, 0.72, -32, 36, 41, -48, 86),
            "沉身调气": .init(.still, 0.35, 0.46, 0.69, 26, 55, 9, 43, 74),
            "抬指轻点": .init(.aim, 0.21, 0.33, 0.55, -12, 54, -7, -9, 79),
            "侧倾听风": .init(.listen, 0.28, 0.40, 0.55, -59, -15, 93, -25, 85),
            "整袖送客": .init(.bow, 0.17, 0.45, 0.72, 53, 35, -11, 3, 88),
            "远望归巢": .init(.scan, 0.34, 0.57, 0.74, -30, 4, 98, -54, 79),
        ],
        "鬓边": [
            "侧首挽发": .init(.kind, 0.17, 0.45, 0.72, -69, -36, 12, 16, 88),
            "回身扬袖": .init(.turn, 0.34, 0.57, 0.74, 83, 15, -43, -70, 93),
            "折腕落笔": .init(.study, 0.21, 0.33, 0.55, 88, 44, -62, 62, 89),
            "掸去墨点": .init(.tease, 0.28, 0.40, 0.55, -43, 47, 73, 41, 90),
            "俯身看字": .init(.study, 0.32, 0.45, 0.64, -89, 34, 53, 67, 94),
            "抬腕收锋": .init(.smirk, 0.28, 0.52, 0.63, -10, 58, 13, -4, 85),
            "双肩舒展": .init(.laugh, 0.32, 0.45, 0.64, 17, -24, 19, -42, 90),
            "凝神听雨": .init(.yawn, 0.35, 0.46, 0.69, 40, 49, -38, 52, 81),
        ],
        "剑柄": [
            "试探剑重": .init(.study, 0.32, 0.45, 0.64, 69, 38, -52, 63, 97),
            "回望剑穗": .init(.turn, 0.20, 0.40, 0.72, -85, 25, 61, -73, 96),
            "俯腰守势": .init(.aim, 0.21, 0.33, 0.55, 45, -17, 1, -41, 94),
            "引剑向前": .init(.edge, 0.17, 0.45, 0.72, -63, 65, -13, -12, 98),
            "撇头避光": .init(.shy, 0.21, 0.33, 0.55, 57, -72, -83, 61, 97),
            "轻跃收步": .init(.leftWink, 0.28, 0.40, 0.55, 87, 28, -31, -18, 98),
            "摆臂振袖": .init(.kind, 0.28, 0.52, 0.63, -52, 43, 9, -5, 90),
            "抱剑小憩": .init(.nap, 0.35, 0.46, 0.69, -55, 48, 16, 77, 81),
        ],
        "裙摆": [
            "提裙问好": .init(.kind, 0.32, 0.45, 0.64, -34, 61, 28, 3, 90),
            "随风侧步": .init(.laugh, 0.34, 0.57, 0.74, 74, 0, -41, -19, 98),
            "低头寻花": .init(.surprise, 0.28, 0.40, 0.55, -74, 50, 40, 57, 91),
            "拢起长发": .init(.tease, 0.17, 0.45, 0.72, 55, -30, -44, -9, 88),
            "踮脚张望": .init(.scan, 0.28, 0.52, 0.63, -94, -32, 94, -39, 98),
            "花间转腕": .init(.rightWink, 0.21, 0.33, 0.55, -86, 9, 45, -50, 94),
            "轻摆双袖": .init(.laugh, 0.35, 0.46, 0.69, -80, 10, 59, -15, 100),
            "含羞别过": .init(.shy, 0.20, 0.40, 0.72, -12, 26, -96, 58, 96),
        ],
        "披风": [
            "按住披风": .init(.bow, 0.32, 0.45, 0.64, -75, 15, 1, -15, 77),
            "回首守望": .init(.turn, 0.17, 0.45, 0.72, 57, 42, -94, -18, 90),
            "俯身叮咛": .init(.mist, 0.34, 0.57, 0.74, 29, -8, -18, 42, 78),
            "迎风站定": .init(.aim, 0.28, 0.52, 0.63, -79, 36, 19, -18, 87),
            "屈膝致意": .init(.bow, 0.21, 0.33, 0.55, 28, 27, 10, -18, 91),
            "微抬手背": .init(.listen, 0.32, 0.45, 0.64, 8, 47, 59, -8, 70),
            "抬头辨星": .init(.glow, 0.35, 0.46, 0.69, -54, -41, 78, -76, 84),
            "轻轻颔首": .init(.still, 0.20, 0.40, 0.72, -28, 9, 4, 37, 74),
        ],
        "发饰": [
            "拨正发针": .init(.kind, 0.32, 0.45, 0.64, 36, -77, 8, -4, 79),
            "袖间掸尘": .init(.tease, 0.21, 0.33, 0.55, 65, 58, 28, -11, 92),
            "抬手遮光": .init(.shade, 0.28, 0.40, 0.55, 6, -62, -28, -27, 81),
            "迎风微倾": .init(.bow, 0.34, 0.57, 0.74, -45, 0, 66, -18, 88),
            "看向身后": .init(.turn, 0.17, 0.45, 0.72, -60, -24, 97, -2, 87),
            "提肩轻笑": .init(.laugh, 0.20, 0.40, 0.72, 21, -45, 38, 2, 92),
            "俯首谢幕": .init(.shy, 0.28, 0.52, 0.63, 8, 18, -63, 59, 89),
            "懒懒伸展": .init(.yawn, 0.35, 0.46, 0.69, 32, -41, -6, 77, 92),
        ],
        "袖口": [
            "急停侧目": .init(.edge, 0.21, 0.33, 0.55, 78, -28, -95, 2, 105),
            "掸袖挑衅": .init(.pout, 0.28, 0.40, 0.55, -74, 14, 85, -28, 98),
            "跨步示范": .init(.smirk, 0.28, 0.52, 0.63, 59, 51, 12, -10, 98),
            "低身蓄势": .init(.aim, 0.32, 0.45, 0.64, 55, 52, 1, -21, 96),
            "挑腕示意": .init(.tease, 0.21, 0.33, 0.55, 82, 33, -4, 6, 103),
            "快速回头": .init(.surprise, 0.28, 0.40, 0.55, -86, -29, 56, -18, 106),
            "尾尖点拍": .init(.leftWink, 0.34, 0.57, 0.74, 74, 55, -15, -14, 97),
            "歪头等你": .init(.listen, 0.20, 0.40, 0.72, -46, 17, 73, -25, 98),
        ],
        "指尖": [
            "数拍起步": .init(.edge, 0.28, 0.40, 0.55, 2, 59, -84, -26, 105),
            "反拍回身": .init(.leftWink, 0.28, 0.40, 0.55, -78, 7, 63, -17, 104),
            "拍掌预备": .init(.glow, 0.21, 0.33, 0.55, 32, 58, 6, -10, 101),
            "轻抖手指": .init(.rightWink, 0.21, 0.33, 0.55, -37, 59, 1, -4, 104),
            "左右摆肩": .init(.rhythm, 0.34, 0.57, 0.74, -86, 2, 92, -5, 108),
            "抢拍前倾": .init(.aim, 0.28, 0.52, 0.63, -54, 27, 8, -21, 105),
            "尾巴绕弯": .init(.shy, 0.32, 0.45, 0.64, 81, 50, -91, 13, 95),
            "收拍定格": .init(.smirk, 0.17, 0.45, 0.72, 62, -41, 4, -9, 96),
        ],
        "手套": [
            "伸手带路": .init(.glow, 0.32, 0.45, 0.64, -35, 28, 25, -54, 104),
            "踮脚找人": .init(.surprise, 0.17, 0.45, 0.72, -93, -18, 60, -19, 106),
            "点头保证": .init(.call, 0.21, 0.33, 0.55, 44, -64, 2, -21, 95),
            "拍拍手套": .init(.rhythm, 0.28, 0.40, 0.55, 77, 59, -14, 15, 103),
            "躲到一边": .init(.mist, 0.34, 0.57, 0.74, -6, 42, -75, 62, 107),
            "探头确认": .init(.peek, 0.28, 0.52, 0.63, -21, 57, -96, -2, 102),
            "护盾准备": .init(.aim, 0.20, 0.40, 0.72, 41, -22, 2, -12, 88),
            "低头歇脚": .init(.nap, 0.35, 0.46, 0.69, -15, 75, 20, 57, 102),
        ],
        "袖边": [
            "左右招手": .init(.laugh, 0.28, 0.40, 0.55, -84, 4, 94, -18, 108),
            "原地点步": .init(.glow, 0.21, 0.33, 0.55, 67, 11, -20, -41, 101),
            "双袖扬起": .init(.surprise, 0.34, 0.57, 0.74, 10, 73, 28, -72, 104),
            "扭身回眸": .init(.smirk, 0.28, 0.52, 0.63, -92, 24, 77, -26, 105),
            "轻摆裙边": .init(.kind, 0.32, 0.45, 0.64, -64, 59, 59, 37, 91),
            "向前探看": .init(.listen, 0.17, 0.45, 0.72, 72, -13, -15, 42, 106),
            "收手窃笑": .init(.tease, 0.20, 0.40, 0.72, 64, 47, -45, 10, 99),
            "睡意点头": .init(.yawn, 0.35, 0.46, 0.69, -10, 57, 12, 75, 106),
        ],
        "扩音器": [
            "抬起话筒": .init(.call, 0.32, 0.45, 0.64, -60, 45, 54, 3, 94),
            "耳机监听": .init(.listen, 0.17, 0.45, 0.72, -81, 12, 91, -23, 100),
            "点头打拍": .init(.rhythm, 0.21, 0.33, 0.55, -75, 19, 38, -34, 102),
            "侧身应援": .init(.glow, 0.28, 0.40, 0.55, -82, -9, 68, -21, 102),
            "前倾喊话": .init(.call, 0.21, 0.33, 0.55, 62, 3, -44, -16, 110),
            "两拍摇摆": .init(.rightWink, 0.28, 0.52, 0.63, 83, -17, -83, -11, 104),
            "拽好背带": .init(.study, 0.20, 0.40, 0.72, -58, 63, 40, 50, 91),
            "谢谢观众": .init(.shy, 0.34, 0.57, 0.74, 57, -3, -60, 42, 104),
        ],
        "铃铛": [
            "摇铃问好": .init(.kind, 0.19, 0.38, 0.68, -33, -12, 23, -6, 98),
            "扶正猫耳": .init(.listen, 0.21, 0.36, 0.62, 74, -44, -70, -8, 96),
            "托盘奉茶": .init(.kind, 0.25, 0.44, 0.64, -64, 56, 12, -13, 101),
            "轻提裙摆": .init(.rightWink, 0.26, 0.51, 0.67, 36, 61, -47, 36, 103),
            "招手续杯": .init(.glow, 0.18, 0.38, 0.71, 48, -28, 24, 22, 104),
            "捧杯暖手": .init(.shy, 0.32, 0.46, 0.66, -13, 78, 35, 59, 91),
            "侧步点单": .init(.study, 0.24, 0.37, 0.69, 71, 63, -36, 20, 102),
            "谢幕鞠躬": .init(.bow, 0.33, 0.52, 0.76, -18, 39, 16, 7, 106),
        ],
        "手心": [
            "伸手问好": .init(.kind, 0.32, 0.45, 0.64, 59, -18, 6, -4, 94),
            "空中击拍": .init(.leftWink, 0.21, 0.33, 0.55, -74, -36, 27, -13, 110),
            "顺拍踏步": .init(.rhythm, 0.28, 0.40, 0.55, 84, 25, -66, -4, 98),
            "跟随节奏": .init(.sing, 0.34, 0.57, 0.74, -35, -11, 33, -4, 106),
            "撩起马尾": .init(.surprise, 0.28, 0.52, 0.63, 78, -29, 30, 14, 80),
            "掌心向上": .init(.pout, 0.17, 0.45, 0.72, 11, 58, 81, -18, 100),
            "转身抛笑": .init(.smirk, 0.21, 0.33, 0.55, -75, 21, 94, -3, 108),
            "收工鞠躬": .init(.bow, 0.20, 0.40, 0.72, 23, -24, 16, 4, 96),
        ],
        "白翼": [
            "抬手邀舞": .init(.invite, 0.32, 0.45, 0.64, 57, 50, 2, -5, 93),
            "双翼初展": .init(.glow, 0.17, 0.45, 0.72, -75, 2, 42, -86, 92),
            "单翼试风": .init(.scan, 0.20, 0.40, 0.72, 72, -27, -72, -57, 98),
            "偏首相望": .init(.turn, 0.34, 0.57, 0.74, -86, 15, 29, 6, 91),
            "俯身答礼": .init(.bow, 0.21, 0.33, 0.55, 40, -13, 7, 20, 87),
            "振翅回旋": .init(.leftWink, 0.28, 0.40, 0.55, -81, -22, 42, -3, 95),
            "迎光仰首": .init(.glow, 0.28, 0.52, 0.63, 36, 4, -35, -88, 104),
            "抱翼安眠": .init(.still, 0.35, 0.46, 0.69, 18, 55, 2, 69, 73),
        ],
        "夜翼": [
            "暮色屈膝": .init(.bow, 0.17, 0.45, 0.72, -41, -23, -62, 31, 83),
            "隐翼窥探": .init(.peek, 0.32, 0.45, 0.64, 17, 27, -94, -22, 97),
            "翼尖掠过": .init(.edge, 0.34, 0.57, 0.74, 84, -19, -63, -10, 98),
            "示意靠近": .init(.whisper, 0.21, 0.33, 0.55, -81, 14, 3, -5, 92),
            "暗夜回首": .init(.smirk, 0.28, 0.52, 0.63, -72, -5, 87, -21, 100),
            "耳边轻语": .init(.listen, 0.20, 0.40, 0.72, 31, 45, 81, 23, 88),
            "双翼合拢": .init(.shade, 0.28, 0.40, 0.55, -68, 24, -21, 66, 85),
            "月下凝望": .init(.mist, 0.35, 0.46, 0.69, -43, -61, 46, -80, 91),
        ],
        "羽尖": [
            "舞前行礼": .init(.bow, 0.32, 0.45, 0.64, 18, -6, 23, 5, 84),
            "交替摆臂": .init(.rhythm, 0.28, 0.40, 0.55, -84, 17, 83, -7, 99),
            "翼尾轻旋": .init(.glow, 0.34, 0.57, 0.74, 58, 14, -81, -9, 103),
            "海风拂面": .init(.shade, 0.17, 0.45, 0.72, -57, -22, 45, -25, 91),
            "侧步点水": .init(.shy, 0.21, 0.33, 0.55, -45, 67, -18, 16, 92),
            "舞伴邀请": .init(.rightWink, 0.28, 0.52, 0.63, -4, 61, -31, -12, 99),
            "仰头听潮": .init(.mist, 0.35, 0.46, 0.69, 79, -12, -30, -72, 96),
            "落幕回望": .init(.turn, 0.20, 0.40, 0.72, 91, 21, -55, -13, 93),
        ],
    ]

    static func apply(_ title: String, detail: String, phase t: Double, strength: Double, to p: inout Pose) {
        guard t > 0, t < 1, strength > 0, strength.isFinite, let c = cues[detail]?[title] else { return }
        func unit(_ x: Double) -> Double { max(0, min(1, x)) }
        func limit(_ x: Double) -> Double { max(-1, min(1, x)) }
        func ease(_ x: Double) -> Double {
            let k = unit(x)
            return k * k * (3 - 2 * k)
        }
        func beat(_ at: Double, _ attack: Double, _ decay: Double) -> Double {
            ease(1 + (t - at) / attack) * ease(1 - (t - at) / decay)
        }
        func blend(_ x: Double, _ y: Double, _ amount: Double) -> Double { x + (y - x) * amount }

        let power = min(1.4, strength)
        let env = ease(t / min(0.20, c.prepare)) * ease((1 - t) / 0.20)
        let work = env * power * c.drive
        let opacity = env * min(1, power)
        let side = c.from.x < 0 ? -1.0 : 1.0
        let lift = beat(c.prepare, 0.14, 0.15)
        let crest = beat(c.apex, 0.19, 0.23)
        let hold = ease((t - c.prepare + 0.045) / 0.15) * ease((c.settle + 0.17 - t) / 0.20)
        let release = beat(c.settle, 0.11, 0.16)
        let linger = beat(c.settle + 0.09, 0.21, 0.16)
        // Keep a full closing stroke and a slower opening even when the
        // preparation and apex are only a few frames apart.
        let flutterPeak = c.prepare - 0.04
        let flutter = ease((t - flutterPeak + 0.066) / 0.060)
                    * ease((flutterPeak + 0.108 - t) / 0.096)
        let exhale = beat(c.apex + 0.065, 0.14, 0.27)
        let accent = c.accent
        let single = detail == "手套" || detail == "袖边"
        let night = detail == "夜翼"
        let wave = detail == "羽尖"

        // Preserve the original focus at the main knot. Only the anticipation
        // and the follow-through explicitly look away from that point.
        let lead = ease(t / 0.11) * ease((c.apex - t) / max(0.10, c.apex - c.prepare + 0.04))
        let follow = ease((t - c.apex + 0.022) / max(0.09, c.settle - c.apex)) * ease((0.90 - t) / 0.155)
        let eyePower = min(1, power * c.drive)
        var x = blend(p.gaze.x, c.from.x, lead * eyePower)
        var y = blend(p.gaze.y, c.from.y, lead * eyePower)
        x = blend(x, c.to.x, follow * eyePower)
        y = blend(y, c.to.y, follow * eyePower)
        // Use the existing shader's lip and lid profiles. The calibrated
        // channels stay in control of the feeling, gaze direction and timing.
        var profile = "微笑"
        var emphasis = 0.89
        var lids = 0.0, slant = 0.0, arch = 0.0, asymmetry = 0.0
        var smile = 0.0, corner = 0.0, jaw = 0.0, aperture = 0.0
        var flush = 0.0, glint = 0.0, water = 0.0
        var left = p.leftLid, right = p.rightLid
        var dx = 0.0, dy = 0.0

        switch accent {
        case .listen:
            profile = "问号脸"
            slant = 0.13 * side * hold
            asymmetry = 0.31 * side * (lift + 0.74 * release)
            aperture = 0.44 * crest
            lids = 0.33 * flutter - 0.08 * hold
            dy = -0.15 * lift + 0.15 * release
            jaw = 0.15 * release
            glint = 0.28 * hold
        case .aim:
            profile = "生气"
            arch = 0.28 * hold + 0.16 * lift
            lids = 0.15 * lift + 0.12 * release - 0.12 * crest
            aperture = 0.33 * crest
            smile = -0.19 * hold + 0.22 * linger
            dy = -0.31 * hold
            glint = 0.40 * crest
        case .edge:
            profile = "得意"
            slant = -0.16 * side * hold
            arch = 0.19 * hold
            asymmetry = 0.32 * side * (lift - release)
            lids = 0.16 * lift - 0.07 * hold
            corner = -0.28 * crest
            dy = -0.12 * hold
            smile = night ? -0.20 * crest : 0.18 * release
            glint = 0.29 * release
        case .study:
            profile = "无语"
            // Read across a line in two fixations, then check its end.
            dx = 0.18 * side * (lift - 1.45 * crest)
            dy = 0.43 * hold
            lids = 0.05 + 0.09 * release
            arch = 0.23 * hold
            asymmetry = 0.28 * side * lift
            jaw = 0.095 * exhale
            corner = 0.29 * side * release
        case .scan:
            profile = "微笑"
            aperture = 0.29 * hold
            dy = -0.24 * crest
            lids = 0.21 * flutter + 0.09 * release
            arch = -0.16 * crest
            glint = 0.28 * lift + 0.34 * release
            smile = 0.21 * exhale
            jaw = 0.12 * linger
        case .turn:
            profile = "得意"
            lids = 0.68 * flutter - 0.07 * hold + 0.05 * linger
            slant = -0.15 * side * release
            corner = -side * 0.34 * exhale
            smile = 0.08 + 0.19 * release
            aperture = 0.25 * crest
            glint = 0.42 * crest
            flush = 0.19 * release
        case .still:
            profile = "打瞌睡"
            // Keep the long closed beat. Release the leading eyelid first.
            arch = -0.12 * exhale
            slant = 0.08 * side * linger
            lids = -0.26 * lift - 0.21 * linger
            smile = 0.17 * exhale
            jaw = (detail == "白翼" ? 0.22 : 0.10) * release
            flush = 0.12 * exhale
        case .bow:
            profile = "微笑"
            lids = (night ? 0.56 : 0.43) * crest - 0.13 * release
            slant = 0.07 * side * exhale
            dy = 0.38 * hold
            arch = -0.16 * release
            smile = 0.18 * crest + 0.10 * release
            glint = 0.39 * linger
            flush = 0.19 * exhale
        case .smirk:
            profile = "得意"
            lids = -0.10 * lift + 0.13 * release
            asymmetry = side * 0.33 * hold
            corner = 0.29 * hold
            smile = 0.16 * exhale
            jaw = 0.135 * release
            glint = 0.27 * lift
            dy = -0.19 * crest
        case .laugh:
            profile = "大笑"
            emphasis = 0.96
            // Two separate breaths, with a smaller second opening.
            lids = -0.25 * lift + 0.25 * crest - 0.18 * linger
            arch = -0.24 * hold
            smile = 0.17 + 0.42 * crest
            jaw = 0.13 + 0.48 * crest + 0.24 * linger
            flush = 0.34 * exhale
        case .surprise:
            // Lift the eyelids instead of replacing the painted pupils.
            profile = "问号脸"
            lids = 0.24 * flutter
            arch = -0.41 * crest
            aperture = 0.51 * crest
            jaw = 0.37 * lift + 0.54 * crest
            glint = 0.24 * hold
            smile = 0.25 * release
            dy = title == "低头寻花" ? 0.86 * hold : -0.12 * lift
        case .glow:
            profile = "开心"
            aperture = 0.31 * (lift + 0.86 * release)
            arch = -0.13 * hold
            lids = 0.14 * lift + 0.21 * linger
            glint = 0.29 * hold
            jaw = (single ? 0.38 : 0.23) * exhale
            flush = 0.21 * exhale
            smile = 0.17 * release
            dy = (wave ? -0.11 : -0.24) * crest
        case .shy:
            profile = "害羞"
            lids = 0.58 * flutter + 0.13 * hold + 0.28 * linger
            arch = -0.24 * crest
            slant = 0.07 * side * lift
            corner = -0.29 * side * release
            smile = 0.17 * release - 0.13 * lift
            dy = 0.22 * crest
            flush = 0.18 * exhale
            glint = 0.17 * linger
        case .pout:
            profile = "傲娇"
            lids = 0.14 * crest + 0.35 * flutter
            slant = 0.12 * side * release
            asymmetry = -side * 0.29 * lift
            corner = 0.34 * hold
            smile = -0.23 * hold + 0.25 * linger
            dx = 0.21 * release
            flush = 0.19 * hold
        case .kind:
            profile = "微笑"
            lids = -0.16 * lift + 0.19 * exhale
            arch = -0.13 * crest
            smile = 0.13 * hold + 0.09 * release
            corner = -0.17 * side * exhale
            flush = 0.16 * exhale
            jaw = 0.18 * crest
            glint = 0.31 * release
        case .mist:
            let hurt = detail == "手套"
            profile = hurt ? "委屈" : "微笑"
            lids = 0.29 * flutter - 0.11 * crest + 0.19 * linger
            arch = -0.19 * exhale
            glint = 0.33 * hold
            water = (hurt ? 0.86 : 0.55) * exhale
            smile = (hurt ? -0.29 : 0.13) * release
            dy = (wave || night || detail == "掌心" ? -0.48 : 0.25) * hold
            jaw = detail == "披风" ? 0.25 * crest + 0.13 * linger : 0.12 * crest
        case .leftWink, .rightWink:
            profile = "坏笑"
            let wink = ease((t - c.prepare + 0.11) / 0.14) * ease((c.settle + 0.16 - t) / 0.17)
            let lead = accent == .leftWink ? 1.0 : -1.0
            // Shape the existing wink into a real close, hold, and release.
            if lead > 0 {
                left = blend(left, wink, opacity)
            } else {
                right = blend(right, wink, opacity)
            }
            aperture = 0.17 * lift
            asymmetry = 0.18 * lead * release
            corner = lead * 0.30 * hold
            smile = 0.15 * crest
            jaw = (wave ? 0.22 : 0.30) * exhale
            glint = 0.33 * hold
        case .yawn:
            profile = "困倦"
            lids = 0.43 * exhale - 0.13 * linger
            arch = -0.18 * hold
            jaw = 0.76 * exhale
            water = 0.41 * release
            dy = 0.25 * lift
        case .nap:
            profile = "打瞌睡"
            lids = 0.15 * hold - 0.49 * beat(c.settle, 0.087, 0.13)
            arch = -0.12 * exhale
            smile = 0.12 * crest
            jaw = 0.28 * exhale
            flush = 0.12 * release
        case .rhythm, .sing, .call:
            let sing = accent == .sing
            let call = accent == .call
            let third = beat(c.settle + 0.022, 0.07, 0.127)
            profile = sing ? "大笑" : "开心"
            let rhythm = lift + 0.82 * crest + 0.67 * third
            lids = sing ? -0.24 * lift - 0.12 * third : 0.20 * rhythm - 0.12 * crest
            arch = -0.23 * crest
            corner = side * 0.21 * (lift - third)
            jaw = (call ? 0.86 : sing ? 0.65 : 0.32) * rhythm
            // The glove clap begins in concentration before she beams.
            smile = title == "拍拍手套" ? 0.99 * hold : 0.20 * rhythm
            glint = 0.36 * release
            flush = 0.22 * exhale
        case .whisper:
            profile = "得意"
            lids = 0.12 * hold + 0.17 * linger
            slant = -0.08 * crest
            corner = -0.41 * hold
            dy = -0.15 * crest
            jaw = 0.26 * lift + 0.18 * beat(c.apex + 0.047, 0.061, 0.085) + 0.23 * release
            smile = 0.27 * linger
            flush = 0.24 * exhale
        case .tease:
            profile = "得意"
            lids = 0.38 * flutter + 0.10 * release
            slant = 0.16 * side * hold
            asymmetry = 0.34 * side * crest
            corner = 0.39 * side * hold
            jaw = single ? 0 : 0.13 * release
            smile = 0.24 * exhale
            glint = 0.31 * lift
        case .shade:
            profile = night ? "无语" : "微笑"
            lids = (wave ? 0.65 : 0.26) * crest - 0.22 * release
            arch = 0.16 * hold
            dy = -0.13 * lift
            jaw = wave ? 0.17 * exhale : 0
            smile = night ? -0.17 * crest : 0.19 * linger
            flush = 0.11 * release
        case .peek:
            profile = "偷看"
            lids = 0.44 * lift - 0.10 * crest + 0.14 * linger
            slant = single ? 0 : 0.31 * release
            asymmetry = 0.36 * lift
            smile = 0.26 * release
            glint = 0.39 * crest
            aperture = 0.22 * hold
        case .invite:
            profile = "微笑"
            // White-wing invitation. The eyes meet the hand first. Then
            // look up, catch the other person's gaze and let the smile bloom.
            lids = 0.14 * lift - 0.20 * crest + 0.11 * linger
            dy = -0.17 * crest
            arch = -0.22 * hold
            corner = -0.22 * release
            smile = 0.19 * exhale
            jaw = 0.20 * crest + 0.12 * linger
            glint = 0.42 * hold
            flush = 0.21 * release
        }

        // Keep small changes legible even on narrow eyes. These accents
        // correspond to a specific prop, gesture or spoken beat in the clip.
        switch title {
        case "探耳听风":
            dy -= 0.24 * hold
            aperture += 0.18 * lift
        case "收刀礼":
            lids += 0.23 * exhale
        case "转腕试锋":
            smile += 0.29 * release
            slant -= 0.18 * hold
        case "随花回首":
            jaw = 0.19 * exhale
        case "抬眼望雪":
            profile = "开心"
            glint += 0.42 * linger
        case "引鸟停肩":
            slant += 0.18 * hold
            jaw += 0.16 * lift
        case "回腕放飞":
            lids += 0.24 * lift - 0.21 * hold
            dy -= 0.32 * release
        case "掸去墨点":
            lids += 0.30 * exhale
            slant -= 0.25 * exhale
        case "俯身看字":
            dy += 0.23 * release
            lids += 0.17 * hold
        case "引剑向前":
            dx -= 0.32 * hold
            corner -= 0.19 * release
        case "摆臂振袖":
            lids += 0.34 * exhale
            jaw += 0.17 * exhale
        case "随风侧步":
            lids += 0.20 * hold
            jaw *= 0.54
        case "踮脚张望":
            jaw = 0.25 * exhale
            glint += 0.29 * crest
        case "俯身叮咛":
            lids -= 0.16 * hold
            arch -= 0.17 * lift
        case "微抬手背":
            corner += 0.28 * crest
            slant += 0.15 * lift
        case "提肩轻笑":
            lids += 0.43 * exhale
            smile += 0.33 * hold
        case "袖间掸尘":
            corner += 0.34 * lift
            dx -= 0.38 * hold
        case "挑腕示意", "左右摆肩":
            lids += 0.24 * hold
            slant += 0.28 * hold
        case "尾巴绕弯":
            dx += 0.69 * exhale
            smile -= 0.31 * crest
        case "拍拍手套":
            lids += 0.75 * crest
            flush += 0.34 * hold
        case "探头确认":
            lids += 0.31 * lift
            aperture += 0.24 * release
        case "收手窃笑":
            lids += 0.56 * exhale
            flush += 0.41 * hold
        case "抬起话筒":
            profile = "问号脸"
            smile -= 0.15 * hold
        case "谢谢观众":
            lids += 0.51 * exhale
            dy += 0.17 * hold
        case "掌心向上":
            slant -= 0.18 * hold
            dx -= 0.28 * release
        case "伸手问好":
            aperture += 0.30 * crest
            jaw += 0.21 * crest
        case "双翼初展":
            profile = "微笑"
            jaw *= 0.35
            dy -= 0.12 * hold
        case "偏首相望":
            lids += 0.18 * hold
            slant += 0.19 * hold
            corner += 0.26 * exhale
        case "俯身答礼":
            lids += 0.32 * exhale
        case "迎光仰首":
            jaw += 0.37 * exhale
            flush += 0.24 * release
        case "隐翼窥探":
            lids += 0.27 * hold
            slant += 0.22 * hold
        case "暗夜回首":
            profile = "坏笑"
            jaw += 0.19 * exhale
            corner += 0.26 * exhale
        case "月下凝望":
            profile = "开心"
            dx -= 0.29 * crest
            water += 0.18 * release
        case "交替摆臂":
            lids -= 0.25 * lift + 0.34 * release
            jaw += 0.30 * hold
        case "海风拂面":
            lids += 0.37 * exhale
        case "仰头听潮":
            profile = "开心"
            jaw = 0.24 * hold
            glint += 0.35 * release
        case "落幕回望":
            profile = "害羞"
            flush += 0.35 * linger
            smile += 0.18 * exhale
        default: break
        }

        // No changes to rotation, neck, skeleton, playback time or body pose.
        p.expression = (expressions.firstIndex(of: profile) ?? -1) + 1
        p.expressionPhase = t
        p.expressionWeight = opacity * min(1, emphasis * (0.91 + 0.12 * c.drive) + 0.04 * hold)
        p.blink *= 1 - opacity
        p.gaze.x = limit(x + dx * work)
        p.gaze.y = limit(y + dy * work)
        // Blend the remaining ambient blink with the authored lids. Adding
        // the shared part before saturation avoids a half-open flash on a
        // transition from a resting blink to a wink or a held sleeping pose.
        let bridge = p.blink * ease(opacity / 0.28)
        p.leftLid = unit(left + (lids + slant) * work + bridge)
        p.rightLid = unit(right + (lids - slant) * work + bridge)
        p.leftBrow = min(1.36, max(-1.36, p.leftBrow + (arch + asymmetry) * work))
        p.rightBrow = min(1.36, max(-1.36, p.rightBrow + (arch - asymmetry) * work))
        p.smile = min(1.22, max(-1.16, p.smile + smile * work))
        p.smirk = min(1.25, max(-1.25, p.smirk + corner * work))
        p.widen = min(1.38, max(0, p.widen + aperture * work))
        p.speech = ExpressionAct.jawOpening(p.speech, unit(jaw * work))
        p.blush = min(1.34, p.blush + flush * work)
        p.gleam = unit(p.gleam + glint * work)
        p.tears = unit(p.tears + water * work)
    }
}
