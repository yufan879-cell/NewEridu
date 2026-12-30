import Foundation
import simd

/// Local joint angles in the authored drawing. Estimate them once from the
/// markers, independently of texture residency. This also keeps a seek into a
/// clip deterministic when the preceding drawing hasn't been displayed yet.
struct ShowBridge {
    private let spine, face: Double
    private let arm: SIMD4<Double>
    private let flight: SIMD2<Double>
    private let bothEyes, wing: Bool
    private let height: Double

    init(_ p: [Double], detail: String, aspect: Double, floor: Double) {
        typealias Point = SIMD2<Double>
        func at(_ index: Int) -> Point { Point(abs(p[index]) * aspect, p[index + 1]) }
        func angle(_ vector: Point) -> Double { atan2(vector.y, vector.x) }
        let left = at(0)
        let right = at(2)
        let center = (left + right) * 0.5
        let hip = at(6)
        let radius = ["扩音器", "手心", "铃铛", "手套", "袖边"].contains(detail) ? 16.8 : 13.3
        let w = ["白翼", "夜翼", "羽尖"].contains(detail)
        let half = radius * (w ? 0.98 : 1.07)
        let shoulder = center + Point((hip.x - center.x) * 0.365, radius * 1.37)
        let l = angle(at(8) - shoulder + Point(half, 0))
        let r = angle(at(12) - shoulder - Point(half, 0))
        let lean = angle(center - hip)
        let root = detail == "羽尖" ? hip : shoulder
        spine = lean
        face = angle(right - left) - lean
        bothEyes = simd_distance(left, right) > 5 && p[0] > 0 && p[2] > 0
        arm = [l - lean, angle(at(10) - at(8)) - l, r - lean, angle(at(14) - at(12)) - r]
        wing = w && p[16] < 0
        flight = [angle(at(16) - root) - lean, angle(at(18) - root) - lean]
        height = (p.count > 21 ? p[21] : floor) - hip.y
    }

    /// Move both sides of the cut towards each other without moving the planted
    /// foot. Bounded rotations protect crossed arms, long straight props and
    /// profiles, where projected joint directions can invert abruptly.
    func approach(_ other: ShowBridge, weight: Double, act: inout CelAct) {
        func change(_ delta: Double, limit: Double) -> Double {
            let turn = atan2(sin(delta), cos(delta))
            let stable = 1 - softEdge((abs(turn) - 2.24) / 0.86)
            return weight * stable * limit * tanh(turn * 20.4 / limit)
        }
        act.body += change(other.spine - spine, limit: 3.1)
        if bothEyes && other.bothEyes { act.head += change(other.face - face, limit: 3.6) }
        act.dip += weight * 0.014 * tanh((height - other.height) * 0.09)
        for n in 0..<4 {
            let amount = change(other.arm[n] - arm[n], limit: n % 2 == 0 ? 4.6 : 5.7)
            act.arms[n] += amount
        }
        if wing && other.wing {
            act.prop += change(other.flight.x - flight.x, limit: 3.1)
            act.trail += change(other.flight.y - flight.y, limit: 3.1)
        }
    }
}
