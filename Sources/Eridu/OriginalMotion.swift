import AppKit

/// Coordinates are relative to the original art, independent of desktop zoom.
/// A missing calibration disables facial edits, including on newly imported art.
struct PortraitRig {
    let constants: [Float]
    let center: CGPoint
    init?(_ name: String) {
        let variant = Wardrobe.choice(name)
        if variant.staticOnly { return nil }
        let plume = PlumeRig.forLook(name, variant)
        let sheet = PlumeRig.usingSheet(name, variant)
        let url = lookAsset(name, sheet ? "outfit.json" : variant.rigFile)
        guard let db: [String: [Double]] = plume?.landmarks ?? loadJSON(url) else { return nil }
        var values = [Double]()
        for (key, count) in [
            ("left", 6), ("right", 6), ("mouth", 5), ("neck", 4), ("arm", 4), ("hair", 4),
            ("legs", 4), ("ear", 4), ("gains", 4),
        ] {
            guard let v = db[key], v.count == count, v.allSatisfy({ $0.isFinite && abs($0) < 4096 }) else { return nil }
            values += v
        }
        guard let neck = db["neck"], let hair = db["hair"], let lips = db["mouth"],
            let left = db["left"], let right = db["right"], neck[2] > 5, neck[3] > 5, hair[2] > 1, hair[3] > 1,
            lips[2] > 0.25, left[2] > left[0], db["gains"]!.allSatisfy({ (0...2).contains($0) })
        else { return nil }
        let last = right[2] > right[0] ? right : left
        center = CGPoint(x: (left[0] + last[2]) * 0.5, y: (left[1] + last[3]) * 0.5)
        values[15] *= .pi / 180
        values += [
            plume != nil ? 2 : (name == "蕾米埃尔" && variant.detail != "羽尖" ? 1 : 0), name == "星见雅" || name == "叶瞬光" ? 1 : 0,
            name == "千夏" ? 1 : 0,
        ]
        let hands: [Double]? = sheet ? [320,340,315,454,235,427,280,669,215,92,0.65,0] : variant.stage?.rig
        values += plume?.supplementary ?? hands ?? [160, 120, 160, 120, 200, 180, 200, 180, 200, 120, 0, 0]
        values.append(variant.detail == "夜翼" && variant.file == "月影余响.png" ? 1 : 0)
        constants = values.map(Float.init)
    }
}

/// Analytic solution of a critically damped spring. No overshoot on wake or at 8 fps.
private struct Joint {
    var x = 0.0, rate = 0.0
    mutating func follow(_ target: Double, _ frequency: Double, _ dt: Double) -> Double {
        let e = exp(-frequency * dt)
        let d = x - target
        let v = (rate + frequency * d) * dt
        rate = (rate - frequency * v) * e
        x = target + (d + v) * e
        return x
    }
}

struct PortraitMotion {
    private var eyeX = Joint(), eyeY = Joint(), neck = Joint(), chin = Joint(), body = Joint(), arm = Joint()
    private var tips = Joint(), ears = Joint(), hips = Joint(), cheek = Joint(), eyelids = Joint(), mouth = Joint()
    private var grin = Joint(), brow = Joint(), weight = Joint(), pitch = Joint(), breath = Joint()
    private var glance = CGPoint.zero
    private var nextLook = 0.0, nextBlink = 0.0, secondBlink = false, nextEar = 0.0
    private var epoch = 0.0, phase = 0.0, steps = 0.0, lastSpeed = 0.0
    private var lastAction = ""
    private var awake = 0.0
    private(set) var speech = 0.0
    func fast(_ now: Double) -> Bool {
        now < awake || (now >= nextBlink - 0.14 && now < nextBlink + 0.61) || speech > 0.015
    }
    private func ease(_ a: Double, _ b: Double, _ t: Double) -> Double {
        let u = max(0, min(1, (t - a) / (b - a)))
        return u * u * (3 - 2 * u)
    }
    private func cap(_ v: Double) -> Double { max(-1, min(1, v)) }

    mutating func sample(
        _ now: Double, dt: Double, elapsed: Double, duration: Double,
        action: String, option: PetOptions, name: String, pointer: CGPoint?, speed: Double,
        moving: Bool, level: Double, gentle: Bool, fps: Int
    ) -> Pose {
        if epoch == 0 {
            epoch = now
            phase = Double.random(in: 0...6)
            nextLook = now + 1.2
            nextBlink = now + Double.random(in: 1.1...3.6)
            nextEar = now + Double.random(in: 2...6)
        }
        let t = now - epoch
        let a = max(0, elapsed)
        let d = min(0.2, max(dt, 0.001))
        let energy = option.levels[0]
        let scale = option.motionScale
        let quiet = gentle && action.isEmpty
        let intensity = scale * (quiet ? 0.43 : 1)
        if lastAction != action {
            awake = now + 0.52
            lastAction = action
            if action == "害羞" || action == "气鼓鼓" { nextBlink = now + 0.07 }
        }
        let sleep = ["睡觉", "装死"].contains(action) || (action == "练习" && ["星见雅", "仪玄"].contains(name))
        let tired = ["打瞌睡", "困倦", "疲惫", "打哈欠"].contains(action)
        let listening = pointer != nil && option.eyeTracking && !sleep
        if now >= nextLook {
            nextLook = now + Double.random(in: 1.5...4.8)
            glance =
                Bool.random() ? .zero : CGPoint(x: Double.random(in: -0.58...0.58), y: Double.random(in: -0.17...0.32))
            if !listening && !quiet { awake = now + 0.44 }
        }
        if now >= nextBlink + 0.26 / max(0.3, min(1, Double(fps) / 22)) {
            let pair = !secondBlink && !sleep && Double.random(in: 0...1) < 0.13
            nextBlink = now + (pair ? 0.075 : Double.random(in: 2.3...6.3))
            secondBlink = pair
        }
        if now >= nextEar + 0.55 { nextEar = now + Double.random(in: 4...11) }
        let blinkAge = (now - nextBlink) * min(1, Double(fps) / 22)
        let blink = ease(0, 0.074, blinkAge) * (1 - ease(0.109, 0.243, blinkAge))
        let end = duration > 0.7 ? 1 - ease(duration - 0.25, duration, a) : 1
        let beat = sin(a * 5.7)
        var look = listening ? pointer! : CGPoint(x: glance.x * intensity, y: glance.y * intensity)
        var roll = 0.0
        var nod = 0.0
        var shoulder = 0.0
        var smile = 0.0
        var eyes = 0.0
        var brows = 0.0
        var tint = 0.0
        var shift = 0.0
        var jaw = 0.0
        var dip = 0.0
        var hop = 0.0
        switch action {
        case "左右观察":
            look = CGPoint(x: a < 0.38 ? 0 : a < 1.65 ? -0.87 : a < 3.25 ? 0.90 : 0, y: -0.05)
            roll = look.x * 0.4
        case "挥手", "出场", "欢迎", "告别":
            shoulder = (0.50 + 0.46 * sin(a * 10 - 1)) * end
            smile = 0.56
            eyes = 0.13
            roll = 0.38
            nod = 0.55 * exp(-pow((a - 0.31) / 0.18, 2))
        case "伸懒腰":
            shoulder = 0.9
            roll = -0.6
            nod = -0.72
            eyes = 0.92
            shift = -0.45
        case "敲笔":
            shoulder = sin(min(1, a / 0.2) * .pi) * 1.25
            nod = shoulder * 0.36
            look = CGPoint(x: 0.48, y: 0.45)
        case "文件", "专注", "练习":
            shoulder = 0.32 + 0.13 * beat
            nod = 0.48
            eyes = 0.18
            look = CGPoint(x: 0.32, y: 0.62)
        case "害羞", "脸红":
            roll = -0.83
            nod = 0.59
            look = CGPoint(x: -0.55, y: 0.5)
            tint = 0.95
            smile = 0.47
            eyes = 0.26
        case "气鼓鼓", "傲娇", "生气", "黑线":
            look = CGPoint(x: a < 0.42 ? 0.1 : 0.68, y: -0.12)
            roll = 0.69
            nod = -0.41
            shoulder = 0.31
            tint = 0.65
            eyes = 0.28
            smile = -0.78
            brows = 0.9
            shift = 0.4
        case "委屈", "流泪", "失败":
            brows = -0.9
            eyes = 0.23
            nod = 0.61
            smile = -0.85
            look.y = 0.64
        case "偷看", "坏笑", "得意", "问号脸":
            roll = 0.86
            shift = 0.58
            eyes = 0.19
            smile = 0.66
            nod = -0.11
        case "惊讶", "震惊", "拎起", "豆豆眼", "灵魂出窍":
            roll = -0.46
            eyes = -0.75
            nod = -0.64
            jaw = 0.53
            brows = -0.18
        case "晕乎乎":
            roll = sin(a * 7)
            shift = sin(a * 7 - 0.6)
            look = CGPoint(x: cos(a * 5), y: sin(a * 5))
        case "跳跃", "成功", "开心", "兴奋", "大笑", "微笑", "星星眼":
            smile = 0.92
            shoulder = 0.5 + beat * 0.22
            roll = -0.44
            nod = -0.28
            eyes = action == "大笑" ? 0.99 : action == "微笑" ? 0.27 : 0.17
            if action == "大笑" { jaw = 0.62 + 0.14 * beat }
        case "坐下", "落地":
            dip = action == "坐下" ? 0.82 : exp(-pow((a - 0.08) / 0.07, 2))
            nod = dip * 0.6
        case "发呆", "无语", "石化":
            eyes = 0.35
            look = CGPoint(x: 0.04, y: -0.24)
        default: break
        }
        if sleep || tired {
            let wave = pow(0.5 - 0.5 * cos(a * 2.6), 2)
            eyes = sleep ? 1 : 0.32 + 0.68 * wave
            nod = sleep ? 0.75 : wave
            dip = sleep ? 0.68 : 0.16
            roll = -0.59
            look = .zero
            if action == "打哈欠" { jaw = wave }
        }
        if ["跳跃", "开心", "兴奋", "成功", "惊讶"].contains(action) {
            let flight = (a - 0.13) / 0.4
            if flight > 0 && flight < 1 { hop = 4 * flight * (1 - flight) * (action == "跳跃" ? 0.033 : 0.016) }
            dip = 0.51 * exp(-pow((a - 0.086) / 0.05, 2)) + 0.68 * exp(-pow((a - 0.551) / 0.061, 2))
        }
        let gait = moving || action == "行走" || action == "奔跑"
        let stride = weight.follow(gait ? 1 : 0, 19, d)
        steps += (action == "奔跑" ? 15 : 9.5) * d
        let walk = stride * sin(steps)
        let drag = cap(speed / 720)
        phase += d * (1.18 + 0.38 * energy + 0.08 * sin(t * 0.6)) * (sleep ? 0.66 : 1)
        let resp = sin(phase) + 0.085 * sin(2 * phase - 0.62)
        let x = eyeX.follow(cap(look.x), 34, d)
        let y = eyeY.follow(cap(look.y), 33, d)
        let tilt = neck.follow(roll * end + x * 0.38 + drag * 0.68 + 0.14 * sin(t * 0.97 + phase * 0.12), 11, d)
        let lift = chin.follow(nod * end + y * 0.26 - 0.13 * resp, 14, d)
        let sway = body.follow(shift * end + drag * 0.95 + x * 0.21 + 0.13 * sin(phase * 0.57) + walk * 0.28, 9, d)
        let lag = tips.follow(
            cap(0.26 * sin(phase - 0.76) + 0.12 * sin(phase * 1.48) - 0.6 * drag - 0.5 * sway - 0.14 * neck.rate), 7, d)
        let flick = max(0, now - nextEar)
        let flicker = exp(-flick * 7) * sin(flick * 19) + (action == "害羞" ? exp(-a * 4) * sin(a * 19) : 0)
        let close = eyelids.follow(eyes * end, sleep || tired ? 9 : 18, d)
        let open = option.lipSync ? level : 0
        speech = mouth.follow(max(jaw * end, open), open > speech ? 39 : 22, d)
        var p = Pose()
        p.time = t.truncatingRemainder(dividingBy: 1200)
        p.breath = breath.follow(resp, 15, d) * intensity
        p.lean = sway * intensity
        p.arm = arm.follow(shoulder * end + walk * 0.28, action == "敲笔" ? 36 : 17, d) * scale
        p.walk = walk * scale
        p.hop = (hop + abs(walk) * 0.008) * min(1, scale)
        p.ears = ears.follow(0.15 * resp + flicker * 1.85 - tilt * 0.23, 19, d) * intensity
        p.hair = lag * intensity
        p.seat = hips.follow(dip, action == "落地" || hop > 0 ? 37 : 19, d) * scale
        p.gaze = CGPoint(x: x, y: y)
        p.blink = max(blink, min(1, max(0, close)))
        p.widen = max(0, -close) * scale
        p.brows = brow.follow(brows * end, 16, d) * scale
        p.roll = tilt * intensity
        p.nod = lift * intensity
        p.smile = grin.follow(smile * end, 15, d) * scale
        p.speech = speech
        p.blush = cheek.follow(tint * end, 9, d) * (0.35 + 0.65 * option.levels[4])
        p.trail = pitch.follow(cap((lastSpeed - drag) * 1.5 + drag), 12, d) * scale
        lastSpeed = drag
        return p
    }
}
