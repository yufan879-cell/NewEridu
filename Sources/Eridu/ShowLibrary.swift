import AppKit
import ImageIO
import simd

/// Measured in sheet pixels. The rectangles may overlap for a long ribbon or
/// feather. Only the ownership spans belonging to another cel are excluded.
private struct ShowSheet: Decodable {
    let width, height: Int
    let boxes, floor: [[Int]]
    let cuts: [[[Int]]]
}

struct ShowPlacement {
    let anchorX: Double
    let ground: Double
    let standingHeight: Double
    let maxReach: Double
    let side: Int
    let winged: Bool
    let lowerWing: Bool
    let point: CGPoint
    let scale: Double
}

/// Both drawings share a registration line and a viewing distance, even when
/// the second pose crouches. Never load a partial pair or a different look.
final class ShowPair {
    let first: CelMesh
    let second: CelMesh
    init(_ first: CelMesh, _ second: CelMesh) {
        self.first = first
        self.second = second
    }
}

enum ShowLibrary {
    @LibraryCached private static var dir = resources.appendingPathComponent("Shows")
    @LibraryCached private static var sheets: [String: ShowSheet] = loadJSON(dir.appendingPathComponent("index.json")) ?? [:]
    // Landmarks authored on a 768x512 reference grid. Signed coordinates
    // distinguish already closed/obscured features from animatable ones.
    @LibraryCached static var marks: [String: [[Double]]] = loadJSON(dir.appendingPathComponent("marks.json")) ?? [:]
    @LibraryCached private static var vectors: [String: [ShowBridge]] = {
        var result = [String: [ShowBridge]]()
        for (id, row) in marks {
            guard let sheet = sheets[id], sheet.height > 0,
                row.count == 8, sheet.floor.count == 8, row.allSatisfy({ $0.count >= 20 }),
                sheet.floor.allSatisfy({ $0.count == 2 })
            else { continue }
            let ratio = Double(sheet.width) * 512 / (768 * Double(sheet.height))
            result[id] = row.enumerated().map { i, pin in
                ShowBridge(
                    pin, detail: String(id.dropLast()), aspect: ratio,
                    floor: Double(sheet.floor[i][1]) * 512 / Double(sheet.height))
            }
        }
        return result
    }()
    static func approach(_ detail: String, slot: Int, key: Int, neighbor: Int, u: Double, act: inout CelAct) {
        guard u < 1, let line = vectors[sheetID(detail, slot)] else { return }
        let first = slot >= 8 ? 0 : slot % 4 * 2
        guard line.indices.contains(first + key), line.indices.contains(first + neighbor) else { return }
        line[first + key].approach(line[first + neighbor], weight: softEdge(1 - u), act: &act)
    }
    private static let prefetch = DispatchQueue(label: "NewEridu.show.prepare", qos: .userInitiated)
    static func finishPrefetch() { prefetch.sync {} }
    /// Decode during the lead-in. Rendering can still request the same immutable
    /// pair synchronously after a seek, on memory pressure, or in a cold test.
    static func prepare(_ piece: ActingClip) {
        guard let detail = piece.detail, let slot = piece.slot, (0...8).contains(slot) else { return }
        let issued = instant
        prefetch.async {
            guard instant - issued < 0.4 else { return }
            for i in slot...(slot == 8 ? 11 : slot) {
                autoreleasepool { _ = pair(detail, i, title: piece.title) }
            }
            _ = ShowAccent.ready
        }
    }
    @LibraryCached private static var atlasCache: NSCache<NSString, CGImage> = {
        let c = NSCache<NSString, CGImage>()
        c.totalCostLimit = 20 << 20
        return c
    }()
    @LibraryCached private static var drawings: NSCache<NSString, CGImage> = {
        let c = NSCache<NSString, CGImage>()
        c.totalCostLimit = 18 << 20
        return c
    }()
    @LibraryCached private static var pairs: NSCache<NSString, ShowPair> = {
        let c = NSCache<NSString, ShowPair>()
        c.totalCostLimit = 24 << 20
        return c
    }()
    static func sheetID(_ detail: String, _ slot: Int) -> String { detail + String(slot / 4 + 1) }
    static func available(_ detail: String, _ slot: Int) -> Bool {
        guard (0..<12).contains(slot) else { return false }
        let id = sheetID(detail, slot)
        guard let sheet = sheets[id], let pins = marks[id], sheet.boxes.count == 8,
            sheet.cuts.count == 8, sheet.floor.count == 8, pins.count == 8
        else { return false }
        let i = slot % 4 * 2
        return [i, i + 1].allSatisfy {
            (20...22).contains(pins[$0].count) && sheet.boxes[$0].count == 4 && sheet.floor[$0].count == 2
        }
    }
    private static func atlas(_ id: String, _ meta: ShowSheet) -> CGImage? {
        if let hit = atlasCache.object(forKey: id as NSString) { return hit }
        guard let source = CGImageSourceCreateWithURL(dir.appendingPathComponent(id + ".png") as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(
                source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
            image.width == meta.width, image.height == meta.height
        else { return nil }
        atlasCache.setObject(image, forKey: id as NSString, cost: image.width * image.height * 4)
        return image
    }
    static func drawing(_ detail: String, _ slot: Int, _ key: Int) -> CGImage? {
        guard available(detail, slot), key == 0 || key == 1 else { return nil }
        let id = sheetID(detail, slot)
        let i = slot % 4 * 2 + key
        let cacheID = (id + "#" + String(i)) as NSString
        if let hit = drawings.object(forKey: cacheID) { return hit }
        guard let meta = sheets[id], let source = atlas(id, meta) else { return nil }
        let b = meta.boxes[i]
        let w = b[2]
        let h = b[3]
        guard w > 0, h > 0, b[0] >= 0, b[1] >= 0, b[0] + w <= meta.width, b[1] + h <= meta.height,
            let image = source.cropping(to: CGRect(x: b[0], y: b[1], width: w, height: h)),
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let raw = ctx.data
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let rgba = raw.assumingMemoryBound(to: UInt8.self)
        // Alpha testing before mip generation avoids a tinted rectangle on
        // light and dark desktops. Attenuate premultiplied RGB and A together.
        let cutOff = id == "扩音器2" && i < 4 ? 131 : 58
        let full = cutOff + 79
        for p in stride(from: 0, to: w * h * 4, by: 4) {
            let a = Int(rgba[p + 3])
            if a >= full { continue }
            if a <= cutOff {
                raw.storeBytes(of: UInt32(0), toByteOffset: p, as: UInt32.self)
            } else {
                let factor = Int(softEdge(Double(a - cutOff) / 79) * 256)
                for j in p..<(p + 4) { rgba[j] = UInt8((Int(rgba[j]) * factor) >> 8) }
            }
        }
        for span in meta.cuts[i]
        where span.count == 3 && span[0] >= 0 && span[0] < h
            && span[1] >= 0 && span[2] <= w && span[1] < span[2]
        {
            memset(raw.advanced(by: (span[0] * w + span[1]) * 4), 0, (span[2] - span[1]) * 4)
        }
        guard let frame = ctx.makeImage() else { return nil }
        drawings.setObject(frame, forKey: cacheID, cost: w * h * 4)
        return frame
    }
    static func pair(_ detail: String, _ slot: Int, title: String) -> ShowPair? {
        let id = sheetID(detail, slot)
        let cacheID = (detail + "#" + String(slot)) as NSString
        if let hit = pairs.object(forKey: cacheID) { return hit }
        guard available(detail, slot), let sheet = sheets[id], let pins = marks[id] else { return nil }
        let first = slot % 4 * 2
        let xScale = Double(sheet.width) / 768
        let yScale = Double(sheet.height) / 512
        func anchor(_ i: Int) -> Double {
            let p = pins[i]
            let b = sheet.boxes[i]
            let a = p.count > 20 ? p[20] : p[6]
            return a * xScale - Double(b[0])
        }
        func floorY(_ i: Int) -> Double {
            let p = pins[i]
            let floor = p.count > 21 ? p[21] * yScale : Double(sheet.floor[i][1])
            return floor - Double(sheet.boxes[i][1])
        }
        let group = slot >= 8 ? 0...7 : first...(first + 1)
        let reach = group.map { i in max(anchor(i), Double(sheet.boxes[i][2]) - anchor(i)) }.max()!
        // All three tea boards use one orthographic lens. Do not follow
        // a curtsy or a raised bell with a change in magnification.
        let height = detail == "铃铛" ? 676.0 : Double(group.map { sheet.boxes[$0][3] }.max()!)
        func build(_ index: Int) -> CelMesh? {
            let i = first + index
            let b = sheet.boxes[i]
            let a = pins[i]
            guard let img = drawing(detail, slot, index) else { return nil }
            func pt(_ j: Int) -> SIMD2<Double> {
                SIMD2(abs(a[j]) * xScale - Double(b[0]), a[j + 1] * yScale - Double(b[1]))
            }
            let l = pt(0)
            let r = pt(2)
            let mouth = pt(4)
            let hip = pt(6)
            let el = pt(8)
            let wl = pt(10)
            let er = pt(12)
            let wr = pt(14)
            let tip = pt(16)
            let secondary = pt(18)
            let eye = (l + r) * 0.5
            let rad = yScale * (["扩音器", "手心", "铃铛", "手套", "袖边"].contains(detail) ? 16.8 : 13.3)
            let neck = eye + SIMD2((hip.x - eye.x) * 0.27, rad * 1.07)
            let shoulder = neck + SIMD2((hip.x - neck.x) * 0.13, rad * 0.30)
            let wing = ["白翼", "夜翼", "羽尖"].contains(detail)
            let half = rad * (wing ? 0.98 : 1.07)
            let foot = SIMD2(anchor(i), floorY(i))
            let side = a[16] < 0 ? 0 : (simd_distance(wl, tip) < simd_distance(wr, tip) ? -1 : 1)
            let root = detail == "羽尖" ? hip : shoulder
            let prop = side == 0 ? root : (side < 0 ? wl : wr)
            let eyes = min(rad * 0.245, simd_distance(l, r) * 0.305)
            let mouthWidth = a[4] > 0 ? rad * 0.219 : 0.0
            let lower = detail == "羽尖"
            let joint: CelMesh.Joints = [
                "head": [eye.x, eye.y - rad * 0.18, rad, rad * 1.15],
                "neck": [neck.x, neck.y], "hip": [hip.x, hip.y],
                "left": [shoulder.x - half, shoulder.y, el.x, el.y, wl.x, wl.y],
                "right": [shoulder.x + half, shoulder.y, er.x, er.y, wr.x, wr.y],
                "leg": [hip.x, hip.y, (hip.x + foot.x) / 2, (hip.y + foot.y) / 2, foot.x, foot.y],
                "tail": [root.x, root.y, secondary.x, secondary.y, rad * (wing ? 1.6 : 1.04)],
                "prop": [
                    prop.x, prop.y, tip.x, tip.y, rad * (wing && side == 0 ? 1.6 : (detail == "扩音器" ? 0.78 : 0.48)),
                ],
                "eyes": [l.x, l.y, a[0] > 0 ? eyes : 0, r.x, r.y, a[2] > 0 ? eyes : 0],
                "mouth": [mouth.x, mouth.y, mouthWidth],
            ]
            let registration = ShowPlacement(
                anchorX: foot.x, ground: foot.y, standingHeight: height, maxReach: reach,
                side: side, winged: wing, lowerWing: lower, point: CGPoint(x: tip.x, y: tip.y), scale: yScale)
            return CelMesh(
                DrawnPose(title: title, frame: img), detail, slot >= 8 ? i : index, joint, registration: registration)
        }
        guard let a = build(0), let b = build(1) else { return nil }
        let pair = ShowPair(a, b)
        pairs.setObject(pair, forKey: cacheID, cost: a.tex.allocatedSize + b.tex.allocatedSize)
        return pair
    }
}
