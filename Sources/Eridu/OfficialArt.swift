import ImageIO
import SwiftUI

/// Static originals have a separate, read-only namespace. Never feed these
/// images into a puppet rig, atlas, reaction sequence or skin exporter.
struct OfficialPrint: Identifiable {
    static let style = "官图相框"
    let file, title: String
    let post: Int
    var id: String { file }
    var source: URL { URL(string: "https://www.hoyolab.com/article/" + String(post))! }
    var url: URL { resources.appendingPathComponent("Reference").appendingPathComponent(file) }
    init(_ file: String, _ title: String, _ post: Int = 46_175_842) {
        self.file = file
        self.title = title
        self.post = post
    }
    static let list: [String: [OfficialPrint]] = [
        "蕾米埃尔": [
            .init("双时装封面.jpeg", "月夜密语与影池独舞 · 封面", 45_982_193), .init("wall8.jpeg", "彩窗与白翼"), .init("wall4.jpeg", "回眸"),
            .init("wall3.jpeg", "向你伸手"),
            .init("archive-46455814-12.jpeg", "振翼", 46_455_814),
            .init("archive-46455814-10.jpeg", "盛夏与海浪", 46_455_814),
            .init("archive-46455814-3.jpeg", "篝火小憩", 46_455_814),
            .init("archive-46455814-9.jpeg", "漫长的告别", 46_455_814),
            .init("wall5.jpeg", "窗边"), .init("wall2.jpeg", "漫画肖像"), .init("wall6.jpeg", "吻手礼"),
            .init("wall7.jpeg", "交错的身影"), .init("wall1.jpeg", "废墟上空"),
            .init("月夜密语.jpg", "月夜密语 · 时装海报", 45_982_193),
            .init("影池独舞.jpg", "影池独舞 · 时装海报", 45_982_193),
        ],
        "千夏": [.init("千夏.jpeg", "生日贺图", 45_902_006)],
        "仪玄": [.init("仪玄.jpeg", "生日贺图", 47_643_179)],
        "星见雅": [.init("星见雅.jpeg", "生日贺图", 45_518_518)],
    ]
    static func available(_ name: String) -> [OfficialPrint]? {
        guard let result = list[name]?.filter({ ordinaryAsset($0.url, upTo: 32 * 1024 * 1024) }),
              !result.isEmpty else { return nil }
        return result
    }
    static func choice(_ name: String) -> Self? {
        guard let options = available(name) else { return nil }
        let file = room.opt(name).officialPrint
        return options.first(where: { $0.file == file }) ?? options.first
    }
    func image(limit: Int) -> NSImage? {
        let key = ("official/" + file + "/" + String(limit)) as NSString
        if let old = portraitCache.object(forKey: key) { return old }
        let opts =
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: limit, kCGImageSourceCreateThumbnailWithTransform: true,
            ] as CFDictionary
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
            let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts)
        else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        portraitCache.setObject(image, forKey: key, cost: cg.bytesPerRow * cg.height)
        return image
    }
}

struct ArtGallery: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var r = room
    let name: String
    let prints: [OfficialPrint]
    @LocalRoomState private var index: Int
    @LocalRoomState private var zoom = false
    init(name: String, prints: [OfficialPrint]) {
        self.name = name
        self.prints = prints
        let file = OfficialPrint.choice(name)?.file
        _index = LocalRoomState(initialValue: prints.firstIndex(where: { $0.file == file }) ?? 0)
    }
    private var art: OfficialPrint { prints[index] }
    private var selected: Bool { r.style(name) == OfficialPrint.style && OfficialPrint.choice(name)?.file == art.file }
    var body: some View {
        let limit = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1200, height: 900)
        VStack(spacing: 12) {
            HStack {
                Label(name + " · 官方画集", systemImage: "photo.stack").font(.headline)
                Text(art.title).foregroundStyle(.secondary)
                Spacer()
                Button(zoom ? "适合窗口" : "放大细看") { zoom.toggle() }
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(.black.opacity(0.7))
                if let image = art.image(limit: zoom ? 4096 : 2060) {
                    if zoom {
                        ScrollView([.horizontal, .vertical]) {
                            Image(nsImage: image).resizable().interpolation(.high)
                                .frame(width: image.size.width / 2, height: image.size.height / 2)
                        }.id(art.id)
                    } else {
                        Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                            .onTapGesture(count: 2) { zoom = true }
                    }
                }
            }.clipShape(RoundedRectangle(cornerRadius: 14))
            if prints.count > 1 {
                ScrollViewReader { reader in
                    HStack {
                        Button {
                            index = (index + prints.count - 1) % prints.count
                        } label: {
                            Image(systemName: "chevron.left")
                        }.keyboardShortcut(.leftArrow, modifiers: [])
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(prints.indices, id: \.self) { i in
                                    if let thumb = prints[i].image(limit: 195) {
                                        Button {
                                            index = i
                                        } label: {
                                            Image(nsImage: thumb).resizable().scaledToFit().frame(width: 78, height: 54)
                                                .background(.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 6))
                                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 6).strokeBorder(
                                                        index == i ? Profile.get(name).color : .clear, lineWidth: 2))
                                        }.buttonStyle(.plain).id(i).help(prints[i].title)
                                    }
                                }
                            }
                        }
                        Button {
                            index = (index + 1) % prints.count
                        } label: {
                            Image(systemName: "chevron.right")
                        }.keyboardShortcut(.rightArrow, modifiers: [])
                    }.frame(height: 56)
                        .onChange(of: index, initial: true) { _, n in reader.scrollTo(n, anchor: .center) }
                }
            }
            HStack {
                Link("查看官方发布 ↗", destination: art.source)
                Text("\(index+1) / \(prints.count)").monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Text("保留原画和背景 · 静态").foregroundStyle(.secondary).font(.caption)
                if r.style(name) == OfficialPrint.style {
                    Button("回到角色立绘") { r.chooseStyle(name, "原图") }
                }
                if name != "蕾米埃尔" {
                    Button(selected ? "已设为相框" : "设为常驻相框") {
                        r.prefs.options[name]?.officialPrint = art.file
                        r.chooseStyle(name, OfficialPrint.style)
                    }.disabled(selected).buttonStyle(.borderedProminent)
                }
            }
        }.padding(20).background(Color(nsColor: .windowBackgroundColor)).frame(
            width: min(980, limit.width * 0.87), height: min(766, limit.height * 0.86))
    }
}
