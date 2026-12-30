import AppKit

let dir = URL(fileURLWithPath: ".build/Eridu.iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for n in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = CGFloat(n * scale)
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        let transform = NSAffineTransform()
        transform.scale(by: size / 1024)
        transform.concat()
        let black = NSColor(srgbRed: 0.075, green: 0.086, blue: 0.11, alpha: 1)
        let lime = NSColor(srgbRed: 0.8, green: 1, blue: 0.27, alpha: 1)
        let dark = NSBezierPath(roundedRect: NSRect(x: 90, y: 90, width: 844, height: 844), xRadius: 193, yRadius: 193)
        NSGradient(starting: NSColor(white: 0.23, alpha: 1), ending: black)?.draw(in: dark, angle: -60)
        func shape(_ pts: [(Int, Int)], _ color: NSColor) {
            let path = NSBezierPath()
            for (i, p) in pts.enumerated() {
                let at = CGPoint(x: p.0, y: p.1)
                if i == 0 { path.move(to: at) } else { path.line(to: at) }
            }
            path.close()
            color.setFill()
            path.fill()
        }
        shape([(256, 500), (255, 809), (425, 663), (621, 663), (782, 810), (755, 512)], lime)
        lime.setFill()
        NSBezierPath(roundedRect: NSRect(x: 214, y: 281, width: 596, height: 353), xRadius: 151, yRadius: 151).fill()
        black.setFill()
        NSBezierPath(roundedRect: NSRect(x: 276, y: 349, width: 472, height: 212), xRadius: 92, yRadius: 92).fill()
        for i in [380, 567] { shape([(i, 398), (i + 52, 398), (i + 87, 512), (i + 35, 512)], lime) }
        shape([(706, 264), (767, 328), (810, 328), (749, 264)], .white)
        shape([(629, 264), (690, 328), (733, 328), (672, 264)], .white)
        image.unlockFocus()
        try NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(
            to: dir.appendingPathComponent("icon_\(n)x\(n)" + (scale == 2 ? "@2x" : "") + ".png"))
    }
}
