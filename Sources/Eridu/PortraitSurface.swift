import Foundation
import simd

/// Inverse map in illustration pixels. Bind once per costume; evaluate from
/// rest on every frame, including seeks, skipped ticks and interrupted takes.
/// Unlike serial pixel warps a sleeve never becomes input to the face rig.
struct PortraitSurface {
    typealias Point = SIMD2<Float>
    private struct Bind {
        let p: Point
        let head, arm, wrist, other, hair, ear, trim, fringe, pelvis, knee: Float
        let support, torso, ankle, leg, side, freedom: Float
    }
    let columns: Int
    let rows: Int
    let pitch: Point
    private let bind: [Bind]
    private let h: Float
    private let neck, head, hip, elbow, wrist, second, ornament, earRoot, gain: Point
    private let armSide, otherSide, clothGain, earGain: Float

    init(_ rig: PortraitRig, height: Double) {
        let k = rig.constants
        func at(_ i: Int) -> Point { Point(k[i], k[i+1]) }
        let h = Float(height)
        let radius = at(19)
        let n = at(17), hip = at(29), knee = at(31)
        let center = at(12) - Point(0, radius.y * 0.27)
        let hand = at(23), elbow = at(21), other = at(44), fingers = at(46)
        self.h = h
        self.hip = hip
        neck = n
        head = radius
        self.elbow = elbow
        wrist = elbow + (hand-elbow) * 0.73
        second = other
        earRoot = at(33)
        ornament = at(48)
        gain = at(37)
        clothGain = k[39]
        earGain = k[41] > 0.5 ? 0 : k[40]
        armSide = hand.x < elbow.x ? -1 : 1
        otherSide = fingers.x < other.x ? -1 : 1
        let cols = max(21, min(37, Int(400 / max(10, radius.x * 0.24)) + 1))
        let rows = min(78, max(18, Int((h * Float(cols - 1) / 400).rounded()) + 1))
        let spacing = Point(400/Float(cols-1), h/Float(rows-1))
        columns = cols
        self.rows = rows
        pitch = spacing
        func ramp(_ a: Float, _ b: Float, _ v: Float) -> Float {
            let u = min(1, max(0, (v-a)/max(0.01, b-a)))
            return u*u*(3-2*u)
        }
        func bell(_ d: Point, _ r: Point) -> Float {
            let q = d / r
            return exp(-simd_dot(q,q))
        }
        func influence(_ p: Point, _ a: Point, _ b: Point, _ w: Float) -> Float {
            let axis = b-a
            let t = max(0, min(1, simd_dot(p-a, axis) / max(1, simd_length_squared(axis))))
            let r = simd_length(p-a-axis*t) / w
            return (1-ramp(0.38, 1.60, r)) * (0.34+0.66*ramp(0,0.68,t))
        }
        var nodes: [Bind] = []
        nodes.reserveCapacity(cols*rows)
        for j in 0..<rows {
            for i in 0..<cols {
                let p = Point(Float(i), Float(j)) * spacing
                let d = simd_length((p-center) / radius)
                let skull = 1-ramp(0.84, 1.86, d)
                let free = ramp(0.79, 1.57, d)
                let support = 1-ramp(hip.y, h*0.96, p.y)
                let torso = 1-ramp(n.y+radius.y*0.36, hip.y+radius.y*0.7, p.y)
                let a = influence(p,elbow,hand,max(radius.x*0.64,simd_distance(hand,elbow)*0.73))
                let b = influence(p,other,fingers,max(radius.x*0.66,simd_distance(fingers,other)*0.67))
                let handLock = free / max(1,a+b)
                let cuff = 1-ramp(0.22, 1.05, simd_distance(p, hand) / max(14,radius.x*0.67))
                let tail = influence(p,at(48),at(50),max(16, radius.x * 0.86))
                let tip = influence(p,at(33),at(35),max(13, radius.x * 0.64))
                let stray = bell(p-at(52), radius * Point(0.62,1.02))
                let hair = bell(p-at(25),at(27))
                let pelvis = bell(p-hip, Point(radius.x*1.84,h*0.164))
                let leg = ramp(hip.y,knee.y,p.y)
                let ankle = ramp(knee.y,h*0.95,p.y)
                let side = tanh((p.x-knee.x) / max(17,radius.x*0.56))
                let bend = bell(p-knee, Point(max(44,radius.x*0.87),h*0.173))
                let loose = free * (1-0.83*max(a,b))
                nodes.append(Bind(p:p, head:skull, arm:a*handLock, wrist:cuff*handLock,
                    other:b*handLock*k[54], hair:hair*loose, ear:tip*loose, trim:tail*loose, fringe:stray*loose,
                    pelvis:pelvis*free, knee:bend, support:support, torso:torso, ankle:ankle, leg:leg, side:side,
                    freedom:ramp(0.73, 1.22, d)))
            }
        }
        bind = nodes
    }

    /// A complex coefficient for (R - I). A rigid region has unit scale even
    /// during simultaneous head and torso rotation.
    private struct Rotation {
        let c, s: Float
        init(_ angle: Float) { c = cos(angle)-1; s = sin(angle) }
        func callAsFunction(_ v: Point) -> Point { Point(c*v.x-s*v.y,s*v.x+c*v.y) }
    }

    func frame(_ pose: Pose) -> [Point] {
        func unit(_ x: Double, _ maxValue: Float = 1.8) -> Float {
            let v = Float(x)
            return v.isFinite ? min(maxValue,max(-maxValue,v)) : 0
        }
        let roll = unit(pose.roll), lag = unit(pose.hair), dip = unit(pose.seat,2.7)
        let breath = unit(pose.breath), stride = unit(pose.walk), acting = unit(pose.gestureWeight,1)
        let tilt = -unit(pose.spine,1.3) * 0.042
        let headAngle = gain.x * (-roll*(0.078 + 0.019*acting)-0.012*lag)
        let neckTurn = Rotation(tilt+headAngle)
        let spine = Rotation(tilt)
        let reach = unit(pose.arm)*gain.y
        let forearm = Rotation(armSide*reach*(0.153+0.031*acting))
        let hand = Rotation(unit(pose.wrist)*0.123)
        let other = Rotation(otherSide*unit(pose.otherArm)*0.149)
        let accessory = Rotation(unit(pose.ornament)*0.064)
        let ear = Rotation(earGain*unit(pose.ears)*0.092)
        let pelvis = Rotation(unit(pose.hipRoll)*0.051)
        let chin = head * Point(-0.031*unit(pose.gaze.x),-0.052*unit(pose.nod))*gain.x
        let shift = spine(neck-hip) + chin
        let load = max(0,dip-0.84)*acting
        let base = Point(-unit(pose.lean)*min(7.8,h*0.011), -h*(dip*0.020+load*0.009))
        let lift = Point(0,h*unit(pose.hop,0.044))
        let air = Point(-lag*10,lag*2+breath)*clothGain
        let fringe = Point(5,-2)*unit(pose.fringe)
        let bend = Point(unit(pose.knee)*min(9,h*0.014),abs(unit(pose.knee))*h*0.004)
        let trail = unit(pose.trail)
        var offsets = [Point]()
        offsets.reserveCapacity(bind.count)
        for b in bind {
            let p = b.p
            let trunk = spine(p-hip)*b.torso
            let skull = neckTurn(p-neck)+shift
            var d = trunk+(skull-trunk)*b.head
            d += base*b.support + Point(0,breath*h*0.0034)*b.torso
            d += forearm(p-elbow)*b.arm + hand(p-wrist)*b.wrist + other(p-second)*b.other
            d += ear(p-earRoot)*b.ear + accessory(p-ornament)*b.trim
            d += air*b.hair + fringe*b.fringe
            d += pelvis(p-hip)*b.pelvis + bend*b.knee
            d.x += stride*(b.side*b.leg*3.2-acting*(6*b.leg-9*b.ankle))-trail*3*b.ankle
            d.y += max(0,b.side*stride)*h*0.013*b.leg
            offsets.append(d)
        }
        relax(&offsets)
        for i in offsets.indices { offsets[i] += lift }
        return offsets
    }

    /// Position-based constraints on lengths along both axes and diagonals.
    /// Mobility is zero across the eye/mouth triangle. A stressed wrist can
    /// move its cuff without flattening a cheek or displacing a planted heel.
    private func relax(_ q: inout [Point]) {
        let w = columns
        let step = pitch
        func solve(_ i: Int, _ j: Int, _ rest: Point, _ sq: Float, _ points: inout [Point]) {
            let segment = rest + points[j] - points[i]
            let length2 = simd_length_squared(segment)
            if length2 >= sq*0.8464 && length2 <= sq*1.1664 { return }
            let a = bind[i].freedom, b = bind[j].freedom
            let target: Float = length2 < sq ? 0.92 : 1.08
            let correction = segment * ((1 - target*sqrt(sq/max(0.0001,length2))) / max(0.01, a+b))
            points[i] += correction*a
            points[j] -= correction*b
        }
        let x = Point(step.x,0), y = Point(0,step.y)
        let sx = step.x*step.x, sy = step.y*step.y
        for pass in 0..<3 {
            for k in 0..<(rows-1) {
                let j = pass == 1 ? rows-2-k : k
                for column in 0..<(w-1) {
                    let i = j*w + (pass == 1 ? w-2-column : column)
                    solve(i,i+1,x,sx,&q)
                    solve(i,i+w,y,sy,&q)
                    solve(i,i+w+1,x+y,sx+sy,&q)
                    solve(i+1,i+w,y-x,sx+sy,&q)
                    if i%w == w-2 { solve(i+1,i+w+1,y,sy,&q) }
                    if j == rows-2 { solve(i+w,i+w+1,x,sx,&q) }
                }
            }
        }
        // Bound the Jacobian inside every bilinear patch, not just at its
        // centre. A norm < 1 prevents reflection even for custom extreme rigs.
        var worst: Float = 0
        for j in 0..<(rows-1) {
            for i in (j*w)..<(j*w+w-1) {
                let dx = max(simd_length_squared(q[i+1]-q[i]),simd_length_squared(q[i+w+1]-q[i+w]))
                let dy = max(simd_length_squared(q[i+w]-q[i]),simd_length_squared(q[i+w+1]-q[i+1]))
                worst = max(worst,dx/sx+dy/sy)
            }
        }
        if worst > 0.46*0.46 {
            let factor = 0.46 / sqrt(worst)
            for i in q.indices { q[i] *= factor }
        }
    }
}
