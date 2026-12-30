import MetalKit
import SwiftUI

/// The same rig and clock as the desktop, in a lane independent of window
/// movement and of the user's saved positions.
private struct StridePreview: NSViewRepresentable {
    let name, key: String
    let progression, side: Double
    let count: Int
    let paused: Bool
    func makeNSView(context: Context) -> Puppet {
        let p = Puppet()
        p.load(name, "原图")
        return p
    }
    func updateNSView(_ p: Puppet, context: Context) {
        guard let art = WalkArt.find(key) else { return }
        let clock = WalkClock(art.gait, height: art.rig.height, count: count, progress: progression)
        var pose = Pose()
        pose.strideFrame = WalkFrame(art: art, clock: clock, direction: side, alpha: 1)
        p.previewStride(pose, paused: paused)
        if !paused && (p.window == nil || p.bounds.isEmpty) {
            DispatchQueue.main.async { [weak p] in p?.draw() }
        }
    }
    static func dismantleNSView(_ p: Puppet, coordinator: ()) { p.retire() }
}

struct WalkBoard: View {
    let name: String
    let outfit: Costume
    let gait: WalkStyle
    @ObservedObject var r = room
    @LocalRoomState private var began: Date?
    @LocalRoomState private var step: Double?
    @LocalRoomState private var side = 1.0
    private var count: Int { gait.steps(for: 3.5) }
    private var color: Color { Profile.get(name).color }
    private var info: String? {
        if r.style(name) != "原图" || !r.prefs.active.contains(name) { return "切到原图并上桌后可试走" }
        if !r.opt(name).animate || !r.opt(name).showDrawings { return "开启局部动画和独立姿势后可试走" }
        if r.opt(name).locked { return "位置已锁定，可在这里预览" }
        if r.prefs.desktop || r.prefs.paused || r.invisible || !r.prefs.reactive || Study.shared.focusing {
            return "正常或活泼模式下可在桌面试走"
        }
        return nil
    }
    private func play() {
        if let began {
            step = min(Double(count), max(0, -began.timeIntervalSinceNow * gait.cadence))
            self.began = nil
        } else {
            let date = Date()
            let previous = step ?? 0
            let offset = previous < Double(count) - 0.01 ? previous : 0
            let start = date.addingTimeInterval(-offset / gait.cadence)
            began = start
            DispatchQueue.main.asyncAfter(deadline: .now() + (Double(count) - offset) / gait.cadence) {
                guard began == start else { return }
                began = nil
                step = Double(count)
            }
        }
    }
    private func lane(_ phase: Double) -> some View {
        GeometryReader { g in
            let w = g.size.width
            let h = g.size.height
            let length = Double(count - 1) * gait.step
            let size = min(h, w / (1 + 0.887 * length))
            let clock = WalkClock(gait, height: size * 0.887, count: count, progress: phase)
            let distance = length * size * 0.887
            let left = (w - distance) * 0.5
            ZStack(alignment: .topLeading) {
                LinearGradient(
                    colors: [Color(ink: "282D38"), Color(ink: "151820")],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
                Rectangle().fill(.white.opacity(0.19)).frame(height: 1).offset(y: h - size * 0.046)
                ForEach(0..<count, id: \.self) { i in
                    let offset = Double(i) * size * 0.887 * gait.step
                    let position = side > 0 ? left + offset : w - left - offset
                    Capsule().fill(i == clock.index ? color : Color.white.opacity(0.22))
                        .frame(width: i == clock.index ? 17 : 6, height: 3)
                        .position(x: position, y: h - size * 0.046)
                }
                StridePreview(
                    name: name, key: outfit.detail, progression: phase, side: side, count: count, paused: began == nil
                )
                .frame(width: size, height: size)
                .offset(x: (w - size) / 2 + side * (clock.distance - distance / 2), y: h - size)
            }
        }.clipShape(RoundedRectangle(cornerRadius: 13))
    }
    var body: some View {
        Board {
            HStack {
                Label(gait.title, systemImage: "figure.walk").font(.headline)
                Text(outfit.title).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                if let info {
                    Text(info).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Button("桌面走一段") { _ = r.controller?.pets[name]?.takeWalk(manual: true) }
                }
            }
            TimelineView(.animation(minimumInterval: 1 / 30.0, paused: began == nil)) { timeline in
                let phase =
                    began.map { min(Double(count), max(0, timeline.date.timeIntervalSince($0) * gait.cadence)) } ?? step
                    ?? 1.09
                VStack(spacing: 10) {
                    lane(phase).frame(height: 200).contentShape(Rectangle()).onTapGesture { play() }
                    HStack {
                        Button {
                            play()
                        } label: {
                            Label(began == nil ? "预览" : "暂停", systemImage: began == nil ? "play.fill" : "pause.fill")
                        }
                        Button {
                            side *= -1
                        } label: {
                            Image(systemName: "arrow.left.arrow.right")
                        }.help("调换预览方向")
                        Slider(
                            value: Binding(
                                get: { phase },
                                set: {
                                    began = nil
                                    step = $0
                                }), in: 0...Double(count)
                        )
                        .tint(color).accessibilityLabel("步行动画进度")
                        Text(String(format: "%.2f 步 / 秒", gait.cadence)).font(.caption).monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }.onDisappear { began = nil }
    }
}
