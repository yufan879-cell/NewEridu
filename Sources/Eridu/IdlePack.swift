import AppKit
import ImageIO

/// Roles can share a performance. They never need to launch another pet to do so.
enum GameIdle: String, CaseIterable, Identifiable {
    case dance, phone, teaDance, teaPhone, pinkDance, pinkPhone
    case spirit, garden, bird, cloud, blade, dawn, trio, duet, parade, secrets, treasure, wing, moon, tide
    var id: String { rawValue }
    struct Mark: Identifiable {
        let name: String
        let frame: Int
        init(_ name: String, _ frame: Int) { self.name = name; self.frame = frame }
        var id: Int { frame }
    }
    var title: String {
        switch self {
        case .dance: return "千夏独舞"
        case .phone: return "掌机时间"
        case .pinkDance: return "营业中独舞"
        case .pinkPhone: return "课间掌机"
        case .teaDance: return "茶歇独舞"
        case .teaPhone: return "茶歇掌机"
        case .garden: return "银庭伴灵"
        case .cloud: return "青溟落指"
        case .dawn: return "暖霞剑影"
        case .parade: return "晴夜星旗"
        case .secrets: return "耳边密语"
        case .treasure: return "共赏金饰"
        case .tide: return "影池梳羽"
        case .spirit: return "伴灵绕身"
        case .bird: return "墨影落指"
        case .blade: return "剑匣流光"
        case .trio: return "星旗下的三人"
        case .duet: return "悄悄话"
        case .wing: return "白翼梳羽"
        case .moon: return "夜翼梳羽"
        }
    }
    var scene: String {
        switch self {
        case .dance: return "千夏 · 独舞版"
        case .phone: return "千夏 · 原皮"
        case .teaDance, .teaPhone: return "千夏 · 午后茶歇"
        case .pinkDance, .pinkPhone: return "千夏 · 梦想营业中"
        case .garden: return "星见雅 · 银庭花信"
        case .cloud: return "仪玄 · 原皮"
        case .dawn: return "叶瞬光 · 暖霞拾光"
        case .parade: return "三位挽昼 · 晴夜闲游"
        case .secrets: return "中挽昼与小挽昼 · 晴夜闲游"
        case .treasure: return "三位挽昼 · 晴夜闲游 · 改编"
        case .tide: return "蕾米埃尔 · 影池独舞"
        case .spirit: return "星见雅"
        case .bird: return "仪玄 · 墨形影踪"
        case .blade: return "叶瞬光"
        case .trio: return "大挽昼 · 中挽昼 · 小挽昼"
        case .duet: return "中挽昼 · 小挽昼"
        case .wing: return "蕾米埃尔 · 白翼"
        case .moon: return "蕾米埃尔 · 月夜密语"
        }
    }
    // Frame zero is a quiet pose. The preview opens on a characteristic
    // gesture, while the desktop and the Play key always start from rest.
    var poster: Int {
        switch self {
        case .dance, .teaDance, .pinkDance: return 64
        case .phone, .pinkPhone: return 265
        case .teaPhone: return 262
        case .garden: return 183
        case .cloud: return 363
        case .dawn: return 705
        case .parade: return 496
        case .secrets: return 345
        case .treasure: return 251
        case .tide: return 235
        case .spirit: return 154
        case .bird: return 363
        case .blade: return 705
        case .trio: return 455
        case .duet: return 340
        case .wing: return 232
        case .moon: return 438
        }
    }
    var marks: [Mark] {
        switch self {
        case .dance, .teaDance, .pinkDance: return [.init("抬腿", 24), .init("回勾", 64), .init("比 V", 504), .init("旋转", 521), .init("换脚", 564)]
        case .phone, .pinkPhone: return [.init("拿出掌机", 108), .init("按键", 224), .init("叉腰", 409), .init("收好", 626)]
        case .spirit: return [.init("绕行", 27), .init("换步", 107), .init("转身", 282), .init("归位", 345)]
        case .teaPhone: return [.init("取出", 107), .init("按键", 222), .init("叉腰", 405), .init("收好", 620)]
        case .garden: return [.init("金光", 52), .init("换步", 131), .init("转身", 306), .init("归位", 369)]
        case .parade: return [.init("卷旗", 89), .init("小挽昼", 95), .init("中挽昼", 201), .init("靠拢", 396), .init("告别", 633)]
        case .secrets: return [.init("立剑", 68), .init("现身", 173), .init("耳语", 274), .init("离开", 498)]
        case .treasure: return [.init("亮相", 83), .init("靠近", 176), .init("托起", 263), .init("收好", 468)]
        case .cloud: return [.init("扬袖", 72), .init("招手", 150), .init("飞来", 219), .init("落指", 280), .init("展翅", 588)]
        case .bird: return [.init("扬袖", 64), .init("招手", 142), .init("飞来", 211), .init("落指", 272), .init("展翅", 580)]
        case .blade, .dawn: return [.init("剑匣浮现", 614), .init("流光", 685), .init("并指", 856), .init("翻掌", 952), .init("收势", 1086)]
        case .trio: return [.init("回卷", 46), .init("小挽昼", 52), .init("中挽昼", 158), .init("靠拢", 354), .init("告别", 593)]
        case .duet: return [.init("立剑", 102), .init("现身", 207), .init("耳语", 308), .init("离开", 532)]
        case .wing, .moon, .tide: return [.init("托羽", 217), .init("顺羽", 252), .init("换边", 342), .init("举翼", 430), .init("回梳", 558)]
        }
    }
    static func choices(_ name: String, detail: String) -> [Self] {
        switch (name, detail) {
        case ("千夏", "扩音器"): return [.dance, .phone]
        case ("千夏", "手心"): return [.pinkDance, .pinkPhone]
        case ("千夏", "铃铛"): return [.teaDance, .teaPhone]
        case ("星见雅", "刀鞘"): return [.spirit]
        case ("星见雅", "掌心"): return [.garden]
        case ("仪玄", "青溟"): return [.cloud]
        case ("仪玄", "鬓边"): return [.bird]
        case ("叶瞬光", "剑柄"): return [.blade]
        case ("叶瞬光", "裙摆"): return [.dawn]
        case ("大挽昼", "披风"): return [.trio]
        case ("中挽昼", "袖口"): return [.duet, .trio]
        case ("小挽昼", "手套"): return [.trio, .duet]
        case ("大挽昼", "发饰"): return [.parade, .treasure]
        case ("中挽昼", "指尖"): return [.secrets, .parade, .treasure]
        case ("小挽昼", "袖边"): return [.parade, .secrets, .treasure]
        case ("蕾米埃尔", "白翼"): return [.wing]
        case ("蕾米埃尔", "夜翼"): return [.moon]
        case ("蕾米埃尔", "羽尖"): return [.tide]
        default: return []
        }
    }
    /// Values are offsets in the source canvas, never per-frame bounding boxes.
    var centerOffset: CGFloat {
        switch self {
        case .dance, .teaDance, .pinkDance: return 91
        case .bird, .cloud: return -0.108 * 533
        case .blade, .dawn: return -0.021 * 585
        case .duet, .secrets: return -0.159 * 555
        default: return 0
        }
    }
    var soleOffset: CGFloat {
        switch self {
        case .dance, .teaDance, .pinkDance: return 32
        case .phone, .teaPhone, .pinkPhone: return 37
        case .spirit, .garden: return 23
        case .bird: return 31
        case .cloud: return 32
        case .blade, .dawn: return 29
        case .trio, .parade: return 6
        case .treasure: return 4
        case .duet, .secrets: return 6
        case .wing, .moon: return 7
        case .tide: return 8
        }
    }

    /// All three sisters are already present when the keepsake appears.
    /// Crossfade the owner's feet at the active pet's location. This offset
    /// stays fixed through the performance, including the little sister's hop.
    func entryOffset(for name: String) -> CGPoint {
        guard self == .treasure else { return .zero }
        switch name {
        case "中挽昼": return CGPoint(x: -224, y: 4)
        case "小挽昼": return CGPoint(x: 273, y: 5)
        default: return CGPoint(x: 8, y: 0)
        }
    }

    /// Each sister can start a shared performance. Register the selected
    /// sister at her own standing height, regardless of the cast size.
    func standingHeight(for name: String, main: CGFloat) -> CGFloat {
        switch (self, name) {
        case (.trio, "中挽昼"): return 713
        case (.parade, "中挽昼"), (.treasure, "中挽昼"): return 710
        case (.trio, "小挽昼"): return 591
        case (.parade, "小挽昼"): return 614
        case (.treasure, "小挽昼"): return 619
        case (.duet, "小挽昼"): return 766
        case (.secrets, "小挽昼"): return 796
        default: return main
        }
    }
    var reel: IdlePack? { IdlePack.find(self) }
}

/// Every exposure can be decoded independently, including when dragging the
/// scrubber backwards. Only the index and a bounded set of images stay in RAM.
final class IdlePack {
    private struct Index: Decodable {
        let revision, width, height, ground, standing, fps: Int
        let rows: [[Int]]
    }
    struct Slice {
        let rect: CGRect
        let range: Range<Int>
    }
    let clip: GameIdle
    let size: CGSize
    let floor, center, height: CGFloat
    let fps: Int
    let frames: [Slice]
    let extent: CGRect
    private let archive: Data
    var count: Int { frames.count }
    var duration: Double { Double(count) / Double(fps) }
    @LibraryCached private static var reels: NSCache<NSString, IdlePack> = {
        let cache = NSCache<NSString, IdlePack>()
        cache.countLimit = GameIdle.allCases.count
        return cache
    }()
    private let decoded: NSCache<NSNumber, IdlePicture> = {
        let cache = NSCache<NSNumber, IdlePicture>()
        cache.totalCostLimit = 14 * 1024 * 1024
        cache.countLimit = 5
        return cache
    }()
    static func find(_ clip: GameIdle) -> IdlePack? {
        let key = clip.rawValue as NSString
        if let cached = reels.object(forKey: key) { return cached }
        guard let pack = IdlePack(clip, directory: resources.appendingPathComponent("Idles")) else { return nil }
        reels.setObject(pack, forKey: key)
        return pack
    }
    init?(_ clip: GameIdle, directory: URL) {
        let base = directory.appendingPathComponent(clip.rawValue)
        let listing = base.appendingPathExtension("json")
        let file = base.appendingPathExtension("frames")
        func length(_ url: URL) -> Int? {
            guard let props = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
                props.isRegularFile == true, props.isSymbolicLink != true else { return nil }
            return props.fileSize
        }
        guard let bytes = length(listing), (64...1_048_576).contains(bytes),
            let data = try? Data(contentsOf: listing),
            let index = try? JSONDecoder().decode(Index.self, from: data),
            index.revision == 1, (32...4096).contains(index.width), (32...4096).contains(index.height),
            (16...index.height).contains(index.ground), (16...index.ground).contains(index.standing),
            (1...120).contains(index.fps), (2...4096).contains(index.rows.count),
            let length = length(file), (128...536_870_912).contains(length)
        else { return nil }
        var slices = [Slice]()
        var union = CGRect.null
        var cursor = 0
        for row in index.rows {
            guard row.count == 5, (1...index.width).contains(row[2]), (1...index.height).contains(row[3]),
                (0...(index.width - row[2])).contains(row[0]), (0...(index.height - row[3])).contains(row[1]),
                (64..<(4 << 20)).contains(row[4]), row[4] <= length - cursor
            else { return nil }
            let rect = CGRect(x: row[0], y: row[1], width: row[2], height: row[3])
            let end = cursor + row[4]
            slices.append(Slice(rect: rect, range: cursor..<end))
            union = union.union(rect)
            cursor = end
        }
        let middle = CGFloat(index.width) / 2 + clip.centerOffset
        guard cursor == length, middle > 0, middle < CGFloat(index.width),
            let mapped = try? Data(contentsOf: file, options: [.alwaysMapped]), mapped.count == cursor
        else { return nil }
        self.clip = clip
        size = CGSize(width: index.width, height: index.height)
        center = middle
        floor = min(CGFloat(index.height), CGFloat(index.ground) + clip.soleOffset)
        height = CGFloat(index.standing)
        fps = index.fps
        extent = union
        frames = slices
        archive = mapped
    }
    func frame(at elapsed: Double, looping: Bool = false) -> Int {
        guard elapsed.isFinite, elapsed > 0 else { return 0 }
        let t = looping ? elapsed.truncatingRemainder(dividingBy: duration) : min(duration, elapsed)
        return min(count - 1, Int(t * Double(fps) + 0.000001))
    }
    func trim() { decoded.removeAllObjects() }
    func cached(_ i: Int) -> IdlePicture? { decoded.object(forKey: NSNumber(value: i)) }
    func decode(_ i: Int) -> IdlePicture? {
        guard frames.indices.contains(i) else { return nil }
        if let cached = cached(i) { return cached }
        let slice = frames[i]
        let bytes = archive.subdata(in: slice.range)
        guard bytes.starts(with: [82, 73, 70, 70]), bytes[8..<12].elementsEqual([87, 69, 66, 80]),
            let source = CGImageSourceCreateWithData(bytes as CFData, nil), CGImageSourceGetCount(source) == 1,
            let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            props[kCGImagePropertyPixelWidth] as? Int == Int(slice.rect.width),
            props[kCGImagePropertyPixelHeight] as? Int == Int(slice.rect.height),
            let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
            image.width == Int(slice.rect.width), image.height == Int(slice.rect.height),
            CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
            let picture = IdlePicture(image, slice.rect)
        else { return nil }
        decoded.setObject(picture, forKey: NSNumber(value: i), cost: image.height * image.bytesPerRow + picture.mask.count)
        return picture
    }
}

/// The small coverage map is produced on the decoder queue. Transparent
/// space between a raised hand and the head must still pass mouse clicks.
final class IdlePicture {
    let image: CGImage
    let rect: CGRect
    let mask: [UInt8]
    let columns, rows: Int
    init?(_ image: CGImage, _ rect: CGRect) {
        self.image = image
        self.rect = rect
        let w = (image.width + 2) / 3, h = (image.height + 2) / 3
        columns = w
        rows = h
        let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let plane = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4 * w,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format) else { return nil }
        plane.setBlendMode(.copy)
        plane.interpolationQuality = .low
        plane.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let pixels = plane.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        mask = (0..<(w * h)).map { pixels[4 * $0 + 3] }
    }
    func contains(_ point: CGPoint, in box: CGRect) -> Bool {
        guard !box.isEmpty, box.contains(point) else { return false }
        let x = Int((point.x - box.minX) * CGFloat(columns) / box.width)
        let y = Int((box.maxY - point.y) * CGFloat(rows) / box.height)
        return mask[min(rows - 1, max(0, y)) * columns + min(columns - 1, max(0, x))] > 38
    }
}

