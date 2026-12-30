import Foundation

/// Exposures refer to pairs of hand-posed drawings in the *current* costume's
/// atlas. The change of silhouette happens at a beat, never by stretching a
/// standing figure into the shape of the other drawing.
enum GestureReel: Equatable {
    case practice, pair(Int), run

    // Three pairs per rehearsal: preparation, main action, recovery. Each pair
    // has its own floor and pivots. Numbers in the second column are the cuts
    // between the six drawings, as percentages of the take.
    static let rehearsal: [String: ([Int], [Int])] = [
        "刀鞘": ([1, 6, 4], [16, 29, 43, 64, 80]),
        "掌心": ([0, 3, 2], [19, 33, 45, 65, 80]),
        "青溟": ([3, 1, 6], [14, 30, 42, 62, 78]),
        "鬓边": ([4, 2, 5], [19, 31, 46, 61, 79]),
        "剑柄": ([0, 2, 3], [18, 34, 44, 64, 75]),
        "裙摆": ([0, 1, 5], [18, 32, 42, 58, 76]),
        "披风": ([0, 3, 4], [19, 32, 47, 66, 81]),
        "发饰": ([2, 3, 6], [17, 30, 48, 63, 78]),
        "袖口": ([3, 2, 0], [15, 28, 41, 60, 76]),
        "指尖": ([0, 2, 7], [14, 29, 38, 57, 73]),
        "手套": ([3, 6, 5], [17, 30, 42, 62, 78]),
        "袖边": ([1, 2, 4], [15, 29, 40, 61, 79]),
        "扩音器": ([1, 0, 4], [16, 28, 42, 61, 74]),
        "铃铛": ([0, 3, 7], [16, 26, 43, 62, 78]),
        "手心": ([2, 1, 7], [15, 30, 43, 64, 79]),
        "白翼": ([2, 1, 4], [17, 31, 45, 64, 80]),
        "夜翼": ([0, 3, 6], [18, 32, 47, 63, 79]),
        "羽尖": ([0, 4, 7], [16, 31, 43, 62, 78]),
    ]
    // Only replace a gesture where the original art contains its silhouette.
    static let matching: [String: [String: Int]] = [
        "刀鞘": ["专注": 1, "失败": 3, "睡觉": 7, "成功": 4, "得意": 5],
        "掌心": ["害羞": 6, "睡觉": 7, "文件": 0, "成功": 3, "惊讶": 4],
        "青溟": ["挥手": 6, "专注": 0, "成功": 1, "惊讶": 2],
        "鬓边": ["文件": 4, "挥手": 5, "伸懒腰": 6, "得意": 3, "专注": 2],
        "剑柄": ["跳跃": 5, "伸懒腰": 6, "生气": 2, "成功": 3],
        "裙摆": ["挥手": 0, "惊讶": 4, "伸懒腰": 3, "成功": 5],
        "披风": ["成功": 3, "专注": 1, "失败": 2, "伸懒腰": 6],
        "发饰": ["开心": 5, "害羞": 6, "专注": 2, "得意": 4],
        "袖口": ["成功": 2, "生气": 3, "惊讶": 5, "开心": 6],
        "指尖": ["挥手": 3, "成功": 7, "专注": 2, "得意": 4],
        "手套": ["挥手": 0, "专注": 6, "开心": 3, "睡觉": 7, "惊讶": 4],
        "袖边": ["挥手": 0, "跳跃": 2, "开心": 1, "害羞": 6, "得意": 3],
        "扩音器": ["跳跃": 2, "成功": 4, "专注": 1, "害羞": 7, "开心": 5],
        "铃铛": ["挥手": 4, "专注": 6, "害羞": 1, "成功": 0, "文件": 2],
        "手心": ["挥手": 0, "成功": 1, "得意": 6, "伸懒腰": 3, "文件": 5],
        "白翼": ["挥手": 0, "跳跃": 5, "睡觉": 7, "害羞": 4],
        "夜翼": ["挥手": 2, "害羞": 1, "睡觉": 6, "专注": 7],
        "羽尖": ["伸懒腰": 6, "跳跃": 4, "成功": 1, "害羞": 0, "得意": 2],
    ]

    static func select(_ value: String, _ detail: String) -> Self? {
        if value == "奔跑" { return WalkArt.available(detail) ? .run : nil }
        if value == "练习", let (slots, _) = rehearsal[detail],
            slots.allSatisfy({ ShowLibrary.available(detail, $0) }) { return .practice }
        if let slot = matching[detail]?[value], ShowLibrary.available(detail, slot) { return .pair(slot) }
        return nil
    }

    func prepare(_ detail: String) {
        if self == .run { WalkArt.prepare(detail); return }
        let slots: [Int]
        if case .pair(let i) = self { slots = [i] } else { slots = Self.rehearsal[detail]?.0 ?? [] }
        for i in slots {
            if let clip = CostumeStage.all[detail]?.piece(i) { ShowLibrary.prepare(clip) }
        }
    }

    // Map each exposure to the native clip interval, including its authored
    // anticipation and follow-through. Each pair has only one entrance/exit
    // across the whole reel, so idle never flashes between successive keys.
    func sample(_ detail: String, phase t: Double) -> (slot: Int, phase: Double)? {
        if case .pair(let i) = self { return (i, t) }
        guard self == .practice, let (slots, cuts) = Self.rehearsal[detail] else { return nil }
        let edges = [0] + cuts + [100]
        let f = t * 100
        let i = min(5, max(0, edges.lastIndex(where: { Double($0) <= f }) ?? 0))
        let slot = slots[i / 2]
        let hit = ShowMotion.hit(detail, slot)
        let u = (f - Double(edges[i])) / Double(edges[i+1] - edges[i])
        let lo = i == 0 ? 0.0 : 0.16
        let hi = i == 5 ? 1.0 : 0.84
        return (slot, i % 2 == 0 ? lo + u * (hit - lo) : hit + u * (hi - hit))
    }

    static func runningStyle(_ base: WalkStyle, _ strength: Double) -> WalkStyle {
        let energy = min(1.12, max(0.25, strength))
        return WalkStyle(base.title, min(0.275, base.step * 1.08), 3.1,
            min(0.089, base.clearance + 0.032 * energy), min(33, base.toeOff + 4 * energy),
            base.lean + 3.3 * energy, base.sway, min(31, base.swing + 8 * energy),
            min(55, base.bend + 17 * energy), base.follow)
    }

    func apply(_ detail: String, phase t: Double, scale: Double, pose p: inout Pose) {
        p.stageWide = true
        guard t > 0, t < 1 else { return }
        if self == .run {
            guard let art = WalkArt.find(detail), t >= 0.05, t < 0.95 else { return }
            let gait = Self.runningStyle(art.gait, scale)
            let clock = WalkClock(gait, height: art.rig.height, count: 9, progress: (t - 0.05) * 10)
            p.strideFrame = WalkFrame(art: art, clock: clock, direction: 1, alpha: 1)
            return
        }
        guard let (slot, time) = sample(detail, phase: t),
              let piece = CostumeStage.all[detail]?.piece(slot) else { return }
        // Use the common gesture's expression and phrasing but the clothing's
        // native drawing and body choreography. Do not stack two body tracks.
        ShowMotion.perform(detail, slot, piece, time, scale, &p)
        if self == .practice { p.cel?.rehearsing = true }
    }
}
