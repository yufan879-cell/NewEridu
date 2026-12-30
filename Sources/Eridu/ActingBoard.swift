import MetalKit
import SwiftUI

let frameCache: NSCache<NSString, NSImage> = {
    let cache = NSCache<NSString, NSImage>()
    cache.totalCostLimit = 16 * 1024 * 1024
    return cache
}()

func poseFrame(_ item: Costume, _ number: Int, _ face: Bool, common: Bool = false) -> NSImage? {
    let prefix = common ? (face ? "e" : "g") : (face ? "f" : "m")
    let key = item.previewFolder + "/" + prefix + String(number) + ".png"
    if let image = frameCache.object(forKey: key as NSString) { return image }
    let file = resources.appendingPathComponent("PoseFrames").appendingPathComponent(key)
    guard let image = NSImage(contentsOf: file) else { return nil }
    frameCache.setObject(image, forKey: key as NSString, cost: Int(image.size.width * image.size.height * 4))
    return image
}

// Rehearsal uses the production renderer. Scrubbing, pausing and continuous
// review stay in this panel and never change an off-duty member of the team.
private struct Rehearsal: NSViewRepresentable {
    let name: String
    let piece: ActingClip
    let face, drawings: Bool
    let time, strength: Double
    func makeNSView(context: Context) -> Puppet {
        let renderer = Puppet()
        renderer.loadInspector(name)
        return renderer
    }
    func updateNSView(_ renderer: Puppet, context: Context) {
        var p = Pose()
        piece.apply(time, to: &p, scale: strength, faceOnly: face, drawings: drawings)
        renderer.update(renderer.inspectorPose(p, face: face))
        if renderer.bounds.isEmpty || renderer.window == nil {
            DispatchQueue.main.async { [weak renderer] in renderer?.draw() }
        }
    }
    static func dismantleNSView(_ renderer: Puppet, coordinator: ()) { renderer.retire() }
}

struct ActingBoard: View {
    let name: String
    let outfit: Costume
    let chart: CostumeStage
    @ObservedObject var r = room
    @Environment(\.colorScheme) var scheme
    @LocalRoomState private var face = false
    @LocalRoomState private var index = 0
    @LocalRoomState private var began: Date?
    @LocalRoomState private var pausedAt: Double?
    @LocalRoomState private var replay = UUID()
    @LocalRoomState private var playingAll = false
    @LocalRoomState private var hovering: Int?
    private var clip: ActingClip { chart.piece(index) ?? chart.clips[0] }
    private var feature: Spotlight? { Spotlight.scores[outfit.detail] }
    private var drawings: Bool { r.opt(name).showDrawings && clip.hasArt && !face }
    private var tint: Color { Profile.get(name).color }
    private var active: Bool { r.prefs.active.contains(name) && r.opt(name).animate && r.style(name) == "原图" }
    private var hit: Double { ShowMotion.hit(outfit.detail, index) }
    private var stillTime: Double {
        if index == 8, let feature { return feature.time(feature.peak) }
        return (drawings ? hit + 0.106 : 0.51) * clip.duration
    }

    private func stopPreview(_ time: Double? = nil) {
        replay = UUID()
        began = nil
        pausedAt = time
        playingAll = false
    }
    private func play(_ slot: Int, sequence: Bool = false, resumed: Double? = nil) {
        guard let clip = chart.piece(slot), slot < 8 || (r.opt(name).showDrawings && !face) else { return }
        playingAll = sequence
        index = slot
        pausedAt = nil
        let offset = min(max(0, resumed ?? 0), clip.duration)
        began = Date().addingTimeInterval(-offset)
        let key = UUID()
        replay = key
        if !sequence, resumed == nil, active {
            r.audition(name, slot, faceOnly: face)
        } else if !face, r.opt(name).showDrawings {
            ShowLibrary.prepare(clip)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + clip.duration - offset) {
            guard replay == key else { return }
            let extra = !face && r.opt(name).showDrawings && chart.spotlight != nil
            if sequence, slot + 1 < chart.clips.count + (extra ? 1 : 0), r.page == .motion, r.edit == name,
                Wardrobe.choice(name).id == outfit.id
            {
                play(slot + 1, sequence: true)
            } else {
                stopPreview()
            }
        }
    }
    private func togglePreview() {
        if let began {
            stopPreview(max(0, min(clip.duration, -began.timeIntervalSinceNow)))
        } else if let pausedAt, pausedAt < clip.duration - 0.04 {
            play(index, resumed: pausedAt)
        } else {
            play(index)
        }
    }
    @ViewBuilder private func artwork(_ slot: Int) -> some View {
        if slot == 8, let n = feature?.peak,
            let cg = ShowLibrary.drawing(outfit.detail, 8 + n / 2, n % 2)
        {
            Image(decorative: cg, scale: 1).resizable().interpolation(.high).scaledToFit()
        } else if drawings, let cg = ShowLibrary.drawing(outfit.detail, slot, 1) {
            Image(decorative: cg, scale: 1).resizable().interpolation(.high).scaledToFit()
        } else if let im = poseFrame(outfit, slot, face) {
            Image(nsImage: im).resizable().interpolation(.high).scaledToFit()
        }
    }
    private func controls(_ time: Double) -> some View {
        HStack(spacing: 10) {
            Button {
                togglePreview()
            } label: {
                Image(systemName: began == nil ? "play.fill" : "pause.fill")
                    .foregroundStyle(night).font(.system(size: 12, weight: .bold)).frame(width: 29, height: 29)
                    .background(lime, in: Circle())
            }.buttonStyle(.plain).help(began == nil ? "播放预览" : "暂停面板预览")
            Slider(value: Binding(get: { time }, set: { stopPreview($0) }), in: 0...clip.duration)
                .tint(tint).controlSize(.small).accessibilityLabel("预览进度")
            Text(String(format: "%.1f / %.1f", time, clip.duration)).font(
                .system(size: 11, weight: .semibold, design: .rounded)
            )
            .monospacedDigit().foregroundStyle(.white.opacity(0.82)).frame(width: 55)
        }.padding(.horizontal, 14).padding(.bottom, 12)
    }
    private var preview: some View {
        let color = tint
        let span = clip.duration
        let ready = stillTime
        let key = name + outfit.file + String(PlumeRig.usingSheet(name, outfit)) + String(face)
        let strength = r.opt(name).motionScale
        return ZStack {
            LinearGradient(
                colors: [Color(ink: "272B35"), Color(ink: "14171D")], startPoint: .topLeading, endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [color.opacity(0.25), color.opacity(0)], center: .center, startRadius: 6, endRadius: 175)
            Circle().stroke(.white.opacity(0.075), lineWidth: 1).padding(18)
            Circle().stroke(.white.opacity(0.045), lineWidth: 1).padding(31)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: began == nil)) { tick in
                let time = began.map { min(span, max(0, tick.date.timeIntervalSince($0))) } ?? pausedAt ?? ready
                VStack(spacing: 0) {
                    HStack {
                        Text(face ? clip.expression : clip.title).font(.headline).foregroundStyle(.white)
                        Spacer()
                        Text(index == 8 ? "招牌演出" : String(format: "%02d  /  08", index + 1))
                            .font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(
                                .white.opacity(0.68))
                    }.padding(.top, 14).padding(.horizontal, 15)
                    Group {
                        if PuppetGPU.shared.pipeline == nil {
                            artwork(index).padding(.vertical, 12)
                        } else {
                            Rehearsal(
                                name: name, piece: clip, face: face, drawings: drawings, time: time, strength: strength
                            )
                            .id(key).aspectRatio(face ? 1 : DesktopProjection.previewAspect, contentMode: .fit)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle()).onTapGesture { togglePreview() }
                    controls(time)
                }
            }
        }.frame(height: 320).clipShape(RoundedRectangle(cornerRadius: 15))
    }
    private func tile(_ i: Int) -> some View {
        let item = chart.clips[i]
        let current = i == index
        let color = tint
        let bg = current ? color.opacity(0.15) : Color.primary.opacity(hovering == i ? 0.09 : 0.042)
        return Button {
            play(i)
        } label: {
            VStack(spacing: 6) {
                artwork(i).frame(maxWidth: .infinity).frame(height: 113)
                Text(face ? item.expression : item.title).font(.system(size: 13, weight: current ? .bold : .medium))
                    .lineLimit(1).minimumScaleFactor(0.76)
            }.padding(.horizontal, 4).padding(.vertical, 9).frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .background(bg, in: RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12).strokeBorder(
                        current ? color : Color.primary.opacity(0.055), lineWidth: current ? 1.8 : 0.7)
                )
                .overlay(alignment: .topTrailing) {
                    if current {
                        Image(systemName: began == nil ? "play.fill" : "waveform")
                            .font(.system(size: 9, weight: .bold)).foregroundStyle(night).frame(width: 18, height: 18)
                            .background(color, in: Circle()).padding(6)
                    }
                }
        }.buttonStyle(.plain).help(item.title + " · " + item.expression + "，点按试演")
            .onHover { inside in
                if inside { hovering = i } else if hovering == i { hovering = nil }
            }
            .accessibilityLabel((face ? item.expression : item.title) + (current ? "，已选" : ""))
    }
    private var footer: some View {
        HStack(spacing: 12) {
            Button {
                play(index)
            } label: {
                Label("重播", systemImage: "arrow.counterclockwise")
            }
            Button {
                if playingAll { stopPreview() } else { play(0, sequence: true) }
            } label: {
                Label(playingAll ? "停止试看" : "连续试看", systemImage: playingAll ? "stop.fill" : "play.square.stack")
            }.help(drawings ? "按顺序预览八个动作和招牌演出，不打断桌宠" : "在面板依次预览八段演出，不打断桌宠")
            if drawings && index < 8 {
                HStack(spacing: 4) {
                    Button("起势") { stopPreview(max(0.19, hit - 0.103) * clip.duration) }
                    Button("落点") { stopPreview(stillTime) }
                }.controlSize(.small).help("停在关键姿势，可拖动进度条查看中间动作")
            }
            Spacer()
            if playingAll || pausedAt != nil || r.invisible || r.prefs.paused {
                Text("仅在面板预览").foregroundStyle(.secondary)
            } else if !r.opt(name).animate {
                Button("启用局部动画") { r.bind(name, \.animate).wrappedValue = true }
            } else if !active {
                Button("切到桌面试演") { r.audition(name, index, faceOnly: face) }
            } else {
                Text("点选同步桌宠").foregroundStyle(.secondary)
            }
        }.font(.callout)
    }
    private func filmstrip(_ score: Spotlight) -> some View {
        let color = tint
        let current = index == 8
        return HStack(spacing: 8) {
            Button {
                play(8)
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "play.fill").font(.system(size: 14, weight: .bold))
                        .foregroundStyle(night).frame(width: 31, height: 31).background(color, in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(score.name).font(.system(size: 15, weight: .bold))
                        Text("招牌演出 · " + String(format: "%.1f 秒", score.duration))
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    }
                }.fixedSize(horizontal: true, vertical: false).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal, 6).layoutPriority(2).help("从头播放这套衣装的八帧招牌演出")
            Divider().frame(height: 39)
            ForEach(0..<8, id: \.self) { n in
                let selected = current && pausedAt.map { score.position($0 / score.duration) == n } == true
                Button {
                    index = 8
                    stopPreview(score.time(n))
                } label: {
                    if let art = ShowLibrary.drawing(outfit.detail, 8 + n / 2, n % 2) {
                        Image(decorative: art, scale: 1).resizable().interpolation(.high).scaledToFit()
                            .frame(maxWidth: .infinity).frame(height: 59).padding(.vertical, 4)
                            .background(selected ? color.opacity(0.27) : .clear, in: RoundedRectangle(cornerRadius: 7))
                            .contentShape(Rectangle())
                    }
                }.buttonStyle(.plain).help("查看「\(score.name)」第 \(n+1) 帧")
                    .accessibilityLabel("招牌演出第 \(n+1) 帧")
            }
        }.padding(.horizontal, 9).padding(.vertical, 4)
            .background(color.opacity(scheme == .dark ? 0.065 : 0.11), in: RoundedRectangle(cornerRadius: 13))
            .overlay(
                RoundedRectangle(cornerRadius: 13).strokeBorder(current ? color : color.opacity(0.15), lineWidth: 1.3))
    }
    var body: some View {
        Board {
            HStack(spacing: 12) {
                Label("专属演出", systemImage: "play.rectangle.fill").font(.headline)
                Text(outfit.title).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.83)
                SkinMenu(name: name)
                Spacer()
                if !face && clip.hasArt {
                    Toggle("独立姿势", isOn: r.bind(name, \.showDrawings)).toggleStyle(.switch)
                        .controlSize(.small).help("关闭后只做原图微动。每套衣装独立记住这个选择。")
                }
                Picker("预览", selection: $face) {
                    Text(r.opt(name).showDrawings && chart.spotlight != nil ? "动作  9" : "动作  8").tag(false)
                    Text("表情  8").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 160)
            }
            GeometryReader { geo in
                HStack(alignment: .center, spacing: 14) {
                    preview.frame(width: min(302, max(212, geo.size.width * 0.34)))
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(minimum: 50), spacing: 9), count: 4), spacing: 9
                    ) {
                        ForEach(chart.clips.indices, id: \.self) { i in tile(i) }
                    }
                }
            }.frame(height: 320)
            footer
            if drawings, chart.spotlight != nil, let feature { filmstrip(feature) }
        }.onDisappear { stopPreview() }
            .onChange(of: face) { _, _ in
                if index == 8 { index = 0 }
                stopPreview()
            }
            .onChange(of: r.opt(name).showDrawings) { _, _ in
                if index == 8 { index = 0 }
                stopPreview()
            }
    }
}
