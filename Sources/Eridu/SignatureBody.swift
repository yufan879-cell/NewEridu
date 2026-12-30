import Foundation

/// The stage file supplies the drawing's five local poses. These tracks give
/// the performer a reason to move between them: plant, transfer, reach, release.
/// Time is measured in hundredths of one performance, independent of frame rate.
enum SignatureBody {
    private struct Figure {
        var x = 0.0, bend = 0.0, step = 0.0, twist = 0.0
        var tilt = 0.0, chin = 0.0, arm = 0.0, other = 0.0, wrist = 0.0
        var breath = 0.0, lift = 0.0, flick = 0.0, bank = 0.0
        var wind = 0.0, trim = 0.0, trail = 0.0

        /// Screen-space displacement, knee flexion, free leg and ribcage turn.
        mutating func weight(_ shift: Double, _ depth: Double = 0, _ stride: Double = 0, _ turn: Double = 0) {
            x = shift
            bend = depth
            step = stride
            twist = turn
        }
        mutating func head(_ roll: Double, _ nod: Double) {
            tilt = roll
            chin = nod
        }
        mutating func hands(_ lead: Double, _ opposite: Double, _ palm: Double = 0) {
            arm = lead
            other = opposite
            wrist = palm
        }
    }

    private static func ease(_ x: Double) -> Double {
        let u = max(0, min(1, x))
        return u * u * (3 - 2 * u)
    }

    /// Limit excursions progressively. Preserve small motions exactly, and
    /// avoid hard plateaus where the original keys already approach a limit.
    private static func bound(_ x: Double, _ limit: Double) -> Double {
        let edge = 0.74 * limit
        let spare = limit - edge
        if abs(x) <= edge { return x }
        return copysign(edge + spare * tanh((abs(x) - edge) / spare), x)
    }

    static func apply(_ title: String, detail: String, phase: Double, scale: Double, to p: inout Pose) {
        guard phase > 0, phase < 1, scale.isFinite, scale > 0 else { return }
        let clock = Score(t: 100 * phase)
        guard let m = clock.read(detail, title) else { return }
        let delay: Double
        switch detail {
        case "刀鞘", "袖口", "指尖", "手套", "扩音器": delay = 0.043
        case "披风", "鬓边", "裙摆", "白翼", "夜翼", "羽尖": delay = 0.061
        default: delay = 0.052
        }
        // Resample the actual track, not a frame-to-frame numerical derivative.
        // This keeps a heavy cape in the same place after a pause or at 8 fps.
        let back = Score(t: max(0, 100 * (phase - delay) / (1 - delay)))
        let old = back.read(detail, title) ?? Figure()
        let a = min(1.35, scale)
        let window = ease(phase / 0.14) * ease((1 - phase) / 0.16)
        let coverage = min(a, 1) * window
        p.gestureWeight = max(p.gestureWeight, coverage)
        func layer(_ source: Double, _ motion: Double, _ cap: Double, keep: Double = 0.48) -> Double {
            let residual = source * (1 - (1 - keep) * window)
            return bound(residual + motion * a, cap)
        }

        let shift = m.x - old.x
        let wristLag = m.arm - old.arm
        let turn = m.twist - old.twist
        let weight = m.bend - old.bend
        let bounce = 0.38 * weight + 16 * (old.lift - m.lift)
        let stream = old.wind - 0.62 * shift - 0.32 * turn
        let hold = 0.72 * m.bend + 0.28 * old.bend
        // The shoulders move first, the pelvis turns in opposition and the
        // free foot catches the weight. Keep the supporting heel planted.
        p.lean = layer(p.lean, m.x, 1.68)
        p.spine = layer(p.spine, 0.53 * m.x + 0.52 * m.twist - 0.22 * shift, 1.04)
        p.hipRoll = layer(p.hipRoll, -0.61 * old.x + 0.41 * m.step - 0.44 * old.twist, 1.43)
        p.knee = layer(p.knee, 0.68 * m.step - 0.48 * old.x + 0.27 * m.twist, 1.49)
        p.walk = layer(p.walk, m.step, 1.66)
        p.hop += min(0.034, m.lift * min(1.08, a))
        let contact = 1 - ease(m.lift / 0.012)
        p.seat = max(0, layer(p.seat, hold, 1.87)) * contact
        p.breath = layer(p.breath, m.breath + 0.18 * window - 0.28 * hold, 1.74, keep: 0.72)
        p.roll = layer(p.roll, m.tilt - 0.17 * shift, 1.71)
        p.nod = layer(p.nod, m.chin + 0.26 * weight, 1.89)
        p.arm = layer(p.arm, m.arm, 1.75)
        p.otherArm = layer(p.otherArm, 0.8 * m.other + 0.2 * old.other, 1.53)
        p.wrist = layer(p.wrist, 0.77 * m.wrist + 0.23 * old.wrist - 0.19 * wristLag, 1.44)
        p.hair = layer(p.hair, stream + 0.17 * bounce - 0.19 * old.tilt, 1.24, keep: 0.59)
        p.ornament = layer(p.ornament, old.trim + 0.49 * stream - 0.34 * wristLag, 1.29)
        p.trail = layer(p.trail, old.trail + 0.53 * stream - 0.22 * old.step, 1.38)
        p.fringe = layer(p.fringe, 0.58 * (old.tilt - m.tilt) + 0.36 * stream, 1.17)
        p.ears = layer(p.ears, m.flick + 0.24 * bounce - 0.13 * m.tilt, 1.45)
        p.wingBalance = layer(p.wingBalance, 0.77 * m.bank + 0.23 * old.bank, 1.3)
    }

    private struct Score {
        let t: Double
        func hold(_ start: Double, _ peak: Double, _ release: Double, _ end: Double) -> Double {
            ease((t - start) / (peak - start)) * ease((end - t) / (end - release))
        }
        func hit(_ start: Double, _ peak: Double, _ end: Double) -> Double {
            hold(start, peak, peak, end)
        }
        func arc(_ start: Double, _ end: Double) -> Double {
            let u = min(1, max(0, (t - start) / (end - start)))
            return 4 * u * (1 - u)
        }
        func wave(_ start: Double, _ end: Double, _ count: Double, _ offset: Double = 0) -> Double {
            let u = (t - start) / (end - start)
            return sin(2 * .pi * (count * u + offset)) * ease(u * 5) * ease((1 - u) * 5)
        }
        var prep: Double { hit(0, 14, 29) }
        var release: Double { hit(69, 84, 100) }

        func read(_ detail: String, _ title: String) -> Figure? {
            switch detail {
            case "刀鞘": return scabbard(title)
            case "掌心": return snow(title)
            case "青溟": return bird(title)
            case "鬓边": return brush(title)
            case "剑柄": return sword(title)
            case "裙摆": return petal(title)
            case "披风": return cape(title)
            case "发饰": return pin(title)
            case "袖口": return cuff(title)
            case "指尖": return beat(title)
            case "手套": return glove(title)
            case "袖边": return sleeves(title)
            case "扩音器": return microphone(title)
            case "铃铛": return teatime(title)
            case "手心": return highFive(title)
            case "白翼": return white(title)
            case "夜翼": return night(title)
            case "羽尖": return tide(title)
            default: return nil
            }
        }

        // 星见雅 keeps her feet close. Ear or wrist leads before the shoulders turn.
        func scabbard(_ title: String) -> Figure? {
            var f = Figure()
            switch title {
            case "探耳听风":
                let listen = hold(9, 24, 49, 71)
                let check = hit(46, 67, 93)
                f.weight(-0.87 * listen + 0.57 * check, 0.4 * listen)
                f.head(-1.18 * listen + 0.88 * check, 0.48 * listen - 0.39 * check)
                f.hands(-0.46 * listen, 0.47 * check)
                f.flick = 1.57 * hit(2, 14, 29) - hit(18, 29, 46) + 1.26 * hit(43, 54, 71)
                f.wind = 0.54 * check
            case "沉肩蓄力":
                let crouch = hold(9, 29, 58, 75)
                let thrust = hit(53, 69, 87)
                f.weight(
                    0.42 * prep - crouch - 0.45 * thrust, 1.35 * crouch + 0.47 * release, -0.69 * crouch, -0.8 * thrust)
                f.head(-0.43 * crouch, 0.78 * crouch - 0.91 * thrust)
                f.hands(-0.77 * crouch + 1.16 * thrust, 0.73 * crouch - thrust, -0.94 * crouch)
                f.breath = 0.9 * crouch - thrust
                f.flick = -0.86 * crouch + thrust
            case "扶柄侧身":
                let grip = hold(5, 24, 66, 88)
                let pivot = hold(22, 44, 62, 91)
                f.weight(1.05 * pivot - 0.5 * prep, 0.46 * grip, 0.84 * pivot, 1.05 * pivot)
                f.hands(1.06 * grip, -0.71 * pivot + 0.48 * release, 0.95 * grip - hit(19, 29, 41))
                f.head(-0.86 * pivot, 0.7 * prep - 0.63 * pivot)
                f.trail = -0.76 * pivot
            case "俯身辨声":
                let bow = hold(8, 32, 58, 84)
                let seek = hit(21, 38, 55) - hit(47, 64, 85)
                f.weight(1.12 * bow, 1.08 * bow + 0.24 * release, 0.69 * bow, 0.47 * seek)
                f.head(0.65 * bow + 0.93 * seek, 1.18 * bow - 0.55 * release)
                f.hands(-0.66 * bow, 0.78 * bow)
                f.flick = -0.49 * bow + 0.86 * wave(16, 81, 2.3)
            case "收刀礼":
                let sheath = hit(5, 24, 42)
                let bow = hold(31, 48, 62, 84)
                f.weight(-0.89 * sheath + 0.28 * bow, 0.38 * sheath + 0.93 * bow, -0.57 * sheath)
                f.head(0.49 * sheath, -0.47 * sheath + 1.77 * bow - 0.29 * release)
                f.hands(0.92 * prep - 1.25 * sheath + 0.58 * bow, 0.9 * sheath + 0.57 * bow, -1.23 * sheath)
                f.trim = 0.91 * hit(24, 34, 51)
                f.flick = -0.71 * bow
            case "目送飞叶":
                let pass = hit(2, 21, 48) - hold(32, 56, 69, 94)
                f.weight(-0.84 * pass, 0.25 * release, 0, -0.68 * pass)
                f.head(-1.28 * pass, 0.62 * prep - 1.21 * hit(18, 47, 83) + 0.41 * release)
                f.hands(0.8 * hit(24, 44, 71), -0.55 * pass, 0.74 * pass)
                f.wind = 0.78 * hit(12, 34, 65)
                f.flick = hit(32, 50, 78)
            case "转腕试锋":
                let grip = hold(5, 24, 63, 91)
                let cut = hit(18, 32, 48) - 0.9 * hit(41, 57, 75)
                f.weight(0.74 * cut - 0.41 * prep, 0.47 * grip, 0.58 * cut, 0.69 * cut)
                f.head(-0.72 * cut, 0.53 * grip - 0.61 * release)
                f.hands(0.88 * grip + 0.79 * cut, -0.88 * cut, 1.55 * cut - 0.51 * release)
                f.trim = -1.03 * cut
            case "闭目调息":
                let rest = hold(7, 32, 71, 98)
                let air = hit(3, 32, 57) - hit(43, 68, 96)
                f.weight(0.19 * air, 0.99 * rest - 0.23 * air)
                f.head(-0.24 * rest, 0.73 * rest - 0.74 * air)
                f.hands(0.81 * air, 0.68 * air, -0.44 * rest)
                f.breath = 1.39 * air
                f.flick = -0.93 * rest + 0.42 * release
            default: return nil
            }
            return f
        }

        func snow(_ title: String) -> Figure? {
            var f = Figure()
            switch title {
            case "轻抬花枝":
                let pick = hit(1, 19, 37)
                let offer = hold(18, 43, 67, 93)
                f.weight(-0.75 * pick + 0.6 * offer, 0.68 * pick, -0.5 * offer)
                f.head(-0.82 * offer, 0.86 * pick - 0.62 * offer)
                f.hands(1.18 * offer - 0.67 * pick, 0.42 * offer, 0.77 * offer + 0.34 * wave(33, 84, 1.6))
                f.trim = -0.66 * pick + 0.57 * release
            case "随花回首":
                let sweep = hit(0, 21, 44) - hold(26, 51, 69, 96)
                f.weight(1.17 * sweep, 0.36 * prep, 0.66 * sweep, 0.8 * sweep)
                f.head(1.18 * sweep + 0.58 * release, -0.84 * hit(18, 44, 74))
                f.hands(0.87 * sweep, -0.9 * sweep, 0.55 * release)
                f.wind = -0.82 * sweep
                f.trail = -0.74 * sweep
            case "拂袖见礼":
                let open = hit(2, 25, 49)
                let bow = hold(28, 47, 59, 85)
                f.weight(-0.83 * open + 0.47 * bow, 0.98 * bow, -0.83 * bow)
                f.head(-0.77 * bow, -0.37 * open + 1.42 * bow - 0.26 * release)
                f.hands(1.47 * open - 0.88 * bow, -0.38 * open + 0.92 * bow, 1.22 * open - 0.72 * bow)
                f.trim = 0.98 * hit(23, 42, 66)
            case "掌心接花":
                let wait = hold(5, 24, 43, 62)
                let catchIt = hit(39, 52, 69)
                let draw = hit(50, 72, 98)
                f.weight(-0.96 * wait + 0.62 * draw, 0.91 * catchIt, -0.52 * wait)
                f.head(-0.76 * wait + 0.53 * draw, -1.12 * wait + 1.18 * catchIt + 0.51 * draw)
                f.hands(
                    1.19 * wait + 0.24 * catchIt + 1.04 * draw, 1.12 * draw, 0.94 * wait - 0.97 * catchIt + 0.78 * draw)
                f.flick = hit(42, 53, 71)
            case "耳尖轻抖":
                let twitch = hit(9, 20, 31) - hit(20, 32, 48) + 0.9 * hit(52, 62, 74)
                f.weight(-0.62 * hit(10, 37, 75), 0.41 * release)
                f.head(-1.22 * hit(4, 29, 51) + 0.86 * hit(40, 66, 91), 0.48 * twitch)
                f.hands(-0.38 * twitch, 0.53 * release)
                f.flick = 1.57 * twitch - 0.55 * release
                f.trim = -0.64 * twitch
            case "抬眼望雪":
                let sky = hold(11, 36, 68, 92)
                let float = wave(23, 81, 1.35)
                f.weight(-0.82 * sky + 0.36 * float, 0.5 * prep, 0.47 * sky)
                f.head(-0.86 * sky + 0.41 * float, -1.37 * sky + 0.51 * release)
                f.hands(1.11 * hit(28, 55, 81), -0.44 * sky, -0.68 * float)
                f.breath = sky
                f.wind = 0.78 * sky + 0.21 * float
            case "双手收拢":
                let fold = hold(15, 41, 74, 97)
                let squeeze = hit(42, 56, 69)
                f.weight(-0.67 * fold + 0.42 * prep, 0.65 * fold + 0.35 * squeeze)
                f.head(0.91 * fold, 0.62 * fold + 0.61 * squeeze)
                f.hands(-1.16 * fold + 0.82 * prep, -1.07 * fold + 0.74 * prep, 1.18 * fold)
                f.flick = -0.85 * fold + 0.65 * release
            case "垂眸听雪":
                let lean = hold(6, 31, 76, 99)
                let hush = wave(8, 95, 1.27)
                f.weight(0.82 * lean, 0.56 * lean, 0, -0.47 * lean)
                f.head(0.97 * lean, 0.93 * lean - 0.31 * hush)
                f.hands(0.74 * lean, -0.42 * lean, 0.56 * hit(46, 64, 87))
                f.breath = 0.91 * hush
                f.flick = -0.45 * lean + 0.74 * hit(47, 56, 71)
                f.wind = 0.52 * hush
            default: return nil
            }
            return f
        }

        // 仪玄 lets the bird's weight travel from wrist to shoulder; the ink
        // costume traces a separate sequence of brush strokes.
        func bird(_ title: String) -> Figure? {
            var f = Figure()
            switch title {
            case "引鸟停肩":
                let perch = hold(6, 28, 59, 88)
                let land = hit(34, 44, 60)
                let glance = hit(41, 63, 92)
                f.weight(-0.74 * perch + 0.83 * glance, 0.73 * land, 0, -0.53 * perch)
                f.head(1.08 * glance, -0.79 * perch + 0.89 * land)
                f.hands(1.3 * perch - 0.71 * land, 0.94 * glance, 0.91 * perch - 1.12 * land)
                f.trim = 1.08 * land - 0.6 * glance
            case "回腕放飞":
                let set = hit(2, 22, 38)
                let fly = hold(20, 39, 57, 82)
                let follow = hit(45, 68, 96)
                f.weight(0.81 * set - 1.09 * fly + 0.46 * follow, 1.05 * set, -0.8 * fly)
                f.head(-0.87 * fly + 0.5 * follow, 0.73 * set - 1.25 * fly - 0.66 * follow)
                f.hands(1.46 * fly - 0.88 * set, -0.76 * fly, -1.12 * set + 1.46 * hit(22, 37, 54))
                f.wind = 0.85 * follow
                f.breath = 0.94 * fly
            case "循声抬眸":
                let hear = hit(0, 19, 36)
                let find = hold(20, 37, 64, 93)
                f.weight(0.87 * hear - 0.82 * find, 0.44 * hear, 0.49 * find)
                f.head(1.16 * hear - 0.88 * find, 0.71 * hear - 1.23 * find + 0.51 * release)
                f.hands(-0.48 * hear, 1.05 * hit(30, 54, 86), 0.85 * find)
                f.trim = -0.82 * hear + 0.81 * find
            case "沉身调气":
                let sink = hold(12, 38, 65, 95)
                let air = hit(1, 23, 52) - hit(32, 59, 89)
                f.weight(-0.54 * sink, 1.36 * sink, 0.64 * sink, -0.55 * air)
                f.head(0.32 * sink, 0.74 * sink - 0.49 * air)
                f.hands(0.96 * air, 0.87 * air, -0.78 * air)
                f.breath = 1.44 * air
                f.trail = -0.57 * sink
            case "抬指轻点":
                let reach = hold(4, 25, 62, 85)
                let tap = hit(21, 33, 45) + 0.72 * hit(45, 57, 71)
                f.weight(0.89 * reach + 0.39 * tap, 0.55 * tap, -0.42 * reach)
                f.head(-0.62 * reach, 0.91 * tap - 0.34 * release)
                f.hands(1.21 * reach - 0.72 * tap, -0.78 * reach, 0.76 * reach - 1.8 * tap)
                f.trim = 0.84 * tap
            case "侧倾听风":
                let lean = hold(9, 32, 61, 91)
                let gust = hit(3, 25, 53) - 0.73 * hit(43, 66, 92)
                f.weight(-1.13 * lean, 0.54 * lean, -0.69 * lean, -0.47 * gust)
                f.head(-1.1 * lean, -0.55 * gust)
                f.hands(0.85 * lean, -0.73 * gust, 0.47 * release)
                f.wind = 1.13 * gust
                f.trail = 0.89 * gust
            case "整袖送客":
                let smooth = hit(0, 19, 41)
                let open = hold(23, 45, 64, 91)
                let salute = hit(51, 67, 86)
                f.weight(-0.71 * smooth + 0.94 * open, 0.73 * salute, 0.69 * open)
                f.head(0.64 * open, 0.75 * smooth - 0.62 * open + 1.45 * salute)
                f.hands(-0.83 * smooth + 1.33 * open, 1.04 * smooth + 0.55 * open, 1.14 * smooth - 0.95 * open)
                f.trim = -0.95 * open
            case "远望归巢":
                let trace = hit(2, 24, 50) - hold(35, 57, 73, 98)
                f.weight(-0.98 * trace, 0.42 * release, 0, -0.64 * trace)
                f.head(-1.05 * trace, -1.06 * hit(12, 41, 73) + 0.68 * release)
                f.hands(0.62 * trace, 0.94 * hit(20, 48, 81))
                f.breath = 0.87 * hit(9, 44, 81)
                f.wind = 0.68 * trace
            default: return nil
            }
            return f
        }

        func brush(_ title: String) -> Figure? {
            var f = Figure()
            switch title {
            case "侧首挽发":
                let comb = hold(9, 34, 56, 81)
                let tuck = hit(39, 56, 73)
                f.weight(-0.89 * comb + 0.42 * release, 0.31 * prep)
                f.head(-1.31 * comb + 0.8 * tuck, -0.46 * comb + 0.84 * tuck)
                f.hands(1.26 * comb - 0.63 * tuck, -0.72 * comb, -0.89 * comb + 1.36 * tuck)
                f.wind = 0.97 * tuck - 0.61 * release
            case "回身扬袖":
                let turn = hit(0, 21, 45) - hold(28, 51, 65, 95)
                f.weight(1.22 * turn, 0.61 * prep + 0.44 * release, 1.02 * turn, 0.91 * turn)
                f.head(-0.86 * turn, 0.78 * prep - 0.76 * hit(31, 49, 75))
                f.hands(1.22 * turn, -1.34 * turn, 0.88 * turn)
                f.trail = -1.05 * turn
                f.trim = -0.93 * turn
            case "折腕落笔":
                let tip = hit(13, 31, 43)
                let drag = hold(28, 44, 61, 79)
                let lift = hit(57, 71, 95)
                f.weight(-0.59 * prep + 0.87 * drag, 0.86 * tip + 0.46 * drag, 0.53 * drag)
                f.head(-0.86 * drag, 0.99 * tip + 0.7 * drag - 0.63 * lift)
                f.hands(0.97 * prep - 0.81 * tip + 1.13 * lift, 0.61 * drag, -1.28 * tip + 0.91 * drag - 0.84 * lift)
                f.trim = 0.94 * tip
            case "掸去墨点":
                let flick = hit(12, 23, 38) + 0.87 * hit(40, 52, 68)
                let recoil = hit(52, 72, 95)
                f.weight(-0.88 * flick + 0.65 * recoil, 0.49 * flick, 0, 0.58 * recoil)
                f.head(0.76 * flick - 0.72 * recoil, -0.7 * flick + 0.61 * recoil)
                f.hands(-1.02 * flick + 0.81 * recoil, 0.79 * flick, 1.45 * flick - 0.84 * recoil)
                f.trim = -1.19 * flick
            case "俯身看字":
                let bend = hold(8, 36, 69, 92)
                let line = hit(20, 37, 56) - hit(45, 64, 82)
                f.weight(0.87 * bend + 0.36 * line, 1.13 * bend, 0.65 * bend, 0.54 * line)
                f.head(0.72 * bend + 0.61 * line, 1.26 * bend - 0.57 * release)
                f.hands(0.68 * bend, -0.78 * bend, 0.91 * line)
                f.wind = -0.58 * bend
            case "抬腕收锋":
                let pull = hit(3, 26, 44)
                let hook = hold(24, 42, 54, 77)
                let set = hit(54, 72, 96)
                f.weight(0.86 * pull - 0.82 * hook, 0.67 * pull, 0, -0.58 * hook)
                f.head(-0.67 * pull + 0.86 * hook, 0.94 * pull - 1.09 * hook + 0.53 * set)
                f.hands(-0.67 * pull + 1.54 * hook - 0.61 * set, -0.63 * hook, 1.38 * hook - 1.1 * set)
                f.trim = 0.97 * hook
            case "双肩舒展":
                let lift = hold(13, 35, 66, 89)
                let roll = wave(19, 84, 1.35)
                f.weight(0.94 * roll, 0.68 * prep + 0.69 * release, 0, 0.72 * roll)
                f.head(-0.92 * roll, -1.17 * lift + 0.67 * release)
                f.hands(1.13 * lift + 0.52 * roll, 1.13 * lift - 0.48 * roll, -0.83 * lift)
                f.breath = 1.31 * lift
            case "凝神听雨":
                let rest = hold(8, 34, 76, 99)
                let drops = hit(17, 28, 39) + 0.8 * hit(54, 65, 80)
                f.weight(0.86 * rest, 0.54 * rest, 0, -0.41 * rest)
                f.head(1.14 * rest, 0.37 * rest - 0.72 * drops)
                f.hands(-0.54 * rest, 0.93 * rest, 0.72 * drops)
                f.trim = 0.82 * drops
                f.breath = wave(6, 96, 1.48)
            default: return nil
            }
            return f
        }

        // 蕾米埃尔. Flick controls both wings, bank subtracts from one side
        // and adds to the other. A stroke begins before the body leaves the floor.
        func white(_ title: String) -> Figure? {
            var f = Figure()
            switch title {
            case "抬手邀舞":
                let bow = hit(1, 19, 37)
                let offer = hold(17, 42, 64, 93)
                let curl = hit(49, 65, 82)
                f.weight(-0.69 * bow + 1.03 * offer, 0.82 * bow + 0.26 * curl, 0.78 * offer, -0.59 * offer)
                f.head(0.97 * offer - 0.37 * release, 0.94 * bow - 0.53 * offer + 0.51 * curl)
                f.hands(1.36 * offer - 0.83 * bow, 0.69 * bow - 0.38 * offer, 1.01 * offer - 1.4 * curl)
                f.flick = -0.67 * bow + 0.6 * offer
                f.bank = -0.86 * offer + 0.41 * release
                f.trail = -0.62 * offer
            case "双翼初展":
                let fold = hit(1, 19, 34)
                let rise = hold(18, 39, 63, 87)
                let float = arc(29, 74)
                f.weight(0.31 * rise, 0.95 * fold + 0.74 * hit(72, 79, 93), 0.58 * float)
                f.head(-0.49 * rise, 0.91 * fold - 1.13 * rise + 0.51 * release)
                f.hands(1.12 * rise - 0.72 * fold, 1.23 * rise - 0.71 * fold, 0.81 * rise)
                f.flick = -1.08 * fold + 1.24 * rise - 0.59 * hit(45, 54, 67) - 0.47 * release
                f.bank = 0.21 * wave(19, 81, 1.37)
                f.breath = 0.82 * rise - 0.58 * fold
                f.lift = 0.018 * float
                f.wind = -0.57 * hit(38, 62, 90)
            case "单翼试风":
                let probe = hold(8, 27, 48, 70)
                let answer = hit(44, 64, 87)
                let ripple = wave(18, 78, 2.25)
                f.weight(1.14 * probe - 0.63 * answer, 0.58 * answer, -0.73 * probe, -0.62 * probe)
                f.head(-0.92 * probe + 0.89 * answer, -0.67 * probe + 0.42 * ripple)
                f.hands(-0.51 * probe, 1.06 * probe - 0.8 * answer, 0.88 * answer)
                f.flick = 0.44 * probe + 0.33 * ripple - 0.58 * answer
                f.bank = -1.24 * probe + 0.83 * answer + 0.37 * ripple
                f.wind = 0.87 * probe - 0.39 * answer
                f.trim = -0.81 * ripple
            case "偏首相望":
                let lean = hold(12, 37, 71, 94)
                let nod = hit(37, 56, 73)
                f.weight(0.99 * lean - 0.52 * prep, 0.41 * nod, 0, 0.52 * lean)
                f.head(1.23 * lean - 0.48 * nod, -0.53 * lean + 0.94 * nod)
                f.hands(-0.72 * lean, 0.61 * nod, -0.64 * lean)
                f.bank = 0.64 * lean - 0.49 * release
                f.flick = 0.4 * wave(9, 93, 1.12)
                f.breath = 0.8 * hit(15, 42, 77)
            case "俯身答礼":
                let spread = hit(0, 16, 35)
                let bow = hold(16, 39, 56, 80)
                let right = hit(54, 73, 94)
                f.weight(-0.62 * spread + 0.37 * bow, 1.22 * bow, -0.75 * bow, -0.48 * right)
                f.head(0.54 * bow, 1.86 * bow - 0.53 * right)
                f.hands(1.04 * spread - 0.93 * bow, 0.92 * spread - 0.72 * bow, -1.07 * bow)
                f.flick = 0.71 * spread - 1.19 * bow + 0.79 * right
                f.bank = -0.51 * spread + 0.32 * right
                f.trim = 0.96 * bow - 0.61 * release
            case "振翅回旋":
                let turn = hit(8, 30, 49) - hit(38, 58, 80)
                let flap = wave(7, 82, 1.85, -0.18)
                let leap = arc(26, 71)
                let land = hit(69, 77, 91)
                f.weight(1.23 * turn, 0.93 * prep + 1.04 * land, -1.23 * turn, 0.97 * turn)
                f.head(-1.04 * turn, 0.82 * prep - 0.91 * leap + 0.91 * land)
                f.hands(1.39 * turn + 0.43 * leap, -1.26 * turn + 0.32 * leap, 1.05 * turn)
                f.flick = 1.09 * flap - 0.63 * land
                f.bank = 0.98 * turn
                f.lift = 0.028 * leap
                f.wind = -0.72 * turn
                f.trail = -1.02 * turn
            case "迎光仰首":
                let stretch = hold(15, 43, 68, 94)
                let shade = hit(22, 51, 79)
                f.weight(-0.78 * stretch + 0.45 * prep, 0.42 * prep, -0.46 * stretch, 0.37 * shade)
                f.head(0.72 * stretch, -1.43 * stretch + 0.48 * release)
                f.hands(0.57 * stretch, 1.19 * shade, 0.58 * shade)
                f.flick = 0.83 * stretch + 0.28 * wave(25, 88, 1.24)
                f.bank = 0.53 * shade
                f.breath = 1.11 * stretch
                f.wind = 0.76 * shade
            case "抱翼安眠":
                let close = hold(9, 38, 76, 99)
                let nap = wave(24, 95, 1.78)
                f.weight(-0.78 * close, 1.21 * close + 0.13 * nap, -0.69 * close, -0.35 * close)
                f.head(1.06 * close, 1.18 * close + 0.26 * nap)
                f.hands(-1.02 * close + 0.49 * prep, -1.03 * close, 0.76 * close)
                f.flick = -1.17 * close + 0.19 * nap
                f.bank = -0.71 * hit(5, 25, 43) + 0.27 * hit(51, 69, 91)
                f.breath = 0.77 * nap
                f.trim = 0.55 * hit(27, 49, 68)
            default: return nil
            }
            return f
        }

        func night(_ title: String) -> Figure? {
            var f = Figure()
            switch title {
            case "暮色屈膝":
                let descend = hold(14, 40, 63, 88)
                let bow = hit(34, 55, 74)
                f.weight(0.58 * prep - 1.02 * descend, 1.4 * descend + 0.24 * bow, 1.04 * descend, -0.59 * bow)
                f.head(-0.76 * descend, 0.73 * descend + 0.61 * bow - 0.51 * release)
                f.hands(-0.83 * descend, 1.08 * descend, 0.75 * bow)
                f.bank = 0.89 * descend - 0.53 * release
                f.flick = 0.73 * prep - 0.88 * bow + 0.34 * release
                f.trail = 0.76 * descend
            case "隐翼窥探":
                let cover = hold(4, 22, 65, 92)
                let peer = hit(24, 42, 54) + 0.84 * hit(49, 67, 87)
                f.weight(-0.81 * cover + 1.79 * peer, 0.9 * cover - 0.48 * peer, -0.61 * cover, 0.6 * peer)
                f.head(-0.35 * cover + 1.27 * peer, 0.65 * cover - 1.13 * peer)
                f.hands(-0.72 * cover, 1.03 * cover - 0.61 * peer, -0.74 * peer)
                f.flick = -1.01 * cover + 0.61 * peer
                f.bank = -0.83 * cover + 1.51 * peer
                f.trim = 0.69 * peer
            case "翼尖掠过":
                let lift = hit(1, 20, 39)
                let sweep = hit(22, 42, 66)
                let wake = hit(43, 65, 94)
                f.weight(
                    -0.94 * lift + 1.17 * sweep - 0.56 * wake, 0.78 * lift + 0.66 * wake, 1.02 * sweep, 0.76 * sweep)
                f.head(-0.96 * lift + 0.84 * wake, 0.82 * sweep - 0.63 * wake)
                f.hands(-0.7 * lift + 1.31 * sweep, -1.03 * sweep + 0.75 * wake, 0.92 * sweep)
                f.bank = -1.14 * lift + 1.37 * sweep - 0.87 * wake
                f.flick = 0.94 * lift - 0.54 * sweep + 0.73 * wake
                f.wind = -1.06 * sweep + 0.59 * wake
                f.trail = -0.96 * wake
            case "示意靠近":
                let holdOut = hold(7, 26, 67, 91)
                let curl = hit(21, 36, 49) + hit(45, 60, 74)
                f.weight(0.88 * holdOut - 0.52 * curl, 0.41 * curl, 0, 0.42 * holdOut)
                f.head(0.92 * holdOut, -0.69 * holdOut + 0.84 * curl)
                f.hands(1.32 * holdOut - 0.97 * curl, 0.57 * holdOut, 0.73 * holdOut - 1.94 * curl)
                f.bank = 0.68 * holdOut
                f.flick = 0.53 * curl - 0.34 * release
            case "暗夜回首":
                let turn = hold(22, 39, 66, 91)
                let glance = hit(12, 31, 52)
                f.weight(-0.78 * prep + 1.14 * turn, 0.62 * prep + 0.46 * release, 0.79 * turn, 0.89 * turn)
                f.head(1.09 * glance - 0.79 * turn, -0.72 * glance + 0.44 * release)
                f.hands(0.9 * turn, -0.84 * turn, 0.92 * glance)
                f.bank = 1.08 * turn - 0.62 * release
                f.wind = -0.88 * glance
                f.trail = -1.08 * turn
            case "耳边轻语":
                let hush = hold(8, 31, 66, 89)
                let whisper = wave(24, 74, 2.1)
                f.weight(1.08 * hush - 0.43 * prep, 0.52 * hush, 0, 0.52 * hush)
                f.head(-1.12 * hush, 0.62 * hush + 0.23 * whisper)
                f.hands(0.37 * hush, 1.11 * hush + 0.18 * whisper, 0.73 * hush)
                f.bank = 0.96 * hush
                f.flick = -0.51 * hush + 0.2 * whisper
                f.breath = 0.68 * whisper
            case "双翼合拢":
                let open = hit(0, 18, 34)
                let close = hold(21, 46, 71, 94)
                let tuck = hit(41, 55, 71)
                f.weight(-0.59 * close, 0.84 * close + 0.49 * tuck, -0.74 * close)
                f.head(0.54 * close, -0.61 * open + 1.24 * close)
                f.hands(1.04 * open - 1.21 * close, 1.12 * open - 1.03 * close, 0.76 * close)
                f.flick = 0.97 * open - 1.42 * close + 0.41 * release
                f.bank = 0.48 * hit(18, 33, 47) - 0.42 * tuck
                f.breath = 0.84 * open - 0.61 * close
            case "月下凝望":
                let sky = hold(8, 42, 71, 98)
                let cloud = wave(19, 91, 1.24)
                f.weight(0.91 * sky, 0.39 * prep, 0.48 * sky, -0.61 * sky)
                f.head(0.88 * sky + 0.22 * cloud, -1.58 * sky + 0.41 * release)
                f.hands(-0.77 * sky, 0.83 * hit(22, 50, 81), 0.58 * cloud)
                f.bank = 0.64 * cloud
                f.flick = 0.78 * sky - 0.35 * cloud
                f.wind = -0.62 * sky + 0.31 * cloud
                f.breath = 0.96 * cloud
            default: return nil
            }
            return f
        }

        // The tidal drawing pivots at the waist. The wing tips follow each step.
        func tide(_ title: String) -> Figure? {
            var f = Figure()
            switch title {
            case "舞前行礼":
                let fan = hit(0, 20, 38)
                let bow = hold(21, 43, 61, 86)
                f.weight(0.68 * fan - 0.81 * bow, 1.27 * bow, -0.94 * bow, 0.54 * fan)
                f.head(0.65 * bow, -0.55 * fan + 1.48 * bow - 0.39 * release)
                f.hands(1.16 * fan - 0.63 * bow, 1.03 * fan - 0.91 * bow, 0.9 * bow)
                f.trail = 0.96 * bow
                f.flick = 0.97 * fan - 0.74 * bow
                f.bank = 0.62 * fan - 0.49 * bow
            case "交替摆臂":
                let swing = wave(4, 91, 1.94)
                let beat = wave(6, 93, 1.94, -0.2)
                f.weight(1.09 * swing, 0.57 * abs(beat), 0.85 * beat, 0.62 * beat)
                f.head(-0.82 * swing, -0.63 * beat)
                f.hands(1.54 * swing, -1.39 * swing, 1.17 * beat)
                f.bank = 0.82 * beat
                f.flick = 0.52 * swing
                f.trim = -0.93 * beat
                f.trail = -1.03 * swing
            case "翼尾轻旋":
                let turn = hit(6, 28, 49) - hit(35, 57, 84)
                let tail = wave(13, 94, 1.3, -0.23)
                f.weight(1.17 * turn, 0.56 * prep + 0.61 * release, -1.14 * turn, 0.99 * turn)
                f.head(-1.06 * turn, -0.69 * hit(22, 47, 79))
                f.hands(1.24 * turn, -1.1 * turn, 0.83 * tail)
                f.flick = 0.94 * tail
                f.bank = 1.08 * turn
                f.trail = 1.24 * tail
                f.trim = 0.89 * tail
                f.lift = 0.011 * arc(25, 61)
            case "海风拂面":
                let gust = hit(0, 29, 58) + 0.63 * hit(40, 61, 88)
                let shelter = hold(12, 33, 63, 85)
                f.weight(-1.06 * gust + 0.51 * release, 0.62 * gust, 0.67 * shelter)
                f.head(-1.13 * gust + 0.42 * release, -0.57 * shelter)
                f.hands(1.23 * shelter, -0.82 * gust, -0.81 * shelter)
                f.wind = 1.09 * gust - 0.54 * release
                f.trail = 0.93 * gust
                f.flick = -0.83 * gust
                f.bank = 0.73 * gust
            case "侧步点水":
                let step = hold(11, 29, 65, 86)
                let tap = hit(31, 44, 55) + 0.68 * hit(51, 62, 74)
                f.weight(1.21 * step - 0.81 * prep, 0.71 * prep + 0.72 * tap, 1.53 * step - 1.12 * tap, -0.61 * step)
                f.head(-0.74 * step, 0.99 * tap - 0.57 * release)
                f.hands(1.08 * step, -0.81 * step + 1.09 * tap, 0.76 * tap)
                f.lift = 0.013 * arc(17, 39)
                f.trail = -0.92 * step + 0.62 * tap
                f.bank = -0.94 * step + 0.65 * tap
                f.flick = 0.51 * tap
            case "舞伴邀请":
                let reach = hold(13, 37, 61, 83)
                let pull = hit(53, 73, 95)
                f.weight(-1.09 * reach + 0.87 * pull, 0.58 * prep + 0.62 * pull, -0.92 * reach + 0.67 * pull)
                f.head(-0.91 * reach + 0.64 * pull, 0.71 * prep - 0.64 * reach + 0.68 * pull)
                f.hands(1.52 * reach - 0.94 * pull, -0.72 * reach + 1.21 * pull, 1.07 * reach - 1.21 * pull)
                f.trim = 0.81 * pull
                f.flick = 0.71 * reach
                f.bank = -0.72 * reach + 0.63 * pull
            case "仰头听潮":
                let sky = hold(12, 39, 72, 98)
                let swell = wave(3, 98, 1.81)
                f.weight(0.74 * swell, 0.47 * prep + 0.33 * release, 0, -0.44 * swell)
                f.head(0.83 * swell, -1.46 * sky + 0.31 * swell)
                f.hands(0.84 * sky + 0.36 * swell, 0.93 * sky - 0.39 * swell, -0.72 * sky)
                f.breath = 0.85 * sky + 0.54 * swell
                f.wind = 0.91 * swell
                f.flick = -0.96 * swell
                f.bank = 0.44 * sky
            case "落幕回望":
                let bow = hit(5, 29, 52)
                let glance = hold(37, 55, 72, 97)
                f.weight(-1.01 * bow + 1.13 * glance, 1.07 * bow, -0.72 * bow + 0.68 * glance, 0.69 * glance)
                f.head(-0.52 * bow + 1.26 * glance, 1.31 * bow - 0.72 * glance)
                f.hands(-0.85 * bow + 0.72 * glance, -0.68 * bow + 1.21 * glance, 0.76 * glance)
                f.trail = -1.17 * glance
                f.bank = 0.88 * glance - 0.67 * bow
                f.flick = -0.73 * bow + 0.62 * glance
                f.wind = 0.68 * bow - 0.68 * glance
            default: return nil
            }
            return f
        }

        // 叶瞬光 tests the weight with the lower hand while the free hand
        // counterbalances. The alternate drawing lifts the hem before a step.
        func sword(_ title: String) -> Figure? {
            var f = Figure()
            switch title {
            case "试探剑重":
                let raise = hit(5, 26, 44) + 0.9 * hit(39, 60, 84)
                let sink = hit(27, 43, 57) + 0.65 * release
                f.weight(0.73 * raise - 0.82 * sink, 1.08 * sink, 0.64 * raise)
                f.head(-0.61 * raise, 0.97 * sink - 0.41 * raise)
                f.hands(1.38 * raise - 0.79 * sink, -0.96 * raise, 1.12 * raise - 0.82 * sink)
                f.trim = -0.97 * raise
            case "回望剑穗":
                let glance = hold(14, 31, 61, 88)
                let swing = wave(24, 91, 2.18)
                f.weight(1.12 * glance - 0.54 * prep, 0.46 * prep, 0.7 * glance, 0.81 * glance)
                f.head(-1.14 * glance + 0.36 * swing, 0.97 * glance)
                f.hands(0.86 * glance, -0.84 * glance, 0.72 * swing)
                f.trim = 1.19 * swing
            case "俯腰守势":
                let guardPose = hold(8, 27, 63, 88)
                let block = hit(31, 46, 61)
                f.weight(-1.03 * guardPose + 0.65 * block, 1.29 * guardPose, -1.17 * guardPose, -0.69 * guardPose)
                f.head(-0.53 * guardPose, 0.88 * guardPose - 0.91 * block)
                f.hands(1.18 * block - 0.67 * guardPose, 1.26 * guardPose, -0.86 * guardPose)
                f.breath = -0.72 * guardPose + 0.82 * release
            case "引剑向前":
                let windup = hit(0, 22, 37)
                let thrust = hold(23, 36, 61, 83)
                f.weight(1.31 * thrust - 0.89 * windup, 0.96 * windup + 0.65 * thrust, 1.22 * thrust, 0.91 * thrust)
                f.head(0.58 * thrust, 0.74 * windup - 0.64 * thrust)
                f.hands(1.53 * thrust - 0.89 * windup, -1.17 * thrust, 1.21 * thrust)
                f.trail = -1.06 * thrust
            case "撇头避光":
                let flash = hit(3, 21, 42)
                let shield = hold(15, 32, 57, 78)
                let peek = hit(51, 70, 94)
                f.weight(1.19 * flash + 0.43 * shield - 0.68 * peek, 0.62 * shield, 0.68 * flash)
                f.head(-1.27 * flash - 0.63 * shield + 0.91 * peek, -0.94 * flash + 0.79 * shield)
                f.hands(-0.71 * flash, 1.33 * shield - 0.69 * peek, -0.71 * shield)
                f.wind = -0.81 * flash
            case "轻跃收步":
                let lift = arc(24, 61)
                let tuck = hit(29, 46, 62)
                let land = hit(59, 68, 83)
                f.weight(
                    -0.78 * prep + 1.14 * lift - 0.48 * land, 1.19 * prep + 1.38 * land, -1.49 * tuck + 0.88 * land)
                f.head(-0.73 * lift, 0.88 * prep - 1.06 * lift + 1.14 * land)
                f.hands(1.17 * lift - 0.81 * land, 1.32 * tuck - 0.67 * prep, 0.92 * lift)
                f.lift = 0.031 * lift
                f.trail = -0.93 * lift
            case "摆臂振袖":
                let sweep = hit(4, 26, 43) - hit(32, 51, 73) + 0.6 * hit(62, 75, 93)
                f.weight(0.94 * sweep, 0.54 * abs(sweep), 0.76 * sweep, 0.74 * sweep)
                f.head(-0.87 * sweep, 0.61 * prep - 0.58 * release)
                f.hands(1.55 * sweep, -1.34 * sweep, 1.18 * sweep)
                f.trim = -1.07 * sweep
            case "抱剑小憩":
                let holdClose = hold(9, 33, 76, 99)
                let nap = hit(29, 44, 59) + 0.71 * hit(59, 72, 87)
                f.weight(-0.81 * holdClose, 1.13 * holdClose, -0.68 * holdClose)
                f.head(0.86 * holdClose, 0.72 * holdClose + 0.83 * nap)
                f.hands(-1.09 * holdClose, -0.84 * holdClose, 0.91 * holdClose)
                f.breath = wave(19, 95, 1.76)
            default: return nil
            }
            return f
        }

        func petal(_ title: String) -> Figure? {
            var f = Figure()
            switch title {
            case "提裙问好":
                let lift = hold(4, 25, 63, 87)
                let bow = hit(23, 47, 77)
                f.weight(-0.86 * lift + 0.42 * bow, 1.21 * bow, -1.06 * bow)
                f.head(0.82 * lift, 1.38 * bow - 0.57 * release)
                f.hands(1.37 * lift, 0.78 * lift - 0.46 * bow, 1.04 * lift)
                f.trail = 0.94 * bow
            case "随风侧步":
                let stride = hold(12, 33, 56, 83)
                let step = hit(23, 38, 58) - 0.87 * hit(54, 71, 89)
                f.weight(-1.21 * stride + 0.58 * release, 0.76 * prep + 0.62 * release, -1.34 * step, -0.66 * stride)
                f.head(-0.84 * step, -0.65 * stride + 0.58 * release)
                f.hands(1.18 * stride, -0.87 * step, 0.84 * step)
                f.wind = 0.9 * stride
                f.trail = 1.07 * stride
            case "低头寻花":
                let bend = hold(8, 27, 68, 87)
                let search = hit(10, 32, 50) - hit(42, 63, 85)
                f.weight(-1.04 * search, 1.13 * bend, -0.87 * search)
                f.head(0.93 * search, 1.38 * bend - 0.65 * release)
                f.hands(-0.76 * bend + 1.16 * release, 0.89 * bend, 0.76 * search)
                f.trim = -0.89 * search
            case "拢起长发":
                let lift = hold(11, 31, 57, 77)
                let comb = hit(38, 58, 86)
                f.weight(-0.93 * lift + 0.73 * comb, 0.52 * release, 0, -0.57 * lift)
                f.head(1.06 * lift - 0.86 * comb, -0.72 * lift + 0.71 * comb)
                f.hands(1.08 * lift, 1.26 * lift - 0.69 * comb, -1.12 * comb)
                f.wind = 1.11 * comb - 0.69 * release
            case "踮脚张望":
                let rise = hold(16, 34, 67, 83)
                let look = hit(14, 33, 54) - hit(44, 64, 89)
                f.weight(-0.97 * look, 0.8 * prep + 0.67 * release, 0.68 * rise)
                f.head(-1.08 * look, -1.23 * rise + 0.58 * release)
                f.hands(0.92 * rise, -0.82 * look, 0.62 * rise)
                f.lift = 0.011 * rise
            case "花间转腕":
                let reach = hold(5, 23, 67, 91)
                let circle = wave(11, 81, 1.7)
                f.weight(0.86 * reach - 0.51 * circle, 0.39 * release, 0, 0.71 * circle)
                f.head(-0.79 * reach + 0.51 * circle, 0.62 * circle)
                f.hands(0.87 * reach + 0.53 * circle, -0.68 * circle, 1.49 * wave(9, 84, 1.7, 0.21))
                f.trim = -0.98 * circle
            case "轻摆双袖":
                let swing = wave(3, 96, 1.82)
                let lift = hold(8, 29, 72, 95)
                f.weight(1.03 * swing, 0.43 * lift, 0.81 * swing, -0.58 * swing)
                f.head(-0.88 * swing, -0.47 * lift)
                f.hands(0.68 * lift + 0.91 * swing, 0.64 * lift - 0.94 * swing, 0.73 * swing)
                f.trail = -0.91 * swing
            case "含羞别过":
                let hide = hold(10, 28, 64, 91)
                let peek = hit(49, 68, 88)
                f.weight(-1.15 * hide + 0.74 * peek, 0.8 * hide, 0.86 * hide, -0.61 * hide)
                f.head(-1.17 * hide + 0.89 * peek, 1.02 * hide - 0.83 * peek)
                f.hands(0.97 * hide, 0.84 * hide - 0.61 * peek, -1.03 * hide)
                f.wind = 0.62 * hide
            default: return nil
            }
            return f
        }

        // 大挽昼's near hand rests against her face on the cape drawing.
        // Give the open forearm the leading arc there.
        func cape(_ title: String) -> Figure? {
            var f = Figure()
            switch title {
            case "按住披风":
                let gust = hit(1, 22, 47) + 0.65 * hit(40, 57, 83)
                let grip = hold(13, 32, 68, 93)
                f.weight(-0.95 * gust, 0.76 * grip, 0.73 * grip, -0.61 * gust)
                f.head(-0.68 * gust, 0.79 * grip - 0.52 * release)
                f.hands(-0.53 * grip, 1.21 * grip - 0.63 * gust, -0.81 * grip)
                f.wind = 0.8 * gust
                f.trail = 1.19 * gust - 0.61 * release
            case "回首守望":
                let turn = hold(18, 41, 71, 97)
                let scan = hit(6, 24, 47) - hit(45, 66, 86)
                f.weight(1.17 * turn - 0.61 * prep, 0.43 * prep, 0.81 * turn, 0.69 * turn)
                f.head(0.92 * turn + 0.76 * scan, -0.54 * turn)
                f.hands(-0.58 * turn, 0.94 * turn, 0.69 * scan)
                f.trail = -1.02 * turn
            case "俯身叮咛":
                let bend = hold(10, 32, 67, 91)
                let nod = hit(21, 36, 51) + 0.72 * hit(48, 59, 75)
                f.weight(-0.8 * bend, 0.82 * bend + 0.24 * nod, -0.57 * bend)
                f.head(-0.98 * bend, 0.59 * bend + 0.81 * nod)
                f.hands(0.44 * bend, 1.04 * bend - 0.46 * nod, 0.83 * nod)
                f.trim = 0.77 * nod
            case "迎风站定":
                let gust = hit(0, 21, 40)
                let brace = hold(18, 38, 69, 93)
                f.weight(-1.07 * gust + 0.93 * brace, 0.86 * gust + 0.51 * brace, 1.06 * brace, 0.65 * brace)
                f.head(0.71 * brace, 0.64 * gust - 0.94 * brace)
                f.hands(-0.64 * gust, -1.07 * brace, 0.81 * brace)
                f.wind = -0.92 * brace
                f.trail = -1.16 * brace + 0.39 * wave(24, 85, 2.16)
            case "屈膝致意":
                let dip = hold(12, 34, 52, 79)
                let rise = hit(49, 71, 93)
                f.weight(-0.87 * dip + 0.49 * rise, 1.5 * dip, 1.06 * dip, -0.46 * dip)
                f.head(0.49 * dip, 1.21 * dip - 0.68 * rise)
                f.hands(-0.73 * dip, -0.93 * dip + 0.75 * rise, -0.78 * dip)
                f.trail = 0.94 * dip
            case "微抬手背":
                let up = hold(10, 36, 58, 87)
                let turn = hit(34, 52, 73)
                f.weight(-0.82 * up + 0.49 * turn, 0.44 * prep)
                f.head(0.84 * turn, -0.57 * up + 0.64 * turn)
                f.hands(0.57 * up, 1.18 * up - 0.37 * turn, 1.22 * turn)
                f.trim = 0.94 * turn - 0.56 * release
            case "抬头辨星":
                let sky = hold(14, 39, 75, 96)
                let trace = wave(15, 87, 1.25)
                f.weight(0.67 * trace, 0.44 * prep, 0, 0.48 * trace)
                f.head(1.01 * trace, -1.48 * sky + 0.36 * release)
                f.hands(0.83 * sky, -0.68 * sky, -0.57 * trace)
                f.breath = 1.02 * sky
                f.trail = 0.76 * trace
            case "轻轻颔首":
                let nod = hit(10, 32, 51) + 0.67 * hit(43, 61, 82)
                f.weight(-0.42 * nod, 0.52 * nod)
                f.head(0.49 * hit(36, 64, 93), 1.08 * nod - 0.42 * prep - 0.34 * release)
                f.hands(-0.38 * nod, 0.69 * hit(10, 45, 79))
                f.trim = 0.86 * nod
            default: return nil
            }
            return f
        }

        func pin(_ title: String) -> Figure? {
            var f = Figure()
            switch title {
            case "拨正发针":
                let lift = hold(7, 29, 68, 92)
                let adjust = hit(24, 39, 51) - 0.76 * hit(46, 61, 77)
                f.weight(0.63 * lift, 0.38 * release, 0, -0.49 * lift)
                f.head(-0.88 * lift + 0.62 * adjust, 0.51 * lift)
                f.hands(1.16 * lift - 0.41 * adjust, -0.48 * lift, 1.08 * adjust)
                f.trim = 1.04 * adjust + 0.39 * wave(53, 91, 1.76)
            case "袖间掸尘":
                let dust = hit(8, 26, 42) + 0.79 * hit(36, 53, 68)
                let inspect = hit(54, 72, 91)
                f.weight(-0.72 * dust + 0.74 * inspect, 0.49 * dust)
                f.head(0.82 * inspect, 0.99 * dust - 0.43 * release)
                f.hands(-1.07 * dust + 0.78 * inspect, 0.98 * dust, 1.25 * dust - 0.67 * inspect)
                f.trim = -0.99 * dust
            case "抬手遮光":
                let shade = hold(7, 24, 61, 83)
                let look = hit(12, 35, 54) - hit(45, 63, 86)
                f.weight(-0.83 * look, 0.61 * prep, 0.57 * shade)
                f.head(0.94 * look, -0.98 * shade + 0.66 * release)
                f.hands(1.26 * shade, -0.83 * shade, -0.93 * shade)
                f.wind = 0.81 * shade
            case "迎风微倾":
                let breeze = hit(1, 29, 53) + 0.76 * hit(40, 62, 94)
                f.weight(-1.17 * breeze, 0.71 * breeze, 0.77 * breeze, -0.48 * breeze)
                f.head(0.84 * breeze, -0.53 * breeze)
                f.hands(-0.57 * breeze, 0.86 * breeze, 0.81 * breeze)
                f.wind = 1.03 * breeze - 0.53 * release
                f.trim = wave(14, 91, 2.15)
            case "看向身后":
                let turn = hold(14, 36, 64, 91)
                let glance = hit(3, 22, 47)
                f.weight(1.13 * turn - 0.76 * prep, 0.61 * prep + 0.39 * release, 0.93 * turn, 0.85 * turn)
                f.head(1.04 * glance - 0.74 * turn, -0.63 * turn + 0.46 * release)
                f.hands(0.66 * turn, -0.81 * turn, -0.59 * glance)
                f.trail = -0.91 * turn
            case "提肩轻笑":
                let laugh = hit(13, 27, 41) + 0.8 * hit(35, 49, 63) + 0.61 * hit(57, 69, 82)
                f.weight(-0.68 * hit(4, 46, 91), 0.47 * laugh)
                f.head(0.84 * hit(9, 54, 93), -0.73 * laugh + 0.52 * release)
                f.hands(0.84 * laugh, 0.73 * laugh, 0.58 * laugh)
                f.breath = 1.22 * laugh
                f.trim = -0.93 * laugh
            case "俯首谢幕":
                let bow = hold(18, 38, 59, 83)
                let salute = hit(1, 16, 34)
                f.weight(0.65 * salute - 0.81 * bow, 1.12 * bow, -0.82 * bow)
                f.head(0.48 * bow, 1.72 * bow - 0.48 * release)
                f.hands(0.83 * salute - 0.97 * bow, -1.01 * bow, 0.72 * bow)
                f.trim = 1.12 * bow - 0.53 * release
            case "懒懒伸展":
                let stretch = hold(14, 38, 69, 93)
                let roll = wave(18, 84, 1.2)
                f.weight(1.06 * roll, 0.63 * prep + 0.81 * release, 0, 0.57 * roll)
                f.head(-1.03 * roll, -1.28 * stretch + 0.71 * release)
                f.hands(1.03 * stretch + 0.34 * roll, 1.14 * stretch - 0.43 * roll, -0.79 * stretch)
                f.breath = 1.36 * stretch
            default: return nil
            }
            return f
        }

        // 中挽昼 breaks a beat before catching the weight. The tail and cuff
        // keep moving after the hips stop.
        func cuff(_ title: String) -> Figure? {
            var f = Figure()
            switch title {
            case "急停侧目":
                let run = hit(0, 16, 32)
                let stop = hit(14, 31, 53)
                let look = hold(27, 44, 66, 92)
                f.weight(1.14 * run - 1.21 * stop + 0.69 * look, 1.36 * stop, 1.26 * run - 0.84 * stop)
                f.head(-0.91 * stop + 1.19 * look, 0.92 * stop - 0.71 * look)
                f.hands(-0.94 * run + 0.97 * stop, 1.16 * run - 0.93 * stop)
                f.trail = 1.19 * stop - 0.67 * look
            case "掸袖挑衅":
                let flick = hit(11, 24, 41) + 0.86 * hit(37, 52, 67)
                let pose = hit(43, 67, 96)
                f.weight(0.92 * flick - 0.78 * pose, 0.52 * flick, 0, 0.8 * pose)
                f.head(-0.72 * flick + 0.91 * pose, -1.05 * pose)
                f.hands(-0.83 * flick, 1.32 * flick - 0.57 * pose, 1.37 * flick)
                f.trim = -1.08 * flick
            case "跨步示范":
                let stride = hold(12, 32, 62, 83)
                let plant = hit(34, 48, 66)
                f.weight(
                    1.25 * stride - 0.72 * prep, 0.79 * prep + 1.06 * plant, 1.45 * stride - 0.72 * plant, 0.67 * stride
                )
                f.head(-0.78 * stride, -0.68 * stride + 0.83 * plant)
                f.hands(1.19 * stride, -1.14 * stride, 0.91 * plant)
                f.lift = 0.013 * arc(21, 42)
            case "低身蓄势":
                let low = hold(7, 30, 64, 81)
                let spring = hit(56, 72, 91)
                f.weight(-1.09 * low + 0.93 * spring, 1.57 * low, -0.97 * low, -0.71 * low)
                f.head(0.49 * low, 0.62 * low - 1.1 * spring)
                f.hands(-0.87 * low + 1.03 * spring, 0.96 * low - 1.18 * spring)
                f.trail = 1.17 * low
            case "挑腕示意":
                let reach = hold(8, 27, 68, 91)
                let hook = hit(22, 36, 48) + hit(46, 59, 72)
                f.weight(0.83 * reach, 0.41 * hook, 0.53 * reach)
                f.head(1.03 * reach, -0.84 * hook + 0.46 * release)
                f.hands(0.82 * reach + 0.53 * hook, -0.83 * reach, 1.62 * hook - 0.57 * reach)
                f.trim = -0.91 * hook
            case "快速回头":
                let snap = hold(11, 23, 42, 67)
                let check = hit(44, 62, 92)
                f.weight(-1.18 * snap + 0.77 * check, 0.72 * prep + 0.43 * check, -0.81 * snap, -0.71 * snap)
                f.head(-1.31 * snap + 0.76 * check, -0.89 * snap + 0.67 * check)
                f.hands(0.85 * snap, -1.09 * snap)
                f.trail = 1.18 * snap - 0.62 * check
            case "尾尖点拍":
                let pulse = wave(4, 92, 3.16)
                let tip = wave(7, 96, 3.16, -0.22)
                f.weight(0.71 * pulse, 0.52 * max(0, tip), 0.69 * tip, -0.63 * pulse)
                f.head(-0.74 * tip, 0.64 * pulse)
                f.hands(0.57 * pulse, -0.61 * tip, 0.96 * tip)
                f.trim = 1.27 * tip
                f.trail = 1.14 * pulse
            case "歪头等你":
                let wait = hold(9, 31, 69, 93)
                let ask = hit(44, 62, 79)
                f.weight(-1.02 * wait, 0.65 * wait, 0.84 * wait, -0.49 * ask)
                f.head(1.28 * wait - 0.7 * ask, 0.82 * ask)
                f.hands(-0.53 * wait, 0.97 * ask, 0.75 * wait)
                f.trail = wave(7, 95, 1.31)
            default: return nil
            }
            return f
        }

        func beat(_ title: String) -> Figure? {
            var f = Figure()
            switch title {
            case "数拍起步":
                let count = hit(2, 15, 27) + hit(23, 36, 49)
                let step = hit(41, 62, 88)
                f.weight(-0.67 * count + 1.19 * step, 0.69 * count + 0.54 * release, 1.36 * step)
                f.head(-0.84 * step, 0.84 * count)
                f.hands(0.91 * count - 1.07 * step, 1.18 * step, 1.27 * count)
                f.trail = -1.04 * step
            case "反拍回身":
                let turn = hit(4, 23, 42) - hold(31, 47, 61, 83)
                let catchIt = hit(53, 69, 92)
                f.weight(1.19 * turn, 0.82 * catchIt, 0.96 * turn, 0.91 * turn)
                f.head(-0.97 * turn, -0.69 * turn + 0.59 * catchIt)
                f.hands(1.26 * turn, -1.05 * turn, 0.94 * catchIt)
                f.trim = -1.1 * turn
            case "拍掌预备":
                let spread = hit(0, 18, 34)
                let clap = hit(17, 33, 49) + hit(43, 58, 77)
                f.weight(-0.56 * spread + 0.65 * clap, 0.74 * clap, -0.57 * spread)
                f.head(0.61 * release, 0.82 * clap - 0.59 * spread)
                f.hands(1.06 * spread - 1.29 * clap, 1.03 * spread - 1.18 * clap, 1.12 * clap)
                f.breath = -0.8 * clap
            case "轻抖手指":
                let up = hold(7, 24, 65, 93)
                let flutter = wave(17, 74, 3.18)
                f.weight(-0.74 * up, 0.39 * release, 0, 0.46 * up)
                f.head(0.83 * up, 0.32 * flutter)
                f.hands(0.91 * up + 0.31 * flutter, -0.68 * up, 0.83 * flutter)
                f.trim = -0.87 * flutter
            case "左右摆肩":
                let shift = wave(0, 97, 1.89)
                let counter = wave(4, 98, 1.89, -0.18)
                f.weight(1.09 * shift, 0.41 * abs(counter), 0.66 * counter, 0.85 * shift)
                f.head(-0.91 * counter, 0.44 * shift)
                f.hands(1.21 * shift, -1.16 * shift, 0.91 * counter)
                f.trail = -1.03 * counter
            case "抢拍前倾":
                let rush = hit(4, 21, 45)
                let land = hit(22, 37, 56)
                let point = hit(37, 61, 87)
                f.weight(1.22 * rush + 0.83 * point, 1.11 * land, 1.37 * rush - 0.72 * land, 0.72 * point)
                f.head(-0.89 * point, 1.08 * land - 0.74 * point)
                f.hands(1.43 * point - 0.83 * rush, 1.09 * rush - 0.87 * point, 0.92 * point)
                f.lift = 0.015 * arc(9, 31)
            case "尾巴绕弯":
                let curve = wave(5, 95, 1.29)
                let tip = wave(10, 99, 1.29, -0.23)
                f.weight(-0.96 * curve, 0.58 * abs(tip), -0.74 * curve, 0.81 * tip)
                f.head(0.97 * tip, 0.47 * curve)
                f.hands(-0.83 * curve, 0.88 * curve, 0.57 * tip)
                f.trim = 1.26 * tip
                f.trail = 1.21 * curve
            case "收拍定格":
                let swing = hit(1, 17, 34)
                let stop = hold(18, 32, 71, 90)
                f.weight(0.84 * swing - 1.12 * stop, 0.81 * swing + 0.53 * release, -1.01 * stop, 0.78 * stop)
                f.head(-0.94 * stop, -0.8 * stop)
                f.hands(1.31 * stop - 0.95 * swing, -1.08 * stop, 1.12 * stop)
                f.trim = 0.89 * wave(22, 56, 1.33)
            default: return nil
            }
            return f
        }

        func glove(_ title: String) -> Figure? {
            var f = Figure()
            switch title {
            case "伸手带路":
                let give = hold(8, 28, 55, 74)
                let pull = hit(41, 65, 91)
                f.weight(-1.09 * give + 1.06 * pull, 0.68 * pull, -0.9 * give + 0.85 * pull)
                f.head(-0.76 * give + 0.72 * pull, -0.56 * give + 0.79 * pull)
                f.hands(1.38 * give - 1.02 * pull, -0.74 * give + 1.07 * pull, 1.02 * give - 0.91 * pull)
                f.trail = -0.82 * pull
            case "踮脚找人":
                let rise = hold(11, 32, 68, 84)
                let scan = hit(15, 31, 54) - hit(41, 64, 88)
                f.weight(-1.03 * scan, 0.72 * prep + 0.6 * release, 0.77 * rise)
                f.head(-1.09 * scan, -1.13 * rise)
                f.hands(1.23 * rise, -0.84 * scan, -0.76 * rise)
                f.lift = 0.014 * rise
            case "点头保证":
                let yes = hit(11, 28, 45) + 0.84 * hit(37, 54, 72)
                let pledge = hold(8, 23, 65, 89)
                f.weight(-0.65 * pledge, 0.64 * yes, 0.56 * pledge)
                f.head(0.45 * pledge, 1.37 * yes - 0.54 * release)
                f.hands(1.19 * pledge, -0.73 * pledge, -0.85 * yes)
                f.breath = 0.79 * pledge
            case "拍拍手套":
                let glove = hold(7, 24, 67, 93)
                let tap = hit(15, 31, 44) + hit(38, 54, 69)
                f.weight(0.69 * glove, 0.59 * tap, 0, -0.52 * tap)
                f.head(-0.71 * glove, 0.83 * tap)
                f.hands(1.1 * glove - 0.54 * tap, 1.29 * tap - 0.61 * prep, 1.23 * tap)
                f.trim = -0.91 * tap
            case "躲到一边":
                let dodge = hold(8, 27, 62, 83)
                let peek = hit(42, 66, 91)
                f.weight(-1.35 * dodge + 0.84 * peek, 1.16 * dodge, -1.18 * dodge, -0.76 * dodge)
                f.head(-0.93 * dodge + 1.19 * peek, 0.91 * dodge - 0.83 * peek)
                f.hands(-0.79 * dodge, 1.16 * dodge, -0.67 * peek)
                f.trail = 1.07 * dodge
            case "探头确认":
                let peer = hit(4, 25, 43) + 1.18 * hit(42, 66, 92)
                let duck = hit(25, 43, 59)
                f.weight(1.05 * peer - 0.67 * duck, 1.09 * duck, 0.71 * peer, 0.64 * peer)
                f.head(-1.04 * peer, -0.71 * peer + 1.06 * duck)
                f.hands(0.78 * peer, -0.77 * peer, 0.84 * duck)
            case "护盾准备":
                let guardPose = hold(12, 32, 68, 91)
                let block = hit(34, 48, 65)
                f.weight(-0.93 * guardPose + 0.72 * block, 1.21 * guardPose, 1.06 * guardPose, -0.63 * guardPose)
                f.head(-0.68 * guardPose, 0.71 * block)
                f.hands(1.19 * guardPose - 0.58 * block, 1.06 * guardPose, -1.08 * guardPose)
                f.trim = 0.86 * block
            case "低头歇脚":
                let rest = hold(15, 39, 74, 98)
                let drop = hit(25, 44, 68)
                f.weight(-0.88 * rest, 1.47 * rest, 1.26 * rest)
                f.head(0.89 * rest, 0.94 * rest + 0.71 * drop)
                f.hands(-0.94 * rest, -0.87 * rest, 0.56 * rest)
                f.breath = wave(16, 95, 1.39)
            default: return nil
            }
            return f
        }

        func sleeves(_ title: String) -> Figure? {
            var f = Figure()
            switch title {
            case "左右招手":
                let alternate = wave(3, 90, 1.87)
                let up = hold(6, 26, 63, 87)
                f.weight(-0.98 * alternate, 0.47 * abs(alternate), 0.71 * alternate)
                f.head(0.99 * alternate, 0.59 * release)
                f.hands(0.66 * up + 0.96 * alternate, 0.61 * up - 0.94 * alternate, 1.17 * wave(12, 84, 3.21))
                f.trim = -0.92 * alternate
            case "原地点步":
                let step = wave(0, 94, 2.08)
                let load = hold(4, 23, 72, 94)
                f.weight(-0.81 * step, 0.63 * (load - abs(step)), 1.41 * step)
                f.head(-0.66 * step, 0.49 * load - 0.84 * abs(step))
                f.hands(1.04 * step, -1.07 * step, 0.86 * step)
                f.lift = 0.012 * step * step
            case "双袖扬起":
                let up = hold(15, 34, 58, 83)
                let leap = arc(23, 57)
                let down = hit(55, 65, 81)
                f.weight(-0.65 * prep + 0.76 * up, 1.08 * prep + 1.17 * down, 0.97 * leap)
                f.head(0.68 * up, 0.79 * prep - 1.02 * up + 0.98 * down)
                f.hands(1.52 * up - 0.91 * prep, 1.43 * up - 0.77 * prep, 1.15 * up)
                f.lift = 0.024 * leap
                f.trim = 0.91 * up - 0.69 * down
            case "扭身回眸":
                let turn = hold(19, 37, 65, 91)
                let look = hit(7, 26, 53)
                f.weight(-1.07 * turn + 0.75 * prep, 0.71 * prep + 0.53 * release, -1.04 * turn, -0.93 * turn)
                f.head(1.08 * turn - 0.73 * look, -0.64 * look)
                f.hands(-0.89 * turn, 1.16 * turn, -0.84 * look)
                f.trail = 1.06 * turn
            case "轻摆裙边":
                let swing = wave(3, 96, 1.37)
                let lift = hold(8, 32, 71, 96)
                f.weight(-0.94 * swing, 0.56 * lift, 0.87 * swing, 0.69 * swing)
                f.head(0.84 * swing, 0.53 * lift)
                f.hands(0.89 * lift + 0.47 * swing, 0.79 * lift - 0.5 * swing, 0.78 * swing)
                f.trail = 1.15 * swing
            case "向前探看":
                let peer = hold(11, 35, 68, 91)
                let search = hit(19, 37, 55) - hit(47, 64, 81)
                f.weight(1.09 * peer, 0.91 * peer, 0.79 * peer, 0.68 * peer)
                f.head(0.68 * peer + 0.81 * search, 0.97 * peer - 0.66 * release)
                f.hands(0.72 * peer, -0.91 * peer, 0.68 * search)
                f.wind = -0.68 * peer
            case "收手窃笑":
                let hide = hold(9, 28, 64, 89)
                let laugh = wave(16, 76, 2.46)
                f.weight(-0.78 * hide, 0.61 * hide + 0.28 * laugh, -0.67 * hide)
                f.head(0.96 * hide, 0.61 * hide + 0.53 * laugh)
                f.hands(1.21 * hide + 0.29 * laugh, -0.87 * hide, -1.03 * hide)
                f.breath = 0.89 * laugh
            case "睡意点头":
                let drop = hit(6, 24, 42) + 1.22 * hit(37, 57, 79)
                let rest = hold(8, 35, 75, 98)
                f.weight(-0.71 * rest, 0.67 * rest + 0.48 * drop, 0.57 * rest)
                f.head(0.84 * rest, 1.21 * drop - 0.61 * release)
                f.hands(-0.86 * rest, -0.71 * rest, 0.63 * drop)
                f.breath = 0.86 * rest - 0.92 * drop
            default: return nil
            }
            return f
        }

        // 千夏 keeps the microphone upright while the free hand marks the beat.
        func teatime(_ title: String) -> Figure? {
            var f = Figure()
            let present = hold(7, 34, 70, 96)
            let bend = hit(18, 51, 88)
            let settle = hit(47, 74, 95)
            switch title {
            case "摇铃问好":
                let ring = wave(17, 85, 2.45)
                f.weight(-0.48 * present + 0.27 * release, 0.43 * settle)
                f.head(-0.62 * present, 0.49 * bend)
                f.hands(0.92 * present + 0.38 * ring, -0.53 * bend, 0.84 * ring)
                f.trim = 0.85 * wave(20, 94, 2.1)
            case "扶正猫耳":
                let tap = hit(14, 39, 60) + 0.52 * hit(50, 66, 78)
                f.weight(0.51 * present, -0.27 * tap, 0.07 * bend, 0.33 * tap)
                f.head(1.12 * tap - 0.46 * release, 0.67 * present)
                f.hands(-0.68 * bend, 1.19 * present, -0.92 * tap)
                f.trim = 0.84 * wave(27, 91, 1.9)
            case "托盘奉茶":
                let offer = hold(18, 46, 70, 89)
                f.weight(-0.74 * offer, 0.92 * bend, 0.82 * present, 0.51 * offer)
                f.head(-0.31 * present, 0.74 * offer - 0.51 * settle)
                f.hands(1.15 * present - 0.22 * prep, 0.65 * offer, -0.77 * present)
                f.breath = 0.35 * present - 0.57 * settle
            case "轻提裙摆":
                let lift = hold(22, 35, 72, 90)
                f.weight(0.63 * lift - 0.53 * prep, 0.62 * bend, 0.69 * settle)
                f.head(0.88 * present, 0.75 * hit(10, 27, 57) - 0.33 * bend)
                f.hands(-0.58 * lift, -0.94 * lift, 0.47 * bend)
                f.trim = 1.17 * wave(16, 93, 1.32)
            case "招手续杯":
                let waveHand = wave(21, 82, 2.12)
                f.weight(0.72 * present, 0.54 * settle, 0.35 * bend, -0.42 * present)
                f.head(-0.92 * present + 0.24 * waveHand, -0.55 * bend + 0.66 * settle)
                f.hands(-0.69 * bend, 1.09 * present + 0.47 * waveHand, -0.74 * waveHand)
            case "捧杯暖手":
                let up = hold(11, 40, 61, 87)
                f.weight(-0.42 * bend, 0.3 * up)
                f.head(0.51 * settle, 0.85 * bend - 0.46 * release)
                f.hands(0.78 * up, 0.98 * up, 0.3 * up)
                f.breath = 0.82 * hit(26, 41, 56) - 0.81 * hit(52, 68, 85)
            case "侧步点单":
                let tick = hit(20, 34, 54) + 0.74 * hit(46, 61, 84)
                f.weight(0.89 * present - 0.49 * prep, 0.5 * tick, 1.06 * present, 0.67 * bend)
                f.head(-0.74 * present, 1.05 * tick)
                f.hands(0.81 * present, 0.81 * tick, -0.75 * tick)
            case "谢幕鞠躬":
                let bow = hold(10, 43, 57, 91)
                f.weight(-0.47 * settle, 1.21 * bow - 0.36 * prep, 0.45 * bend)
                f.head(-0.55 * release, 1.17 * bow - 0.64 * release)
                f.hands(-0.93 * bow, -0.91 * bow, 0.79 * settle)
                f.trim = 0.84 * hit(50, 68, 87) - 0.68 * release
            default: return nil
            }
            return f
        }

        func microphone(_ title: String) -> Figure? {
            var f = Figure()
            switch title {
            case "抬起话筒":
                let up = hold(9, 31, 72, 94)
                let test = hit(21, 38, 53) + 0.77 * hit(48, 62, 81)
                f.weight(0.86 * up - 0.67 * prep, 0.52 * test)
                f.head(-0.72 * up, 0.82 * test - 0.61 * up)
                f.hands(1.32 * up - 0.76 * prep, 0.83 * test, 0.71 * up - 0.38 * test)
                f.breath = 0.91 * up - 0.65 * test
            case "耳机监听":
                let cup = hold(7, 26, 69, 91)
                let listen = hit(18, 41, 66)
                f.weight(-0.92 * cup, 0.58 * listen, 0, -0.66 * listen)
                f.head(-1.21 * cup + 0.57 * release, 0.81 * listen - 0.44 * release)
                f.hands(1.04 * cup, -0.88 * listen, -0.96 * cup)
                f.trim = 0.89 * wave(20, 89, 1.92)
            case "点头打拍":
                let nod = hit(2, 18, 34) + hit(28, 44, 60) + hit(54, 70, 88)
                let count = wave(3, 94, 1.53)
                f.weight(0.67 * count, 0.74 * nod, 0.61 * count)
                f.head(-0.63 * count, 1.06 * nod - 0.51 * release)
                f.hands(0.57 * nod, -0.93 * nod + 0.51 * count, -0.81 * nod)
                f.trim = 0.91 * nod
            case "侧身应援":
                let cheer = hold(14, 32, 67, 86)
                let pump = hit(14, 33, 47) + hit(43, 62, 79)
                f.weight(1.18 * cheer - 0.61 * prep, 0.72 * prep + 0.68 * release, 0.86 * cheer, 0.73 * cheer)
                f.head(-0.83 * cheer, -0.88 * pump)
                f.hands(0.94 * cheer, 1.46 * pump - 0.67 * prep, 0.74 * cheer)
                f.lift = 0.017 * (arc(23, 44) + arc(51, 74))
                f.trail = -0.91 * cheer
            case "前倾喊话":
                let call = hold(13, 32, 55, 78)
                let echo = hit(54, 72, 94)
                f.weight(-1.18 * call + 0.78 * echo, 0.98 * call, -0.93 * call, -0.79 * call)
                f.head(-0.63 * call, 0.76 * call - 0.89 * echo)
                f.hands(1.24 * call - 0.47 * echo, -1.07 * call + 0.78 * echo, 0.86 * call)
                f.breath = 1.21 * prep - 0.84 * call
            case "两拍摇摆":
                let sway = hit(3, 26, 49) - hit(40, 62, 86)
                let up = hold(5, 24, 66, 87)
                f.weight(1.28 * sway, 0.61 * abs(sway), 0.91 * sway, 0.64 * sway)
                f.head(-1.04 * sway, -0.61 * up + 0.57 * release)
                f.hands(0.78 * up + 0.42 * sway, -1.17 * sway, 0.83 * sway)
                f.trail = -1.12 * sway
            case "拽好背带":
                let grab = hold(8, 25, 62, 87)
                let pull = hit(19, 35, 49) + 0.72 * hit(47, 58, 74)
                f.weight(0.78 * grab - 0.91 * pull, 0.84 * pull, 0.68 * grab)
                f.head(0.59 * grab, 0.95 * pull - 0.57 * release)
                f.hands(0.76 * grab, -1.19 * pull + 0.59 * grab, -0.96 * pull)
                f.trim = 1.17 * pull - 0.72 * release
            case "谢谢观众":
                let up = hit(0, 19, 39)
                let bow = hold(23, 45, 61, 86)
                f.weight(0.77 * up - 0.56 * bow, 1.12 * bow, 0.68 * bow)
                f.head(-0.59 * up, -0.72 * up + 1.61 * bow - 0.41 * release)
                f.hands(1.01 * up - 0.76 * bow, 1.33 * up - 0.91 * bow, 0.84 * up)
                f.trim = -0.97 * bow
            default: return nil
            }
            return f
        }

        func highFive(_ title: String) -> Figure? {
            var f = Figure()
            switch title {
            case "伸手问好":
                let reach = hold(8, 27, 68, 89)
                let waveHand = wave(16, 81, 2.49)
                f.weight(1.01 * reach - 0.63 * prep, 0.54 * prep + 0.48 * release, 0.74 * reach)
                f.head(0.93 * reach, 0.64 * prep - 0.59 * reach)
                f.hands(1.18 * reach + 0.47 * waveHand, -0.78 * reach, 1.31 * waveHand)
                f.trim = -0.69 * waveHand
            case "空中击拍":
                let leap = arc(21, 57)
                let slap = hit(23, 39, 52)
                let land = hit(55, 66, 81)
                f.weight(-0.76 * prep + 1.16 * leap, 1.14 * prep + 1.26 * land, -1.32 * leap)
                f.head(-0.86 * leap, 0.79 * prep - 1.01 * slap + 0.98 * land)
                f.hands(1.71 * slap - 0.94 * prep, -0.91 * slap + 0.76 * land, -1.24 * slap + 0.75 * land)
                f.lift = 0.029 * leap
                f.wind = -0.8 * leap
            case "顺拍踏步":
                let stride = wave(1, 96, 1.76)
                let press = wave(4, 93, 1.76, 0.21)
                f.weight(0.97 * stride, 0.74 * abs(press), 1.39 * stride, -0.61 * stride)
                f.head(-0.83 * stride, 0.68 * press)
                f.hands(-1.19 * stride, 1.12 * stride, 0.91 * press)
                f.lift = 0.011 * stride * stride
            case "跟随节奏":
                let pulse = wave(3, 94, 2.12)
                let drift = wave(0, 98, 1.13)
                f.weight(1.09 * drift, 0.54 * abs(pulse), 0.69 * pulse, 0.71 * drift)
                f.head(-0.98 * drift, 0.81 * pulse)
                f.hands(0.87 * pulse + 0.52 * drift, -0.91 * pulse, 1.07 * pulse)
                f.trail = -0.89 * drift
            case "撩起马尾":
                let comb = hold(9, 28, 53, 76)
                let flip = hit(32, 54, 71)
                let tail = hit(49, 68, 94)
                f.weight(-0.92 * comb + 0.76 * flip, 0.56 * prep, 0, -0.71 * comb)
                f.head(0.91 * comb - 0.81 * tail, -0.72 * flip)
                f.hands(-0.78 * comb, 1.21 * comb - 0.68 * tail, -0.79 * flip)
                f.wind = 1.13 * flip - 0.91 * tail
                f.trim = -1.14 * tail
            case "掌心向上":
                let open = hold(11, 32, 69, 91)
                let flip = hit(17, 38, 56)
                let ask = hit(47, 66, 84)
                f.weight(0.96 * open - 0.54 * prep, 0.46 * ask, 0.71 * open)
                f.head(0.81 * open, -0.73 * flip + 0.78 * ask)
                f.hands(1.28 * open - 0.57 * ask, -0.76 * open, 1.28 * flip - 0.77 * ask)
                f.trim = -0.84 * flip
            case "转身抛笑":
                let turn = hit(0, 19, 37) - hold(21, 41, 59, 83)
                let toss = hit(33, 54, 76)
                f.weight(-1.14 * turn, 0.63 * prep + 0.68 * release, -1.14 * turn, -0.88 * turn)
                f.head(0.97 * turn, -0.84 * toss + 0.49 * release)
                f.hands(1.31 * toss, 0.97 * turn, 1.17 * toss)
                f.trail = 1.07 * turn
            case "收工鞠躬":
                let cheer = hit(0, 16, 34)
                let bow = hold(19, 38, 61, 84)
                f.weight(-0.74 * cheer + 0.54 * bow, 1.19 * bow, -0.77 * bow)
                f.head(0.61 * cheer, -0.68 * cheer + 1.69 * bow - 0.46 * release)
                f.hands(1.08 * cheer - 0.97 * bow, 1.17 * cheer - 0.88 * bow, 0.74 * bow)
                f.wind = -0.74 * bow + 0.51 * release
            default: return nil
            }
            return f
        }
    }
}
