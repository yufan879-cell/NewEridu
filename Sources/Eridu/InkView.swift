import AppKit

final class InkView: NSView {
    weak var owner: Companion?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    private let ink = NSColor(srgbRed: 0.08, green: 0.09, blue: 0.105, alpha: 0.95)
    private let lime = NSColor(srgbRed: 0.8, green: 0.98, blue: 0.29, alpha: 1)
    private func plate(_ rect: CGRect, _ color: NSColor, _ radius: Double = 9, _ stroke: NSColor? = nil) {
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        color.setFill()
        path.fill()
        if let stroke {
            stroke.setStroke()
            path.lineWidth = 1.5
            path.stroke()
        }
    }
    private func type(_ s: String, _ c: CGPoint, _ scale: Double, _ color: NSColor = .white) {
        let string = NSAttributedString(
            string: s, attributes: [.font: NSFont.systemFont(ofSize: scale, weight: .heavy), .foregroundColor: color])
        let size = string.size()
        string.draw(at: CGPoint(x: c.x - size.width / 2, y: c.y - size.height / 2))
    }
    private func icon(_ symbol: String, _ rect: CGRect, _ color: NSColor) {
        guard
            let src = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(
                .init(paletteColors: [color]))
        else { return }
        let factor = min(rect.width / src.size.width, rect.height / src.size.height)
        let w = src.size.width * factor
        let h = src.size.height * factor
        src.draw(in: CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h))
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let p = owner else { return }
        let w = bounds.width
        let h = bounds.height
        let beat = p.action == "敲笔" ? sin((instant - p.start) * 18) * 6 : 0
        if p.dropping {
            plate(bounds.insetBy(dx: 5, dy: 7), lime.withAlphaComponent(0.14), 24, lime)
            plate(CGRect(x: w * 0.2, y: 8, width: w * 0.6, height: 23), ink)
            type("松开，交给我", CGPoint(x: w / 2, y: 19), 11, lime)
        }
        if let url = Station.shared.badgeURLs.first {
            let r = p.fileRect
            let amount = Station.shared.badgeURLs.count
            if amount > 1 { plate(r.offsetBy(dx: 4, dy: 4), ink, 9, lime) }
            plate(r, ink, 9, .white)
            NSWorkspace.shared.icon(forFile: url.path).draw(in: r.insetBy(dx: 4, dy: 4))
            let badge = CGRect(x: r.maxX - 13, y: r.maxY - 12, width: 25, height: 18)
            plate(badge, lime, 8)
            type(String(amount), CGPoint(x: badge.midX, y: badge.midY), 11, ink)
        }
        let r = p.propRect.offsetBy(dx: 0, dy: beat)
        let c = CGPoint(x: r.midX, y: r.midY)
        let size = min(r.width, r.height)
        let tint = NSColor(p.data.color)
        switch p.prop {
        case .none: break
        case .stump:
            let rect = CGRect(x: w * 0.33, y: 6, width: w * 0.34, height: h * 0.32)
            plate(rect, .brown, 12, ink)
            for k in 1...4 {
                plate(
                    CGRect(x: rect.minX + rect.width * Double(k) / 5, y: 15, width: 2, height: rect.height * 0.6),
                    ink.withAlphaComponent(0.3))
            }
            let ring = CGRect(x: rect.minX, y: rect.maxY - 14, width: rect.width, height: 23)
            for i in 0...2 { plate(ring.insetBy(dx: Double(i) * 7, dy: Double(i) * 3), .systemOrange, 10, .brown) }
            type("＋  ＋", CGPoint(x: w / 2, y: rect.midY), 14)
        case .note, .book:
            plate(r, ink, 7)
            let paper = r.insetBy(dx: 2, dy: 2)
            plate(paper, .white, 6)
            if p.prop == .note {
                for k in -2...2 {
                    plate(
                        CGRect(x: r.minX + 5, y: c.y + CGFloat(k) * 3, width: r.width - 10, height: 0.65), .lightGray, 0
                    )
                }
                icon("music.note", r.insetBy(dx: size * 0.23, dy: size * 0.2), ink)
            } else {
                icon("book.closed.fill", r.insetBy(dx: 6, dy: 6), tint)
            }
        case .card, .flip:
            let frame = r.insetBy(dx: -9, dy: 5)
            plate(frame, p.prop == .card ? .white : lime, 7, ink)
            type(p.prop.rawValue, c, min(12, frame.width / 4.6), ink)
        default:
            let symbols: [Overlay: String] = [
                .shield: "shield.lefthalf.filled", .pen: "pencil.tip", .bird: "bird.fill",
                .cursor: "cursorarrow.click.2", .feather: "leaf.fill", .sun: "sun.max.fill",
                .melon: "circle.grid.cross.fill", .file: "doc.fill", .tea: "cup.and.saucer.fill",
                .pile: "doc.on.doc.fill", .headphone: "headphones",
            ]
            var frame = r
            if p.prop == .shield { frame = CGRect(x: w * 0.23, y: h * 0.15, width: w * 0.54, height: h * 0.35) }
            if p.prop == .pile {
                for i in 0...8 {
                    icon(
                        "doc.fill",
                        CGRect(
                            x: w * Double(i) / 10, y: h * (0.03 + Double(i % 3) * 0.07), width: w * 0.31,
                            height: h * 0.35), i % 2 == 0 ? .white : tint)
                }
            }
            if p.prop == .feather { frame = frame.insetBy(dx: Double(p.feathers) * 3, dy: Double(p.feathers) * 3) }
            if p.prop == .cursor { frame.origin.x -= sin((instant - p.start) * 10) * 13 }
            plate(frame, ink, frame.width * 0.38, .white)
            icon(symbols[p.prop] ?? "star", frame.insetBy(dx: 6, dy: 6), p.prop == .sun ? .yellow : tint)
        }
        let badges = p.current != "原图" || p.option.reactionBadges
        if badges && p.name == "千夏" && ["挥手", "惊讶", "害羞"].contains(p.action) {
            let f = p.model.frame
            icon("headphones", CGRect(x: f.maxX - 33, y: f.maxY - f.height * 0.27, width: 26, height: 27), tint)
        }
        let faces = [
            "开心": "✧", "大笑": "HA!", "微笑": "◡", "害羞": "♡", "脸红": "⁄⁄⁄", "傲娇": "哼", "生气": "💢", "气鼓鼓": "╬", "委屈": "🥹",
            "流泪": "💧", "无语": "…", "黑线": "┊┊┊", "豆豆眼": "• · •", "星星眼": "✦ ✦", "问号脸": "？", "震惊": "!!", "石化": "🪨",
            "灵魂出窍": "👻", "疲惫": "唉", "困倦": "Zz", "打瞌睡": "zZ", "得意": "★", "坏笑": "✧", "晕乎乎": "◎﹏◎", "装死": "× ×", "偷看": "◉",
            "兴奋": "!!", "睡觉": "Zzz", "成功": "✓", "失败": "？", "惊讶": "?!", "专注": "✎", "练习": "✦", "打哈欠": "～", "发呆": "…",
            "拎起": "!",
        ]
        let value = p.action.isEmpty && p.current == "表情包" ? p.option.face : p.action
        if !p.model.isHidden, badges || p.option.customReactions[value] != nil, let face = faces[value] {
            let rr = CGRect(
                x: w * 0.67, y: h * 0.63 + sin((instant - p.start) * 6) * 3, width: max(34, w * 0.24),
                height: max(26, w * 0.17))
            if let filename = p.option.customReactions[value], let img = loadArt(p.name, filename, limit: 130) {
                img.draw(in: rr)
            } else {
                plate(rr, ink, 14, .white)
                type(face, CGPoint(x: rr.midX, y: rr.midY), min(19, w * 0.078), lime)
            }
        }
        if !p.bubble.isEmpty {
            let maxWidth = max(80, w - 18)
            let s = CaptionPages.attributed(p.bubble, width: w)
            let ht = min(CaptionPages.maxHeight(CGSize(width: w, height: h)), CaptionPages.height(s, width: w))
            let width = min(maxWidth, max(54, ceil(s.size().width) + 22))
            let box = CGRect(x: (w - width) / 2, y: h - ht - 4, width: width, height: ht)
            plate(box, ink, 12, NSColor.white.withAlphaComponent(0.56))
            s.draw(
                with: box.insetBy(dx: 9, dy: 6),
                options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])
        }
    }
}
