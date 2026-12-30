import MetalKit
import simd

private let rad = Double.pi / 180
private typealias P = WalkPoint

/// A bone maps the artist's two joint marks to two solved positions. Stretch
/// is along the bone only. A long stride must not change the width of a boot.
private struct Bone {
    let x, y, t: P
    init(_ a: P, _ b: P, _ angle: Double, _ scale: Double = 1, mirror: Bool = false) {
        x = P(mirror ? -scale : scale, 0).rotated(angle)
        y = P(0, scale).rotated(angle)
        t = b - x * a.x - y * a.y
    }
    init(_ a: P, _ b: P, from: P, to: P, width: Double) {
        let rest = b - a
        let axis = to - from
        let f = rest / max(1, simd_length_squared(rest))
        let normal = simd_normalize(axis)
        let side = P(-normal.y, normal.x) * width
        let k = simd_normalize(rest)
        x = axis * f.x - side * k.y
        y = axis * f.y + side * k.x
        t = from - x * a.x - y * a.y
    }
    func map(_ p: P) -> P { t + x * p.x + y * p.y }
    func inverse(_ position: P) -> P {
        let delta = position - t
        let det = x.x * y.y - x.y * y.x
        guard abs(det) > 1e-8 else { return P(repeating: -1e6) }
        return P(delta.x * y.y - delta.y * y.x, delta.y * x.x - delta.x * x.y) / det
    }
    var floats: [Double] { [x.x, x.y, y.x, y.y, t.x, t.y, 0, 0] }
}
private struct Segment {
    let id, order: Int
    let kind: Double
    let base: Bone
    var second: Bone? = nil
    var third: Bone? = nil
    var shadow = 1.0
    var weights = [0.0, 0.0, 1.0, 1.0]
    var trail = [0.0, 0.0, 0.0, 0.0]

    func covers(_ q: P, in sprite: WalkSprite) -> Bool {
        var p = base.inverse(q)
        if kind == 0 {
            // Undo the same trailing motion as the vertex program.
            for _ in 0..<2 {
                let t = simd_distance(p, weights.walkPoint(0)) / max(1, weights[2])
                p = base.inverse(q - trail.walkPoint(0) * softEdge((t - 0.14) / 0.86))
            }
            return sprite.contains(p)
        }
        if kind == 1 {
            if p.y < weights[0], let second { p = second.inverse(q) }
            return sprite.contains(p)
        }
        // Ignore rear accessories covered by a nearer arm or foot.
        if p.y < weights[0] + 2 && sprite.contains(p) { return true }
        if let middle = second?.inverse(q),
            middle.y >= weights[0] - 2 && middle.y <= weights[1] + 2 && sprite.contains(middle)
        {
            return true
        }
        if let last = third?.inverse(q), last.y >= weights[1] - 2 && sprite.contains(last) { return true }
        return false
    }
}

struct WalkFrame {
    let art: WalkArt
    let clock: WalkClock
    let direction: Double
    var alpha: Double
    var compensation: Double = 0
    var desktop = false
    static let floor = 0.954
    static func height(_ size: CGSize) -> Double { size.height * DesktopProjection.art }
    private var floorLine: Double { desktop ? DesktopProjection.floor : Self.floor }
    private func onStage(_ size: CGSize) -> Double {
        // A fixed-size preview has no transparent margin beyond the image.
        // Leave room for the high wing tips over the entire walking cycle.
        desktop ? DesktopProjection.drawingHeight(size.height) : min(size.height * 0.887, size.width * 1.09)
    }

    // Both feet use the same floor. The heel and then the toe are successive
    // pivots; a planted supporting foot is stationary in screen coordinates.
    func ankle(_ front: Bool) -> WalkPoint {
        let rig = art.rig
        let foot = clock.foot(front)
        let pins = rig.legs[front ? 1 : 0]
        let ankle = pins.walkPoint(5)
        let pivot = P(foot.pitch > 0 ? pins[9] : pins[7], pins[8])
        let offset = (pivot - ankle) * rig.size[2]
        let base = P(foot.x + (front ? 1 : -1) * rig.height * 0.009 + offset.x, -foot.rise)
        return base - offset.rotated(foot.pitch)
    }

    private func skeleton() -> [Segment] {
        let r = art.rig
        let g = clock.style
        let h = r.height
        let phase = clock.phase * Double.pi
        let effort = clock.effort
        let echo = sin(phase - 1.09) * effort
        let pulse = sin(2 * phase - 0.67) * effort
        let roll = (g.lean * effort + g.sway * echo) * rad
        let rise = (0.009 + g.clearance * 0.104) * h
        let back = ankle(false)
        let near = ankle(true)
        let dx = h * 0.006 * clock.leading
        let length = (r.length - ((r.legs[0][8] - r.legs[0][6]) + (r.legs[1][8] - r.legs[1][6])) * 0.5 * r.size[2])
        // Lower the pelvis enough to reach the farther foot while avoiding
        // a fully straight knee at the instant of weight transfer.
        var y = -r.length + h * 0.005 + rise * (clock.beat + effort) * 0.5
        for foot in [back, near] {
            let reach = sqrt(max(1, pow(length * 0.998, 2) - pow(foot.x - dx, 2)))
            y = max(y, foot.y - reach)
        }
        let hip = P(dx, y)
        let body = Bone(r.hip, hip, roll)
        let nod = rad * (0.73 * g.sway * pulse - g.lean * 0.42 * effort)
        let head = Bone(r.neck, body.map(r.neck), roll + nod)
        let follow = h * 0.012 * g.follow
        var pieces = [
            Segment(
                id: Int(r.body[0]), order: 4, kind: 1, base: body, second: head,
                weights: [r.neck.y, r.hip.y, r.body[12], r.body[13]],
                trail: [
                    -follow * (0.6 * effort + 0.55 * echo), follow * pulse,
                    -follow * (0.56 * effort + 0.7 * echo), -follow * 0.48 * pulse,
                ])
        ]
        var palm = P.zero
        let handheld = r.extras.first { $0.values[3] == 0 && $0.values[4] == 0 }?.kind
        for i in 0..<2 {
            let front = i == 1
            let foot = clock.foot(front)
            let ankle = front ? near : back
            let leg = r.legs[i]
            let a = leg.walkPoint(1)
            let b = leg.walkPoint(3)
            let c = leg.walkPoint(5)
            let upper = length * 0.475
            let lower = length - upper
            let line = ankle - hip
            let dist = max(1, simd_length(line))
            let along = (upper * upper - lower * lower + dist * dist) / (2 * dist)
            let bend = sqrt(max(0, upper * upper - along * along))
            let knee = hip + (line * along + P(line.y, -line.x) * bend) / dist
            let width = r.size[2]
            pieces.append(
                Segment(
                    id: Int(leg[0]), order: front ? 3 : 2, kind: 2,
                    base: Bone(a, b, from: hip, to: knee, width: width),
                    second: Bone(b, c, from: knee, to: ankle, width: width),
                    third: Bone(c, ankle, foot.pitch, width), shadow: front ? 1 : 0.81,
                    weights: [b.y, c.y, 30, 19]))
            let arm = r.arms[i]
            let shoulder = body.map(r.shoulder) + P(front ? 0 : h * 0.036, 0)
            var swing = g.swing * (front ? 1 : -1) * (0.86 * clock.leading + 0.14 * echo)
            var flex = g.bend * (0.41 + effort * 0.59)
            if front {
                switch handheld {
                case "lance":
                    swing = 6 + swing * 0.22
                    flex = 64 + 4 * echo
                case "shield":
                    swing = 1 + swing * 0.42
                    flex = 43 + 6 * echo
                case "megaphone":
                    swing = 4 + swing * 0.45
                    flex = 56 + 7 * echo
                case "brush", "baton":
                    swing *= 0.72
                    flex += 12
                default: break
                }
                if art.key == "刀鞘" || art.key == "剑柄" {
                    swing *= 0.61
                    flex += 8
                }
            }
            let l = r.size[1]
            let angle = (swing + flex * 0.31) * rad
            let elbow = shoulder + P(0, l * 0.402).rotated(angle)
            let wrist = elbow + P(0, l * 0.358).rotated(angle - flex * rad)
            let rotation = angle - flex * rad + (front ? 1 : -1) * echo * 0.073
            let s = arm.walkPoint(1)
            let e = arm.walkPoint(3)
            let w = arm.walkPoint(5)
            let f = arm.walkPoint(7)
            let hand = Bone(
                w, wrist, rotation + Double.pi * 0.5 - (f - w).angle, min(1.38, l * 0.24 / max(1, simd_distance(w, f))))
            if front { palm = hand.map(w + (f - w) * 0.42) }
            pieces.append(
                Segment(
                    id: Int(arm[0]), order: front ? 6 : 1, kind: 2,
                    base: Bone(s, e, from: shoulder, to: elbow, width: r.size[3]),
                    second: Bone(e, w, from: elbow, to: wrist, width: r.size[3]),
                    third: hand, shadow: front ? 1 : 0.83, weights: [e.y, w.y, 24, 14]))
        }
        for extra in r.extras {
            let v = extra.values
            let pin = v.walkPoint(1)
            let fixed = v.walkPoint(3)
            var anchor = fixed == .zero ? palm : (fixed.y < r.neck.y ? head : body).map(fixed)
            var angle = v[6]
            var flex = 0.0
            switch extra.kind {
            case "bird":
                anchor = body.map(r.shoulder) + P(-h * 0.107, -h * 0.055)
                angle += 3.7 * echo
            case "wing":
                angle += (art.key == "夜翼" ? 3.8 : 7.4) * echo + 2 * pulse
                flex = 1
            case "ribbon", "tail", "cape", "coat":
                angle += g.follow * (echo * 3.8 + 4.3 * effort)
                flex = 1.26
            case "sword": angle += 2.6 * echo + 1.5 * pulse
            case "lance": angle += 2.4 * echo
            case "shield": angle += 6.1 * echo
            case "brush", "baton", "megaphone": angle += 8.8 * echo + 1.4 * pulse
            case "bell", "glasses", "tassel": angle += 12 * echo
            default: angle += 2.1 * echo
            }
            let mirror = extra.kind == "coat"
            let tr = Bone(pin, anchor, angle * rad + roll * 0.56, v[5], mirror: mirror)
            pieces.append(
                Segment(
                    id: Int(v[0]), order: Int(v[7]), kind: 0, base: tr,
                    weights: [pin.x, pin.y, 0.34 * h, 0],
                    trail: [-flex * follow * echo, flex * follow * pulse, 0, 0]))
        }
        return pieces.sorted { $0.order < $1.order }
    }
    func draw(_ enc: MTLRenderCommandEncoder, _ width: Int, _ height: Int, _ pose: Pose) {
        let pipe = WalkPipeline.shared
        guard let state = pipe.state, let grid = pipe.grid else { return }
        enc.setRenderPipelineState(state)
        let size = CGSize(width: width, height: height)
        let rig = art.rig
        let scale = onStage(size) / rig.height
        let origin = 0.5 + (direction * rig.size[4] + compensation) * onStage(size) / size.width
        let b = rig.body
        for part in skeleton() {
            guard let sprite = art.images[part.id] else { continue }
            var data: [Double] = [
                sprite.origin.x, sprite.origin.y, sprite.extent.x, sprite.extent.y,
                direction * scale / size.width, scale / size.height, origin, floorLine, part.kind, part.shadow, alpha,
                0,
            ]
            data += part.weights
            data += part.base.floats
            data += (part.second ?? part.base).floats
            data += (part.third ?? part.base).floats
            data += part.trail
            data += [b[9], b[10], pose.speech, 0, b[7], b[8], b[11], pose.blink]
            data.map(Float.init).withUnsafeBytes {
                enc.setVertexBytes($0.baseAddress!, length: $0.count, index: 0)
                enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0)
            }
            enc.setFragmentTexture(sprite.texture, index: 0)
            enc.drawIndexedPrimitives(
                type: .triangle, indexCount: WalkPipeline.count, indexType: .uint16,
                indexBuffer: grid, indexBufferOffset: 0)
        }
    }
    #if WALK_TEST
        func testPoint(_ pin: WalkPoint, image: Int, in size: CGSize) -> CGPoint {
            let part = skeleton().first { $0.id == image }!
            var q = part.base.map(pin)
            if part.kind == 0 {
                let d = simd_distance(pin, part.weights.walkPoint(0)) / part.weights[2]
                q += part.trail.walkPoint(0) * softEdge((d - 0.14) / 0.86)
            } else if part.kind == 2, pin.y > part.weights[1] {
                q = part.third!.map(pin)
            }
            let scale = onStage(size) / art.rig.height
            let x = direction * (q.x + art.rig.height * art.rig.size[4]) + compensation * art.rig.height
            return CGPoint(x: 0.5 + x * scale / size.width, y: floorLine + q.y * scale / size.height)
        }
    #endif
    func zone(_ p: CGPoint, in size: CGSize, bound: Bool) -> String {
        let scale = onStage(size) / art.rig.height
        let x = (p.x - 0.5) * size.width / scale - art.rig.height * (direction * art.rig.size[4] + compensation)
        let local = P(direction * x, (p.y - floorLine) * size.height / scale)
        let parts = skeleton()
        let body = parts.first { $0.kind == 1 }!
        let eye = (body.second ?? body.base).map(art.rig.eye)
        let d = (local - eye) / art.rig.height
        if abs(d.x + 0.031) < 0.099 && d.y < 0.07 {
            return d.y < -0.022 ? "头部" : "脸部"
        }
        for part in parts.reversed() {
            guard let sprite = art.images[part.id], part.covers(local, in: sprite) else { continue }
            guard part.kind == 0 else { return "身体" }
            if bound { return "道具" }
            if art.rig.extras.contains(where: { Int($0.values[0]) == part.id && $0.kind == "wing" }) {
                return direction > 0 ? "左翼" : "右翼"
            }
            return "衣装"
        }
        return "身体"
    }
}
