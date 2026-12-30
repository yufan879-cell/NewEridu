import MetalKit
import SwiftUI

/// One full-resolution stage for playback and scrubbing. The adjacent tiles
/// share one temporary renderer. Hover and frame inspection stay silent.
private struct DemoStage: NSViewRepresentable {
    let name: String
    let detail: String
    let value: String
    let faceOnly: Bool
    let phase: Double
    let option: PetOptions

    func makeNSView(context: Context) -> Puppet {
        let view = Puppet()
        view.loadInspector(name)
        return view
    }

    func updateNSView(_ view: Puppet, context: Context) {
        let pose = Self.pose(in: view, name, detail, value, faceOnly, phase, option)
        view.update(pose)
        if view.window == nil || view.bounds.isEmpty {
            DispatchQueue.main.async { [weak view] in view?.draw() }
        }
    }

    static func pose(in view: Puppet, _ name: String, _ detail: String, _ value: String, _ face: Bool,
                     _ phase: Double, _ option: PetOptions) -> Pose {
        var pose = Pose()
        DemoAct.apply(value, faceOnly: face, detail: detail, phase: phase, option: option, to: &pose)
        if !face && option.showDrawings {
            if let reel = GestureReel.select(value, detail) {
                reel.apply(detail, phase: phase, scale: option.motionScale, pose: &pose)
            } else if let mesh = DemoAct.accent(name, value) {
                let duration = DemoAct.duration(value, faceOnly: false)
                let run = CelRun(mesh: mesh, begin: 0, span: duration)
                run.apply(phase * duration, scale: option.motionScale, to: &pose)
            }
        }
        return view.inspectorPose(pose, face: face)
    }

    static func dismantleNSView(_ renderer: Puppet, coordinator: ()) { renderer.retire() }
}

struct DemoBoard: View {
    private struct Replay: Identifiable {
        let id = UUID()
        let start = Date()
        let value: String
        let face: Bool
        let duration: Double
        let synced: Bool
    }

    let name: String
    let outfit: Costume
    let facesOnly: Bool
    @ObservedObject private var r = room
    @LocalRoomState private var showingFaces = false
    @LocalRoomState private var movement = 0
    @LocalRoomState private var inspectFrame: Int?
    @LocalRoomState private var stills: [Int: NSImage] = [:]
    @LocalRoomState private var replay: Replay?
    @LocalRoomState private var hoverSlot: Int?
    @LocalRoomState private var preview: Replay?
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    private var face: Bool { facesOnly || showingFaces }
    private var values: [String] { face ? expressions : gestures }
    private var selected: Int {
        if face { return expressions.firstIndex(of: r.opt(name).face) ?? 0 }
        return gestures.indices.contains(movement) ? movement : 0
    }
    private var tint: Color { Profile.get(name).color }
    private var canSync: Bool {
        r.prefs.active.contains(name) && r.opt(name).animate && !r.invisible && !r.prefs.paused && r.style(name) == "原图"
    }

    private func play(_ index: Int) {
        guard values.indices.contains(index), Wardrobe.choice(name).id == outfit.id else { return }
        preview = nil
        let value = values[index]
        if face {
            if r.opt(name).face != value { r.prefs.options[name]?.face = value }
        } else {
            movement = index
        }
        if !face, !canSync, r.opt(name).showDrawings {
            GestureReel.select(value, outfit.detail)?.prepare(outfit.detail)
        }
        // Never switch the active team just to preview an off-duty character.
        let synced = canSync && r.controller?.pets[name]?.demo(value, faceOnly: face) == true
        if synced { Voice.shared.playMotion(name, value: value, face: face) }
        inspectFrame = nil
        replay = Replay(value: value, face: face, duration: DemoAct.duration(value, faceOnly: face), synced: synced)
    }

    // Show the associated expression beside emotional gestures. The full-body
    // take remains available in the larger live preview.
    private func insetFace(_ value: String) -> NSImage? {
        guard !face, ["开心", "害羞", "惊讶", "睡觉", "得意", "成功", "失败", "生气", "气鼓鼓", "晕乎乎"].contains(value),
            DemoAct.accents[outfit.detail]?.contains(value) != true
        else { return nil }
        var p = Pose()
        GestureAct.apply(
            value, detail: outfit.detail, phase: GestureAct.thumbnailPhase(value, detail: outfit.detail), strength: 1,
            to: &p)
        guard p.expression > 0 else { return nil }
        return poseFrame(outfit, p.expression - 1, true, common: true)
    }
    private func tile(_ index: Int, _ title: String) -> some View {
        let picked = index == selected
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Button {
            play(index)
        } label: {
            VStack(spacing: 3) {
                Group {
                    if let im = stills[index] ?? poseFrame(outfit, index, face, common: true) {
                        Image(nsImage: im).resizable().interpolation(.high).scaledToFit()
                    } else {
                        Image(systemName: "play.circle").font(.title2).foregroundStyle(.secondary)
                    }
                }.frame(maxWidth: .infinity).frame(height: face ? 50 : 76)
                    .overlay(alignment: .bottomTrailing) {
                        if let faceArt = insetFace(title) {
                            Image(nsImage: faceArt).resizable().scaledToFill().frame(width: 32, height: 32)
                                .clipShape(Circle()).overlay(Circle().strokeBorder(.white.opacity(0.42), lineWidth: 1))
                        }
                    }
                Text(title).font(.system(size: 12, weight: picked ? .semibold : .regular))
                    .lineLimit(1).minimumScaleFactor(0.76)
            }
            .padding(.vertical, 5).padding(.horizontal, 3)
            .frame(maxWidth: .infinity).contentShape(Rectangle())
            .background(picked ? tint.opacity(0.19) : Color.primary.opacity(0.045), in: shape)
            .overlay(shape.strokeBorder(picked ? tint : Color.clear, lineWidth: 1.6))
        }
        .buttonStyle(.plain)
        .onHover { on in
            if on { hoverSlot = index } else if hoverSlot == index { hoverSlot = nil }
        }
        .help("停留试看，点击播放「" + title + "」")
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    private var stage: some View {
        let take = replay ?? preview
        let focus = take.flatMap { values.firstIndex(of: $0.value) } ?? selected
        let value = values[focus]
        let duration = DemoAct.duration(value, faceOnly: face)
        let count = Int(ceil(duration * 30))
        let mark = face ? 0.46 : value == "练习" ? 0.51 : GestureAct.thumbnailPhase(value, detail: outfit.detail)
        let frame = min(count, inspectFrame ?? Int((mark * Double(count)).rounded()))
        let option = r.opt(name)
        return VStack(spacing: 6) {
            Button {
                play(selected)
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 13).fill(tint.opacity(0.096))
                    if PuppetGPU.shared.pipeline == nil, let image = poseFrame(outfit, focus, face, common: true) {
                        Image(nsImage: image).resizable().interpolation(.high).scaledToFit().padding(4)
                    } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: take == nil)) { tick in
                        let phase = take.map { max(0, min(1, tick.date.timeIntervalSince($0.start) / duration)) }
                            ?? Double(frame) / Double(count)
                        DemoStage(name: name, detail: outfit.detail, value: value,
                            faceOnly: face, phase: phase, option: option)
                            .id(name + outfit.previewFolder)
                            .aspectRatio(face ? 1 : DesktopProjection.previewAspect, contentMode: .fit).padding(2)
                    }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 13))
                .contentShape(Rectangle())
            }.buttonStyle(.plain).help("点击大图重播").accessibilityLabel(Text("重播" + value))
            HStack(spacing: 7) {
                Text(value).font(.headline).lineLimit(1)
                Text(String(format: "%.1f 秒", DemoAct.duration(value, faceOnly: face)))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                Spacer(minLength: 1)
                Button {
                    play(selected)
                } label: {
                    Label("重播", systemImage: "play.fill")
                }.controlSize(.small)
            }
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: take == nil)) { tick in
                let now = take.map { min(count, max(0, Int(tick.date.timeIntervalSince($0.start) * 30))) } ?? frame
                HStack(spacing: 5) {
                    Button { inspect(now - 1, count) } label: { Image(systemName: "backward.frame.fill") }
                        .help("上一帧").accessibilityLabel("上一帧").disabled(now == 0)
                    Slider(value: Binding(get: { Double(now) }, set: { inspect(Int($0.rounded()), count) }),
                           in: 0...Double(count), step: 1).accessibilityLabel("逐帧查看")
                    Button { inspect(now + 1, count) } label: { Image(systemName: "forward.frame.fill") }
                        .help("下一帧").accessibilityLabel("下一帧").disabled(now == count)
                    Text("\(now)/\(count)").monospacedDigit().frame(minWidth: 48, alignment: .trailing)
                }.font(.caption).buttonStyle(.plain).controlSize(.small)
            }
            HStack(spacing: 5) {
                if inspectFrame != nil {
                    Label("逐帧查看 · 仅面板", systemImage: "film")
                } else if preview != nil {
                    Label(canSync ? "停留试看 · 点击同步" : "停留试看", systemImage: "cursorarrow")
                } else if !option.animate {
                    Button("启用桌宠局部动画") { r.bind(name, \.animate).wrappedValue = true }
                        .controlSize(.small)
                } else if canSync && (replay?.synced ?? true) {
                    Label("与桌宠同步", systemImage: "display")
                } else {
                    Label("仅在面板预览", systemImage: "rectangle.inset.filled")
                }
                Spacer()
            }.font(.caption).foregroundStyle(.secondary)
        }
    }

    private func inspect(_ frame: Int, _ end: Int) {
        replay = nil
        preview = nil
        hoverSlot = nil
        inspectFrame = max(0, min(frame, end))
    }

    private var previewID: String {
        let o = r.opt(name)
        return [name, outfit.previewFolder, String(face), String(o.showDrawings),
            String(o.motionScale), String(o.levels[4])].joined(separator: "/")
    }

    var body: some View {
        Board {
            HStack {
                Label(facesOnly ? "表情图鉴" : "动作与表情图鉴", systemImage: facesOnly ? "face.smiling" : "figure.wave")
                    .font(.headline)
                Text(outfit.title).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                SkinMenu(name: name)
                if facesOnly {
                    Text("\(expressions.count) 种表情").font(.callout).foregroundStyle(.secondary)
                } else {
                    Picker("图鉴", selection: $showingFaces) {
                        Text("动作  \(gestures.count)").tag(false)
                        Text("表情  \(expressions.count)").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 184)
                }
            }
            GeometryReader { geo in
                HStack(alignment: .center, spacing: 14) {
                    stage.frame(width: min(260, geo.size.width * 0.32))
                    LazyVGrid(
                        columns: Array(
                            repeating: GridItem(.flexible(minimum: 1), spacing: 6),
                            count: face ? 7 : 6), spacing: 6
                    ) {
                        ForEach(Array(values.enumerated()), id: \.element) { index, title in
                            tile(index, title)
                        }
                    }.id(face)
                }.frame(height: geo.size.height)
            }.frame(height: 334)
        }
        .onChange(of: previewID) { _, _ in
            inspectFrame = nil
            stills = [:]
            replay = nil
            preview = nil
            hoverSlot = nil
        }
        .onDisappear {
            replay = nil
            preview = nil
            hoverSlot = nil
        }
        .task(id: previewID) { @MainActor in
            // Only one working renderer. Replace shipped fallback tiles with
            // the actual frame for these settings. Yield between GPU reads.
            guard PuppetGPU.shared.pipeline != nil else { return }
            let view = Puppet()
            defer { view.retire() }
            view.loadInspector(name)
            for (i, value) in values.enumerated() {
                try? await Task.sleep(for: .milliseconds(25))
                guard !Task.isCancelled, Wardrobe.choice(name).id == outfit.id else { return }
                let t = face ? 0.46 : value == "练习" ? 0.51 : GestureAct.thumbnailPhase(value, detail: outfit.detail)
                let p = DemoStage.pose(in: view, name, outfit.detail, value, face, t, r.opt(name))
                if let image = view.galleryStill(p, side: face ? 176 : 224) {
                    stills[i] = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                }
            }
        }
        .task(id: hoverSlot) {
            preview = nil
            guard let slot = hoverSlot, values.indices.contains(slot), replay == nil, inspectFrame == nil, !reducedMotion else { return }
            let value = values[slot]
            try? await Task.sleep(for: .milliseconds(175))
            guard !Task.isCancelled, replay == nil, hoverSlot == slot else { return }
            if !face, r.opt(name).showDrawings { GestureReel.select(value, outfit.detail)?.prepare(outfit.detail) }
            try? await Task.sleep(for: .milliseconds(65))
            guard !Task.isCancelled, replay == nil, hoverSlot == slot else { return }
            let duration = DemoAct.duration(value, faceOnly: face)
            let take = Replay(value: value, face: face, duration: duration, synced: false)
            preview = take
            try? await Task.sleep(for: .seconds(duration))
            if !Task.isCancelled, preview?.id == take.id { preview = nil }
        }
        .task(id: replay?.id) {
            guard let take = replay else { return }
            try? await Task.sleep(for: .seconds(take.duration))
            if !Task.isCancelled, replay?.id == take.id { replay = nil }
        }
    }
}
