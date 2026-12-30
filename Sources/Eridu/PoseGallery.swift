import ImageIO
import SwiftUI

/// Explicit source rectangles make the same illustrated cel usable at Retina
/// resolution in the inspector and at a small size on the desktop.
struct DrawnPose: Identifiable {
    let title: String
    let frame: CGImage
    var id: String { title }
    static let titles: [String: [String]] = [
        "刀鞘": ["踏步突进", "静坐听风"], "掌心": ["拂袖答礼", "接花轻跃"],
        "青溟": ["低身喂鸟", "金鸡独立"], "鬓边": ["悬空打坐", "抱拳见礼"],
        "剑柄": ["双手守剑", "倚剑小憩"], "裙摆": ["提裙旋舞", "掩面脸红"],
        "披风": ["举杖指路", "坐读手记"], "发饰": ["举臂舒展", "俯身招手"],
        "袖口": ["疾步冲刺", "眨眼比耶"], "指尖": ["抱臂不服", "跃起欢呼"],
        "手套": ["盾后探头", "举盾守护"], "袖边": ["雀跃小跑", "蜷身打盹"],
        "扩音器": ["放声唱歌", "抱臂鼓脸"], "手心": ["双手比心", "纵身应援"],
        "白翼": ["落地行礼", "旋身展翼"], "夜翼": ["掩唇偷笑", "暗夜足尖舞"],
        "羽尖": ["回眸浅笑", "牵手邀舞"], "铃铛": ["捧茶浅尝", "提裙行礼"],
    ]
    @LibraryCached static var atlas: [String: [[Int]]] = loadJSON(resources.appendingPathComponent("Poses/regions.json")) ?? [:]
    @LibraryCached private static var cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.totalCostLimit = 21 * 1024 * 1024
        return c
    }()
    static func images(_ name: String, _ look: Costume) -> [Self] {
        guard Wardrobe.collection[name]?.contains(where: { $0.detail == look.detail }) == true,
            let labels = titles[look.detail], let rects = atlas[look.detail], rects.count == labels.count
        else { return [] }
        let board = look.detail == "铃铛" ? "千夏茶歇" : name
        let key = board as NSString
        let sheet: CGImage
        if let old = cache.object(forKey: key)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            sheet = old
        } else {
            let url = resources.appendingPathComponent("Poses/" + board + ".png")
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                let image = CGImageSourceCreateImageAtIndex(src, 0, nil)
            else { return [] }
            sheet = image
            cache.setObject(
                NSImage(cgImage: sheet, size: NSSize(width: sheet.width, height: sheet.height)), forKey: key,
                cost: sheet.width * sheet.height * 4)
        }
        return labels.indices.compactMap { i in
            let r = rects[i]
            guard r.count == 4, r.allSatisfy({ (0...5000).contains($0) }), r[2] > 40, r[3] > 40,
                r[0] + r[2] <= sheet.width, r[1] + r[3] <= sheet.height,
                let f = sheet.cropping(to: CGRect(x: r[0], y: r[1], width: r[2], height: r[3]))
            else { return nil }
            return DrawnPose(title: labels[i], frame: f)
        }
    }
}

private struct CelPreview: NSViewRepresentable {
    let name: String
    let mesh: CelMesh
    let elapsed, scale: Double
    func makeNSView(context: Context) -> Puppet {
        let model = Puppet()
        model.loadInspector(name)
        return model
    }
    func updateNSView(_ view: Puppet, context: Context) {
        let t = elapsed.truncatingRemainder(dividingBy: mesh.duration + 0.8)
        var p = Pose()
        p.breath = sin(t * 2.83)
        p.gaze.x = 0.32 * sin(t * 2.36)
        let run = CelRun(mesh: mesh, begin: 0)
        run.apply(min(mesh.duration - 0.0001, t), scale: scale, to: &p)
        view.update(view.inspectorPose(p, face: false))
    }
    static func dismantleNSView(_ view: Puppet, coordinator: ()) { view.retire() }
}

private struct PoseScreen: View {
    let name: String
    let item: DrawnPose
    let mesh: CelMesh?
    @LocalRoomState var still = false
    @LocalRoomState private var start = Date()
    var body: some View {
        VStack {
            if !still, let mesh {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { time in
                    CelPreview(
                        name: name, mesh: mesh, elapsed: max(0, time.date.timeIntervalSince(start)),
                        scale: room.opt(name).motionScale
                    )
                    .aspectRatio(DesktopProjection.previewAspect, contentMode: .fit)
                }
            } else {
                Image(decorative: item.frame, scale: 1).resizable().interpolation(.high).scaledToFit()
            }
            HStack {
                if mesh != nil {
                    Picker("预览", selection: $still) {
                        Text("循环动作").tag(false)
                        Text("查看插画").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 194)
                    Button("从头播放", systemImage: "arrow.counterclockwise") {
                        start = Date()
                        still = false
                    }
                }
            }.padding(.top, 6)
        }
    }
}

struct PoseGallery: View {
    let name: String
    let outfit: Costume
    @ObservedObject var r = room
    @LocalRoomState private var selected: DrawnPose?
    func audition(_ i: Int) {
        if r.style(name) != "原图" { r.chooseStyle(name, "原图") }
        if !r.prefs.active.contains(name) { r.activate([name]) }
        if r.controller?.pets[name]?.poseCard(i) != true {
            r.warning = "请先在外观与画风里启用局部动画。"
        }
    }
    var body: some View {
        let looks = DrawnPose.images(name, outfit)
        if !looks.isEmpty {
            Board {
                HStack {
                    Label("动态姿势", systemImage: "figure.dance").font(.headline)
                    Spacer()
                    Toggle("参与随机待机和触摸互动", isOn: r.bind(name, \.livingPoses)).toggleStyle(.switch).controlSize(.small)
                }
                Text("点击插画可放大试演。双击桌宠触发左侧动作，抚摸头顶或长按触发右侧动作。").font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    ForEach(looks.indices, id: \.self) { i in
                        HStack {
                            Button {
                                selected = looks[i]
                            } label: {
                                Image(decorative: looks[i].frame, scale: 1).resizable().interpolation(.high)
                                    .scaledToFit()
                                    .frame(maxWidth: .infinity).frame(height: 153).contentShape(Rectangle())
                                    .overlay(alignment: .bottomTrailing) {
                                        Image(systemName: "play.circle.fill").font(.title2)
                                            .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.54))
                                    }
                            }.buttonStyle(.plain)
                            VStack(alignment: .leading, spacing: 10) {
                                Text(looks[i].title).font(.headline)
                                Text(i == 0 ? "⇧ 点击桌宠" : "⌥ 点击桌宠").font(.caption).foregroundStyle(.secondary)
                                Button("桌面播放") { audition(i) }.disabled(r.invisible || r.prefs.paused)
                            }.padding(.trailing, 12)
                        }.padding(9).background(
                            Profile.get(name).color.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }.sheet(item: $selected) { item in
                VStack(spacing: 14) {
                    HStack {
                        Text(outfit.title + " · " + item.title).font(.headline)
                        Spacer()
                        Button("完成") { selected = nil }.keyboardShortcut(.cancelAction)
                    }
                    PoseScreen(
                        name: name, item: item,
                        mesh: CelMesh.find(name, look: outfit, looks.firstIndex(where: { $0.title == item.title }) ?? 0)
                    )
                }.padding(22).frame(width: 520, height: min(720, (NSScreen.main?.visibleFrame.height ?? 830) * 0.83))
            }
        }
    }
}
