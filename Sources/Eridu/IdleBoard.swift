import AppKit
import SwiftUI

struct IdleTransport {
    var origin: Double?
    var cursor: Int?
    var speed = 1.0
    var loop = false
    var playing: Bool { origin != nil }

    func sample(_ pack: IdlePack, _ now: Double) -> Int {
        if let origin { return pack.frame(at: (now - origin) * speed, looping: loop) }
        return min(pack.count - 1, max(0, cursor ?? pack.clip.poster))
    }
    mutating func seek(_ frame: Int, _ pack: IdlePack) {
        origin = nil
        cursor = max(0, min(frame, pack.count - 1))
    }
    mutating func toggle(_ pack: IdlePack, _ now: Double) {
        if playing {
            seek(sample(pack, now), pack)
        } else {
            let i = min(cursor ?? 0, pack.count - 1)
            origin = now - Double(i < pack.count - 1 ? i : 0) / (Double(pack.fps) * speed)
        }
    }
    mutating func retime(_ pack: IdlePack, _ now: Double, speed value: Double, repeat cycle: Bool) {
        guard value.isFinite && (0.1...2).contains(value) else { return }
        if playing {
            origin = now - Double(sample(pack, now)) / (Double(pack.fps) * value)
        }
        speed = value
        loop = cycle
    }
}

private struct IdlePreview: NSViewRepresentable {
    let pack: IdlePack
    let frame: Int
    let playing: Bool
    func makeNSView(context: Context) -> IdleCanvas { IdleCanvas(frame: .zero) }
    func updateNSView(_ view: IdleCanvas, context: Context) {
        view.show(pack, at: frame, running: playing)
    }
    static func dismantleNSView(_ view: IdleCanvas, coordinator: ()) { view.stop() }
}

struct IdleBoard: View {
    let name: String
    let outfit: Costume
    @ObservedObject var r = room
    @LocalRoomState private var selected: GameIdle?
    @LocalRoomState private var player = IdleTransport()
    @LocalRoomState private var expanded = false
    @LocalRoomState private var onDesk: GameIdle?
    @LocalRoomState private var notice = ""
    private var choices: [GameIdle] { GameIdle.choices(name, detail: outfit.detail) }
    private var tint: Color { Profile.get(name).color }
    private var actor: Companion? { r.controller?.pets[name] }
    private var hint: String {
        if !notice.isEmpty { return notice }
        if actor == nil { return "角色上桌后可在桌面播放" }
        if !r.prefs.reactive { return "桌面待机仅限正常和活泼模式。这里仍可逐帧预览。" }
        if r.invisible || r.prefs.paused { return "恢复桌面显示后可播放" }
        if r.opt(name).gameIdles && (r.controller?.energySaving == true || r.prefs.quality == "省电" || r.prefs.mode == "省电") {
            return "省电时暂停随机播放，仍可手动预览"
        }
        if r.opt(name).gameIdles && actor?.permitsGameIdle != true {
            return "自动播放需原图、局部动画、独立姿势和随机待机"
        }
        return "跟随当前衣装，在正常和活泼模式下播放"
    }
    var body: some View {
        if let clip = selected.flatMap({ choices.contains($0) ? $0 : nil }) ?? choices.first {
            Board {
                HStack(spacing: 12) {
                    Label("游戏待机", systemImage: "film.stack").font(.headline)
                    if choices.count > 1 {
                        Picker("待机片段", selection: Binding(get: { clip }, set: { next in
                            selected = next
                            player = IdleTransport(speed: player.speed, loop: player.loop)
                            notice = ""
                        })) {
                            ForEach(choices) { option in Text(option.title).tag(option) }
                        }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 253)
                    } else {
                        Text(clip.title).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Toggle("加入随机待机", isOn: r.bind(name, \.gameIdles)).toggleStyle(.switch)
                        .controlSize(.small)
                        .help("在正常和活泼模式的空档随机播放当前衣装的待机。其他模式仅可在面板预览。")
                }
                if let pack = clip.reel {
                    TimelineView(.animation(minimumInterval: 1 / 60.0, paused: !player.playing)) { _ in
                        let frame = player.sample(pack, instant)
                        VStack(spacing: 10) {
                            screen(pack, frame)
                            transport(pack, frame)
                        }
                        .onChange(of: frame, initial: true) { _, index in
                            if index == pack.count - 1, player.playing, !player.loop { player.seek(index, pack) }
                        }
                    }
                    HStack(spacing: 7) {
                        ForEach(clip.marks.filter { $0.frame < pack.count }) { mark in
                            Button(mark.name) { player.seek(mark.frame, pack) }
                                .controlSize(.small)
                                .help(String(format: "定位到第 %d 帧 · %.2f 秒", mark.frame + 1, Double(mark.frame) / Double(pack.fps)))
                        }
                        Spacer(minLength: 3)
                        if let onDesk {
                            Button { actor?.stopGameIdle() } label: { Label("结束", systemImage: "stop.fill") }
                                .help("结束桌面上的「" + onDesk.title + "」")
                        }
                        Button {
                            if actor?.playGameIdle(clip) == true {
                                notice = ""
                                if player.playing { player.toggle(pack, instant) }
                            } else { notice = "桌宠正在互动，稍后再试" }
                        } label: {
                            Label(onDesk == clip ? "桌面重播" : "桌面播放", systemImage: "macwindow")
                        }
                        .disabled(actor?.mayPlayGameIdle != true)
                    }
                    Text(hint).font(.caption).foregroundStyle(.secondary)
                } else {
                    Label("此段待机缺少可读帧包，其他动作仍可使用。", systemImage: "exclamationmark.circle")
                        .foregroundStyle(.secondary)
                }
            }
            .onAppear { onDesk = actor?.gameRun?.pack.clip }
            .onChange(of: outfit.id) { _, _ in
                selected = nil
                player = IdleTransport(speed: player.speed, loop: player.loop)
                notice = ""
                onDesk = actor?.gameRun?.pack.clip
            }
            .onReceive(NotificationCenter.default.publisher(for: .idleStageChanged)) { note in
                if note.object as? String == name { onDesk = actor?.gameRun?.pack.clip }
            }
            .onDisappear {
                if player.playing, let pack = clip.reel { player.toggle(pack, instant) }
            }
        }
    }
    private func screen(_ pack: IdlePack, _ index: Int) -> some View {
        ZStack {
            LinearGradient(colors: [Color(ink: "354859"), Color(ink: "1C1F2F"), Color(ink: "3D344B")],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [tint.opacity(0.18), tint.opacity(0)], center: .center,
                           startRadius: 15, endRadius: expanded ? 338 : 207)
            IdlePreview(pack: pack, frame: index, playing: player.playing)
                .padding(.vertical, 6)
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 5) {
                Text(pack.clip.scene).font(.system(size: 13, weight: .semibold))
                Text(String(format: "%d fps   /   %.2f 秒", pack.fps, pack.duration))
                    .monospacedDigit().font(.caption).foregroundStyle(.white.opacity(0.76))
            }
            .padding(.horizontal, 15).padding(.vertical, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .foregroundStyle(.white).allowsHitTesting(false)
            Text(String(format: "%04d  /  %04d", index + 1, pack.count))
                .font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(.white)
                .padding(.vertical, 6).padding(.horizontal, 10)
                .background(Color.black.opacity(0.3), in: Capsule())
                .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .frame(height: expanded ? 530 : 286)
        .contentShape(Rectangle()).onTapGesture { player.toggle(pack, instant) }
        .overlay(alignment: .topTrailing) {
            Button { expanded.toggle() } label: {
                Image(systemName: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                    .frame(width: 31, height: 31).background(Color.black.opacity(0.23), in: Circle())
            }.buttonStyle(.plain).padding(10).help(expanded ? "缩小预览" : "放大预览")
        }
        .accessibilityLabel(pack.clip.title + "，第 \(index + 1) 帧")
    }

    private func transport(_ pack: IdlePack, _ index: Int) -> some View {
        HStack(spacing: 9) {
            Button { player.seek(index - 1, pack) } label: { Image(systemName: "backward.frame.fill") }
                .disabled(index == 0).help("上一帧")
            Button { player.toggle(pack, instant) } label: {
                Image(systemName: player.playing ? "pause.fill" : "play.fill").frame(width: 15)
            }.help(player.playing ? "暂停" : "播放")
            Button { player.seek(index + 1, pack) } label: { Image(systemName: "forward.frame.fill") }
                .disabled(index == pack.count - 1).help("下一帧")
            Slider(value: Binding(get: { Double(index) }, set: { player.seek(Int($0.rounded()), pack) }),
                   in: 0...Double(pack.count - 1))
                .tint(tint)
                .accessibilityLabel("待机进度")
                .accessibilityValue("第 \(index + 1) 帧")
            Button {
                player.retime(pack, instant, speed: player.speed, repeat: !player.loop)
            } label: { Image(systemName: player.loop ? "repeat.circle.fill" : "repeat") }
                .help(player.loop ? "关闭循环" : "循环预览")
            Picker("预览速度", selection: Binding(get: { player.speed }, set: {
                player.retime(pack, instant, speed: $0, repeat: player.loop)
            })) {
                Text("¼×").tag(0.25)
                Text("½×").tag(0.5)
                Text("1×").tag(1.0)
            }.labelsHidden().pickerStyle(.menu).frame(width: 65).help("预览速度")
        }
    }
}

