import AppKit
import SwiftUI

struct Costume: Identifiable {
    let title: String, file: String, rig: String, rigFile: String, detail: String, action: String, line: String
    var id: String { file }
    var clip: CostumeMotion { CostumeMotion.lookup(detail) }
    var staticOnly: Bool { rig == "promo" }
    var preferredVoice: RemielleSource {
        switch detail {
        case "夜翼": return .black
        case "羽尖": return .summer
        default: return .standard
        }
    }
    init(_ title: String, _ file: String, _ rig: String, _ detail: String, _ action: String, _ line: String) {
        self.title = title
        self.file = file
        self.rig = rig
        self.detail = detail
        self.action = action
        self.line = line
        rigFile =
            file.hasSuffix("-二维.png")
            ? String(file.dropLast(4)) + ".json"
            : rig == "tea" ? "tea.json" : rig == "outfit" ? "outfit.json" : rig == "moon" ? "moon.json" : "motion.json"
    }
}

enum Wardrobe {
    static let rigFiles = Set(
        collection.values.flatMap { $0.map(\.rigFile) } + ["motion.json", "outfit.json", "moon.json"])
    static func upgrade(_ o: inout PetOptions, _ outfits: [Costume]) {
        let name = "蕾米埃尔"
        if o.style == OfficialPrint.style { o.style = "原图" }
        if let old = outfits.first(where: { $0.staticOnly }), o.costume == old.id, let active = outfits.first {
            var archive = o.wardrobe ?? [:]
            archive[old.id] = OutfitPreferences(o)
            o.wardrobe = archive
            let saved = o.wardrobe?.removeValue(forKey: active.id)
            if let saved { saved.apply(to: &o) } else { o.zones = defaultZones(name, active) }
            o.costume = active.id
            o.style = "原图"
        }
        for item in outfits where !item.staticOnly {
            let old = defaultZones(name, item, historical: true)
            let new = defaultZones(name, item, front: o.sheetFront == true)
            if o.costume == item.id && o.zones == old { o.zones = new }
            if o.wardrobe?[item.id]?.zones == old { o.wardrobe?[item.id]?.zones = new }
        }
        let names = ["原始立绘.png": "lily", "月影余响.png": "night", "参考图.png": "tidal"]
        for (old, key) in names {
            guard let look = outfits.first(where: { $0.rig == key }) else { continue }
            let defaults = defaultZones("蕾米埃尔", look)
            if o.costume == old {
                o.costume = look.id
                o.zones = defaults
            }
            if var stored = o.wardrobe?.removeValue(forKey: old) {
                stored.zones = defaults
                o.wardrobe?[look.id] = stored
            }
        }
    }
    static let collection: [String: [Costume]] = [
        "星见雅": [
            .init("原皮", "原始立绘.png", "original", "刀鞘", "专注", "刀未出鞘。听，风已经过去了。"),
            .init("银庭花信", "portrait.webp", "outfit", "掌心", "得意", "这一枚，接住了。"),
        ],
        "仪玄": [
            .init("原皮", "原始立绘.png", "original", "青溟", "左右观察", "你伸出手试试，它好像很喜欢你。"),
            .init("墨形影踪", "portrait.webp", "outfit", "鬓边", "微笑", "一笔浓，一笔淡。落笔前先松松肩。"),
        ],
        "叶瞬光": [
            .init("原皮", "原始立绘.png", "original", "剑柄", "练习", "这次不比快，只比谁的手更稳。"),
            .init("暖霞拾光", "portrait.webp", "outfit", "裙摆", "害羞", "等一下，裙角挂住花瓣了。"),
        ],
        "大挽昼": [
            .init("原皮", "常服.webp", "outfit", "披风", "专注", "把今天最要紧的那一页交给我吧。"),
            .init("晴夜闲游", "portrait.webp", "main", "发饰", "微笑", "稍等，我把这一缕头发别好。"),
        ],
        "中挽昼": [
            .init("原皮", "常服.webp", "outfit", "袖口", "得意", "回头看！刚才那一步你看清了吗？"),
            .init("晴夜闲游", "portrait.webp", "main", "指尖", "坏笑", "嘘，跟着我的拍子。"),
        ],
        "小挽昼": [
            .init("原皮", "常服.webp", "outfit", "手套", "挥手", "手给我，走这边！"),
            .init("晴夜闲游", "portrait.webp", "main", "袖边", "开心", "来，一起转个圈好不好？"),
        ],
        "千夏": [
            .init("原皮", "portrait.webp", "main", "扩音器", "敲笔", "试音，试音……只有你听得见哦。"),
            .init("梦想营业中", "第二套.webp", "outfit", "手心", "挥手", "击掌！今天的练习到这里就好。"),
            .init("午后茶歇", "午后茶歇.jpg", "tea", "铃铛", "微笑", "叮——茶歇时间到！蛋糕给你留了第一块。"),
        ],
        "蕾米埃尔": [
            .init("原皮 · 白翼", "白翼-二维.png", "lily", "白翼", "伸懒腰", "翅膀展开了，要靠近一点吗？"),
            .init("官网立绘", "官网立绘.png", "promo", "邀请", "微笑", "这次，可以邀请你做我的舞伴吗？"),
            .init("月夜密语", "月夜密语-二维.png", "night", "夜翼", "偷看", "躲到我的影子里来，别出声。"),
            .init("影池独舞", "影池独舞-二维.png", "tidal", "羽尖", "害羞", "海风把羽毛吹到你那里了。"),
        ],
    ]
    static func choice(_ n: String) -> Costume {
        let options = collection[n] ?? []
        if let id = room.prefs.options[n]?.costume, let found = options.first(where: { $0.id == id }) { return found }
        return options.first ?? Costume("原皮", "portrait.png", "main", "手边", "挥手", "来，击个掌。")
    }
    static func optional(_ name: String, _ style: String) -> Costume? {
        guard let list = collection[name] else { return nil }
        if style == "原图" { return choice(name) }
        return list.first(where: { $0.file == style })
    }
    static func rig(_ name: String) -> String {
        collection[name] != nil ? choice(name).rig : originalKey(name)
    }
    static func wear(_ name: String, _ entry: Costume) {
        guard collection[name]?.contains(where: { $0.file == entry.file }) == true else { return }
        let current = choice(name)
        if current.id != entry.id {
            if name == "蕾米埃尔", Voice.shared.nowActor == name { Voice.shared.stop() }
            var o = room.opt(name)
            var saved = o.wardrobe ?? [:]
            saved[current.id] = OutfitPreferences(o)
            if let prior = saved[entry.id] {
                prior.apply(to: &o)
            } else {
                OutfitPreferences(.defaults(name)).apply(to: &o)
                o.zones = defaultZones(name, entry, front: o.sheetFront == true)
            }
            saved[entry.id] = nil
            o.wardrobe = saved
            o.costume = entry.file
            room.prefs.options[name] = o
        } else {
            room.prefs.options[name]?.costume = entry.file
        }
        room.chooseStyle(name, "原图")
        room.controller?.pets[name]?.react("出场", 1.2, 5)
    }
    static func switchFront(_ name: String, _ look: Costume, _ enabled: Bool) {
        guard name == "蕾米埃尔", look.detail == "羽尖", choice(name).id == look.id else { return }
        var o = room.opt(name)
        if o.zones == defaultZones(name, look, front: o.sheetFront == true) {
            o.zones = defaultZones(name, look, front: enabled)
        }
        o.sheetFront = enabled
        room.prefs.options[name] = o
        room.controller?.pets[name]?.current = ""
        room.chooseStyle(name, "原图")
    }
    static func display(_ name: String, _ item: Costume, _ image: CGImage) -> CGImage? {
        if item.rig == "tea" { return PosterMask.cafe(image) }
        if item.file == "常服.webp" { return PosterMask.render(name, image) }
        if item.rig == "moon" { return wings(image) }
        if item.file == "参考图.png" { return front(image) }
        if item.rig == "original" && name == "蕾米埃尔" { return referenceMask(image) }
        return image
    }
    private static func canvas(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
    // Only the front panel of the supplied sheet. Remove edge-connected paper,
    // preserving white feathers and interior highlights.
    static func front(_ image: CGImage) -> CGImage? {
        let w = image.width * 260 / 1075
        let h = image.height
        guard w > 2, h > 2, let c = canvas(w, h), let px = c.data?.assumingMemoryBound(to: UInt8.self) else {
            return nil
        }
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: h))
        var stack = [Int]()
        func visit(_ index: Int) {
            let p = px.advanced(by: index * 4)
            if p[3] > 0 && min(p[0], p[1], p[2]) > 224 {
                p[0] = 0
                p[1] = 0
                p[2] = 0
                p[3] = 0
                stack.append(index)
            }
        }
        for x in 0..<w {
            for y in 0..<(h * 54 / 1000) { px.advanced(by: (y * w + x) * 4).initialize(repeating: 0, count: 4) }
            visit(w * (h * 54 / 1000) + x)
            visit(w * (h - 1) + x)
        }
        for y in 0..<h {
            visit(y * w)
            visit(y * w + w - 1)
        }
        // Narrow spaces bounded by the skirt and wings do not touch the sheet edge.
        for (x, y) in [(75, 340), (182, 341), (64, 309), (198, 312)] {
            visit(y * h / 600 * w + x * w / 260)
        }
        while let i = stack.popLast() {
            if i >= w { visit(i - w) }
            if i + w < w * h { visit(i + w) }
            if i % w != 0 { visit(i - 1) }
            if i % w != w - 1 { visit(i + 1) }
        }
        // Undo the white paper matte only on pixels bordering the removed
        // paper. Sample inward for the ink colour. Interior whites stay intact.
        let copy = Array(UnsafeBufferPointer(start: px, count: w * h * 4))
        for y in 1..<(h - 1) {
            for x in 1..<(w - 1) {
                let i = (y * w + x) * 4
                guard copy[i+3] > 0 else { continue }
                var outside = 0, ink = 255
                for dy in -1...1 {
                    for dx in -1...1 {
                        let q = i + (dy * w + dx) * 4
                        if copy[q+3] == 0 { outside += 1 }
                        else { ink = min(ink, Int(min(copy[q], copy[q+1], copy[q+2]))) }
                    }
                }
                guard outside > 0 else { continue }
                let low = Int(min(copy[i], copy[i+1], copy[i+2]))
                let fromPaper = Double(255-low) / Double(max(1,255-ink))
                let alpha = min(1, max(0.22, fromPaper)) * min(1, Double(9-outside)/6.5)
                for j in 0..<3 {
                    let value = max(0, Double(copy[i+j]) - 255 * (1 - alpha))
                    px[i+j] = UInt8(min(value, 255 * alpha).rounded())
                }
                px[i+3] = UInt8((255 * alpha).rounded())
            }
        }
        return c.makeImage()
    }
    // Feather silhouette calibrated on the 900 x 538 inspection view. Use an
    // even-odd clip for the negative spaces around the wrists and legs.
    private static func wings(_ image: CGImage) -> CGImage? {
        let w = image.width
        let h = image.height
        guard let c = canvas(w, h) else { return nil }
        let shape = CGMutablePath()
        func path(_ v: [Double]) {
            for i in stride(from: 0, to: v.count - 1, by: 2) {
                let p = CGPoint(x: v[i] * Double(w) / 900, y: (538 - v[i + 1]) * Double(h) / 538)
                if i == 0 { shape.move(to: p) } else { shape.addLine(to: p) }
            }
            shape.closeSubpath()
        }
        path([
            443, 127, 455, 128, 467, 137, 473, 153, 470, 173, 458, 187, 478, 196, 485, 208, 512, 212,
            541, 195, 594, 195, 618, 197, 709, 190, 677, 209, 663, 217, 721, 261, 804, 346, 767, 342,
            706, 319, 727, 338, 693, 332, 652, 308, 664, 326, 628, 307, 589, 322, 544, 315, 531, 306, 485, 301,
            481, 347, 476, 373, 484, 404, 478, 434, 476, 463, 482, 502, 469, 511, 458, 504, 466, 474, 465, 432,
            459, 403, 462, 370, 453, 321, 444, 322, 434, 375, 437, 402, 429, 439, 430, 480, 439, 496, 431, 511,
            414, 499, 420, 475, 416, 434, 412, 401, 416, 368, 410, 302, 385, 305, 351, 319, 322, 326, 268, 307,
            242, 324, 254, 299, 213, 326, 178, 335, 193, 313, 132, 339, 107, 339, 163, 274, 238, 216, 196, 190,
            281, 195, 308, 186, 288, 194, 361, 196, 383, 212, 409, 208, 419, 194, 438, 187, 423, 175, 422, 144,
        ])
        path([355, 277, 352, 259, 379, 246, 413, 230, 430, 250, 406, 287, 366, 291])
        path([539, 277, 545, 259, 518, 246, 482, 230, 466, 250, 488, 287, 533, 291])
        for (x, y) in [(395, 430), (502, 430), (397, 470), (503, 470)] {
            shape.addEllipse(
                in: CGRect(
                    x: CGFloat(x - 16) * CGFloat(w) / 900, y: CGFloat(538 - y - 10) * CGFloat(h) / 538,
                    width: 32 * CGFloat(w) / 900, height: 20 * CGFloat(h) / 538))
        }
        c.addPath(shape)
        c.clip(using: .evenOdd)
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return c.makeImage()
    }
}

struct SkinMenu: View {
    @ObservedObject var r = room
    var name: String
    var body: some View {
        if let list = Wardrobe.collection[name] {
            Menu {
                ForEach(list.filter { !$0.staticOnly || ordinaryAsset(lookAsset(name, $0.file), upTo: 160_000_000) }) { item in
                    Button {
                        Wardrobe.wear(name, item)
                    } label: {
                        if Wardrobe.choice(name).id == item.id {
                            Label(item.title, systemImage: "checkmark")
                        } else {
                            Text(item.title)
                        }
                    }
                }
                Divider()
                Button("查看皮肤与动作…") {
                    r.edit = name
                    r.open(.looks)
                }
            } label: {
                Label("皮肤", systemImage: "tshirt")
            }.fixedSize()
        }
    }
}
struct OutfitBoard: View {
    @LocalRoomState private var showReference = false
    @ObservedObject var r = room
    let name: String
    var body: some View {
        if let items = Wardrobe.collection[name] {
            Board {
                HStack {
                    Label("皮肤", systemImage: "tshirt").font(.headline)
                    Spacer()
                    if let prints = OfficialPrint.available(name) {
                        Button("官方画集 · \(prints.count) 张", systemImage: "photo.stack") { showReference = true }
                            .sheet(isPresented: $showReference) { ArtGallery(name: name, prints: prints) }
                    }
                    if name == "蕾米埃尔" {
                        Link(
                            "角色官网 ↗",
                            destination: URL(string: "https://zenless.hoyoverse.com/en-us/character?id=164866")!)
                    }
                }
                if r.style(name) == OfficialPrint.style, let art = OfficialPrint.choice(name) {
                    HStack {
                        Text("相框正在展示「" + art.title + "」").foregroundStyle(.secondary)
                        Button("回到角色立绘") { r.chooseStyle(name, "原图") }
                    }
                } else if name == "蕾米埃尔" {
                    let look = Wardrobe.choice(name)
                    Text(PlumeRig.usingSheet(name, look) ? "正面原稿取自本机三视图，可播放专属演出。切到分层立绘可分别触摸左右翼。" : "三套动态立绘按本机素材分层改绘。轻点左右翼会有不同回应，双击可追加动作。")
                        .font(.caption).foregroundStyle(.secondary)
                    if look.detail == "羽尖", PlumeRig.suppliedFront != nil {
                        Picker("影池独舞", selection: Binding(
                            get: { r.opt(name).sheetFront == true },
                            set: { useFront in Wardrobe.switchFront(name, look, useFront) }
                        )) {
                            Text("分层立绘").tag(false)
                            Text("三视图原稿 · 正面").tag(true)
                        }.pickerStyle(.segmented)
                    }
                }
                HStack(spacing: 9) {
                    ForEach(items.filter { !$0.staticOnly }) { item in
                        let on = Wardrobe.choice(name).id == item.id
                        Button {
                            Wardrobe.wear(name, item)
                        } label: {
                            VStack(spacing: 7) {
                                Portrait(name: name, style: item.file).frame(height: 151)
                                Label(item.title, systemImage: on ? "checkmark.circle.fill" : "circle")
                                    .font(.callout.bold()).lineLimit(1).minimumScaleFactor(0.72)
                                Text(item.staticOnly ? "静态展示" : "轻点" + item.detail + " · " + item.clip.title).font(
                                    .caption
                                ).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity).padding(9)
                                .background(
                                    Profile.get(name).color.opacity(on ? 0.22 : 0.055),
                                    in: RoundedRectangle(cornerRadius: 12)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12).stroke(
                                        on ? Profile.get(name).color : Color.clear, lineWidth: 1.5))
                        }.buttonStyle(.plain)
                    }
                }
                HStack {
                    Text("换装后回到原图。长按人物可触发服装互动。")
                    Spacer()
                    Button("动作与表情图鉴") {
                        r.edit = name
                        r.open(.motion)
                    }
                    Button("试试这套互动") {
                        let item = Wardrobe.choice(name)
                        Wardrobe.wear(name, item)
                        if !r.prefs.active.contains(name) { r.activate([name]) }
                        r.controller?.pets[name]?.wardrobeEvent()
                    }.disabled(r.invisible || r.prefs.paused)
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// Save the profile being left. The active one remains in PetOptions so existing
// pack editors, backup files and hot reloads keep working without translation.
struct OutfitPreferences: Codable {
    var showDrawings: Bool?
    var zones: [String: PaneZone], bindings: [String: String], voices: [String: String]
    var motionScale: Double, animate: Bool, eyeTracking: Bool, lipSync: Bool, reactionBadges: Bool
    var idle: String, reaction: String, interval: Double, clicks: Int, cooldown: Double, foot: Double
    var sequences: [String: [String]]
    init(_ o: PetOptions) {
        showDrawings = o.showDrawings
        zones = o.zones
        bindings = o.bindings
        voices = o.voices
        motionScale = o.motionScale
        animate = o.animate
        eyeTracking = o.eyeTracking
        lipSync = o.lipSync
        reactionBadges = o.reactionBadges
        idle = o.idle
        reaction = o.reaction
        interval = o.interval
        clicks = o.clicks
        cooldown = o.cooldown
        foot = o.foot
        sequences = o.sequences
    }
    func apply(to o: inout PetOptions) {
        o.showDrawings = showDrawings ?? true
        o.zones = zones.filter { [$0.value.x, $0.value.y, $0.value.w, $0.value.h].allSatisfy { (0...1).contains($0) } }
        o.bindings = bindings
        o.voices = voices
        o.motionScale = max(0.25, min(1.35, motionScale))
        o.animate = animate
        o.eyeTracking = eyeTracking
        o.lipSync = lipSync
        o.reactionBadges = reactionBadges
        o.idle = idle
        o.reaction = reaction
        o.interval = max(0.4, min(5, interval))
        o.clicks = max(2, min(9, clicks))
        o.cooldown = max(0.2, min(5, cooldown))
        o.foot = max(-22, min(22, foot))
        o.sequences = sequences.mapValues { Array($0.filter(validLeaf).prefix(360)) }
    }
}

extension Wardrobe {
    static func defaultZones(_ name: String, _ outfit: Costume, historical: Bool = false, front: Bool = false) -> [String: PaneZone] {
        var zones = PetOptions.defaults(name).zones
        guard collection[name] != nil else { return zones }
        let spec = Rig(name, front && outfit.detail == "羽尖" ? "outfit" : outfit.rig, historical: historical)
        let cx = spec.face.x
        let cy = spec.face.y
        let width = max(0.095, min(0.44, spec.v[5] * 0.032))
        func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> PaneZone {
            PaneZone(x: min(1 - w, max(0, x - w / 2)), y: min(1 - h, max(0, y - h / 2)), w: w, h: h)
        }
        let height = max(0.044, min(0.13, width * 400 / spec.v[0] * 0.55))
        zones["脸部"] = box(cx, cy + height * 0.18, width, height)
        zones["头部"] = box(cx, cy - height * 0.61, width * 1.4, height * 0.78)
        zones["耳朵"] = box(cx, max(0, cy - height * 1.3), width * 1.55, height)
        if name == "蕾米埃尔", !historical, !outfit.staticOnly {
            // The old ear band overlapped the entire crown on the two short
            // hairstyles. Keep the side clip, fringe and face disjoint.
            let hair = min(0.054, cy * 0.43)
            let span = width * 0.80
            zones["头部"] = box(cx, cy - hair, span, hair * 1.30)
            zones["脸部"] = box(cx, cy + hair * 0.39, span, hair * 1.44)
            let side = outfit.detail == "夜翼" ? -1.0 : 1.0
            zones["耳朵"] = box(cx + side * span * 0.54, cy - hair * 0.51, span * 0.41, hair * 1.79)
        }
        let anchor = front && outfit.detail == "羽尖" ? CGPoint(x: 74, y: 473) : outfit.clip.point
        zones["道具"] = box(anchor.x / 400, anchor.y / spec.v[0], max(width * 0.74, 0.09), height * 1.6)
        return zones
    }
}
