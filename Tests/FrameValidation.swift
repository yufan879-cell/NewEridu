import SwiftUI
import UniformTypeIdentifiers

struct FrameValidation {
    static var checks = 0
    static func assertIt(_ label: String, _ result: @autoclosure () -> Bool) {
        precondition(result(), label)
        print("✓", label)
        checks += 1
    }
    static func solid(_ r: CGFloat, _ b: CGFloat, _ alpha: CGFloat, width: Int = 48) -> CGImage {
        let c = CGContext(
            data: nil, width: width, height: 72, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(red: r, green: 0, blue: b, alpha: alpha)
        c.fill(CGRect(x: 0, y: 0, width: width, height: 72))
        return c.makeImage()!
    }
    static func save(_ images: [CGImage], _ name: String) -> URL {
        let u = appHome.appendingPathComponent(name)
        let type = (images.count == 1 ? UTType.png : .gif).identifier as CFString
        let target = CGImageDestinationCreateWithURL(u as CFURL, type, images.count, nil)!
        for img in images { CGImageDestinationAddImage(target, img, nil) }
        precondition(CGImageDestinationFinalize(target))
        return u
    }
    @MainActor static func run() throws {
        precondition(isAudit)
        let red = solid(1, 0, 0.8)
        let blue = solid(0, 1, 0.6)
        let first = save([red], "2.png")
        let second = save([blue], "10.png")
        let gif = save([blue, red], "loop.gif")
        let odd = save([solid(1, 1, 0.4, width: 50)], "bad.png")
        let original = try Data(contentsOf: first)
        let n = "动画验收"
        try Kits.create(n, image: first)
        let dir = packURL(n)
        let files = try FrameAssets.sequence([second, first], in: dir)
        let gifFrames = try FrameAssets.sequence([gif], in: dir)
        assertIt("序列和 GIF 均解出两帧", files.count == 2 && gifFrames.count == 2)
        let firstThumb = FrameAssets.preview(dir.appendingPathComponent(files[0]))!
        assertIt("自然排序 2 先于 10", NSBitmapImageRep(cgImage: firstThumb).colorAt(x: 0, y: 0)!.redComponent > 0.85)
        var o = room.opt(n)
        o.sequences["待机"] = files
        o.sequences["挥手"] = gifFrames
        assertIt("待机第一帧", FrameAssets.frame(n, o, "", elapsed: 0) == files[0])
        assertIt("待机第二帧", FrameAssets.frame(n, o, "", elapsed: 0.1) == files[1])
        assertIt("指定动作循环", FrameAssets.frame(n, o, "挥手", elapsed: 0.2) == gifFrames[0])
        assertIt("未绑定动作回退", FrameAssets.frame(n, o, "生气", elapsed: 2) == nil)
        o.sequences["测试"] = ["../../private.png", files[1]]
        assertIt("拒绝越界文件", FrameAssets.frame(n, o, "测试", elapsed: 0) == nil)
        o.sequences["测试"] = nil
        let bg = try FrameAssets.composite([first, second], in: dir)
        let fg = try FrameAssets.composite([second, first], in: dir)
        let c1 = NSBitmapImageRep(cgImage: FrameAssets.preview(dir.appendingPathComponent(bg))!).colorAt(x: 0, y: 0)!
        let c2 = NSBitmapImageRep(cgImage: FrameAssets.preview(dir.appendingPathComponent(fg))!).colorAt(x: 0, y: 0)!
        assertIt(
            "按图层顺序合成并保留透明度",
            c1.blueComponent > c1.redComponent && c2.redComponent > c2.blueComponent && c1.alphaComponent < 1)
        let before = try fm.contentsOfDirectory(atPath: dir.path).count
        assertIt("拒绝单帧伪动画", (try? FrameAssets.sequence([first], in: dir)) == nil)
        assertIt("拒绝异尺寸图层", (try? FrameAssets.composite([first, odd], in: dir)) == nil)
        assertIt("拒绝异尺寸序列", (try? FrameAssets.sequence([first, odd], in: dir)) == nil)
        assertIt("出错无残余半成品", (try? fm.contentsOfDirectory(atPath: dir.path))?.count == before)
        assertIt("保留原图", (try? Data(contentsOf: first)) == original)
        o.styles["叠色"] = bg
        for direction in FrameAssets.directions { o.referenceViews[direction] = try Kits.image(first, under: dir) }
        room.prefs.options[n] = o
        room.save()
        let exported = try Kits.export(n, under: appHome)
        let copy = "导入验收"
        try Kits.read(exported, as: copy)
        let check = room.opt(copy)
        assertIt("重导角色包保留动作序列", check.sequences == o.sequences)
        assertIt("重导角色包保留三视图", check.referenceViews == o.referenceViews && check.referenceViews.count == 3)
        assertIt("重导角色包保留合成外观", check.styles == o.styles)
        print("角色工坊通过", checks, "项")
    }
}
