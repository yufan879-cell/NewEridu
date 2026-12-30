import AppKit
import MetalKit
import simd

typealias WalkPoint = SIMD2<Double>
extension SIMD2 where Scalar == Double {
    func rotated(_ angle: Double) -> Self {
        let c = cos(angle)
        let s = sin(angle)
        return Self(c * x - s * y, s * x + c * y)
    }
    var angle: Double { atan2(y, x) }
}
extension Array where Element == Double {
    func walkPoint(_ n: Int) -> WalkPoint { WalkPoint(self[n], self[n + 1]) }
}

/// Atlas addresses use a common 768 by 512 drawing board. The two legs have
/// separate sole, heel and ankle positions, including asymmetric footwear.
struct WalkLayer: Decodable {
    let kind: String
    let values: [Double]
}
struct WalkBind: Decodable {
    // image, hip, shoulder, neck, eye, mouth, eye radius, hair tip, hairline top
    let body: [Double]
    // lengths in drawing units, leg and sleeve widths, center adjustment
    let size: [Double]
    // leg  = image, hip, knee, ankle, heel, toeX
    // arm  = image, shoulder, elbow, wrist, fingertip
    let legs, arms: [[Double]]
    // kind and [image, attachment pin, garment anchor, scale, roll, depth]
    let extras: [WalkLayer]

    var hip: WalkPoint { body.walkPoint(1) }
    var shoulder: WalkPoint { body.walkPoint(3) }
    var neck: WalkPoint { body.walkPoint(5) }
    var eye: WalkPoint { body.walkPoint(7) }
    var length: Double { size[0] }
    var height: Double { hip.y - body[14] + length }
    var ids: [Int] { ([body] + legs + arms + extras.map(\.values)).map { Int($0[0]) } }

    func valid(_ count: Int) -> Bool {
        guard body.count == 15, size.count == 5, legs.count == 2, arms.count == 2,
            legs.allSatisfy({ $0.count == 10 }), arms.allSatisfy({ $0.count == 9 }),
            extras.allSatisfy({ $0.values.count == 8 }), (100...800).contains(length), height > 240
        else { return false }
        return ids.allSatisfy { $0 >= 0 && $0 < count }
    }
}
struct WalkSheet: Decodable {
    let width, height: Int
    let boxes: [[Int]]
    let cuts: [[[Int]]]
}

/// Artwork stays in the user's workspace. Build only textures required by
/// this outfit. GPU uploads share the render queue so a cold start cannot
/// display an unfinished mip level.
struct WalkSprite {
    let texture: MTLTexture
    let origin, extent: WalkPoint
    private let coverage: [UInt64]
    var bytes: Int { texture.allocatedSize + coverage.count * MemoryLayout<UInt64>.stride }
    func contains(_ p: WalkPoint) -> Bool {
        let uv = (p - origin) / extent
        guard uv.x >= 0, uv.x < 1, uv.y >= 0, uv.y < 1 else { return false }
        let x = Int(uv.x * Double(texture.width))
        let y = Int(uv.y * Double(texture.height))
        let i = y * texture.width + x
        return coverage[i >> 6] & (UInt64(1) << (i & 63)) != 0
    }
    init?(_ source: CGImage, _ sheet: WalkSheet, _ number: Int) {
        let b = sheet.boxes[number]
        guard b.count == 4, sheet.cuts.indices.contains(number) else { return nil }
        let w = b[2]
        let h = b[3]
        guard w > 0, h > 0, b[0] >= 0, b[1] >= 0, b[0] + w <= sheet.width, b[1] + h <= sheet.height,
            let region = source.cropping(to: CGRect(x: b[0], y: b[1], width: w, height: h)),
            let canvas = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let raw = canvas.data
        else { return nil }
        canvas.draw(region, in: CGRect(x: 0, y: 0, width: w, height: h))
        let mask = raw.assumingMemoryBound(to: UInt8.self)
        for i in stride(from: 0, to: w * h * 4, by: 4) {
            let alpha = Int(mask[i + 3])
            if alpha <= 49 {
                raw.storeBytes(of: UInt32(0), toByteOffset: i, as: UInt32.self)
            } else if alpha < 118 {
                let a = Int(256 * softEdge(Double(alpha - 49) / 69))
                for j in i..<(i + 4) { mask[j] = UInt8(Int(mask[j]) * a / 256) }
            }
        }
        for row in sheet.cuts[number]
        where row.count == 3 && row[0] >= 0 && row[0] < h && row[1] >= 0 && row[2] <= w && row[1] < row[2] {
            memset(raw.advanced(by: 4 * (row[0] * w + row[1])), 0, (row[2] - row[1]) * 4)
        }
        // Keep a one-bit mask for picking the moving layers. No GPU read
        // or synchronization is necessary on the AppKit input path.
        var hit = [UInt64](repeating: 0, count: (w * h + 63) / 64)
        for i in 0..<(w * h) where mask[i * 4 + 3] >= 86 { hit[i >> 6] |= UInt64(1) << (i & 63) }
        coverage = hit
        let gpu = PuppetGPU.shared
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: true)
        descriptor.storageMode = .shared
        descriptor.usage = .shaderRead
        guard let tex = gpu.device?.makeTexture(descriptor: descriptor), let cmd = gpu.queue?.makeCommandBuffer(),
            let blit = cmd.makeBlitCommandEncoder()
        else { return nil }
        tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: raw, bytesPerRow: w * 4)
        blit.generateMipmaps(for: tex)
        blit.endEncoding()
        cmd.commit()
        texture = tex
        let unit = WalkPoint(768 / Double(sheet.width), 512 / Double(sheet.height))
        origin = WalkPoint(Double(b[0]), Double(b[1])) * unit
        extent = WalkPoint(Double(w), Double(h)) * unit
    }
}
final class WalkArt {
    let key: String
    let rig: WalkBind
    let gait: WalkStyle
    let images: [Int: WalkSprite]
    @LibraryCached private static var dir = resources.appendingPathComponent("Stride")
    @LibraryCached private static var sheets: [String: WalkSheet] = loadJSON(dir.appendingPathComponent("parts.json")) ?? [:]
    @LibraryCached private static var bindings: [String: WalkBind] = loadJSON(dir.appendingPathComponent("rigs.json")) ?? [:]
    @LibraryCached private static var cache: NSCache<NSString, WalkArt> = {
        let pool = NSCache<NSString, WalkArt>()
        pool.totalCostLimit = 28 << 20
        return pool
    }()
    static func available(_ key: String) -> Bool {
        guard let sheet = sheets[key], let rig = bindings[key], WalkStyle.all[key] != nil else { return false }
        return rig.valid(sheet.boxes.count)
    }
    static func find(_ key: String) -> WalkArt? {
        if let item = cache.object(forKey: key as NSString) { return item }
        guard let item = WalkArt(key) else { return nil }
        let bytes = item.images.values.reduce(0) { $0 + $1.bytes }
        cache.setObject(item, forKey: key as NSString, cost: bytes)
        return item
    }
    private static let prefetch = DispatchQueue(label: "NewEridu.walk.prepare", qos: .utility)
    static func finishPrefetch() { prefetch.sync {} }
    static func prepare(_ key: String) {
        guard available(key), cache.object(forKey: key as NSString) == nil else { return }
        prefetch.async { autoreleasepool { _ = WalkArt.find(key) } }
    }
    private init?(_ key: String) {
        guard Self.available(key), let layout = Self.sheets[key], let config = Self.bindings[key],
            let style = WalkStyle.all[key],
            WalkPipeline.shared.state != nil, WalkPipeline.shared.grid != nil,
            let source = CGImageSourceCreateWithURL(Self.dir.appendingPathComponent(key + "4.png") as CFURL, nil),
            let sheet = CGImageSourceCreateImageAtIndex(
                source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
            sheet.width == layout.width, sheet.height == layout.height
        else { return nil }
        self.key = key
        rig = config
        gait = style
        var result = [Int: WalkSprite]()
        for number in Set(config.ids) {
            guard let part = WalkSprite(sheet, layout, number) else { return nil }
            result[number] = part
        }
        images = result
    }
}
