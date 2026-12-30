import CoreGraphics
import Foundation

/// Geometry uses the AppKit global coordinate system (Y increases upward).
/// Pass each display's visibleFrame to leave space for the Dock and menu bar.
enum ScreenLayout {
    private static func usable(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite && rect.origin.y.isFinite && rect.width.isFinite && rect.height.isFinite
            && rect.size.width > 0 && rect.size.height > 0 && rect.maxX.isFinite && rect.maxY.isFinite
            && !rect.isNull && !rect.isInfinite
    }

    static func constrained(_ frame: CGRect, screens: [CGRect], primary: CGRect) -> CGRect {
        let displays = screens.filter(usable)
        // During a reconfiguration macOS can transiently report no screens.
        // Keep an already valid position until a fresh visible frame arrives.
        guard let home = usable(primary) ? primary : displays.first else {
            return usable(frame) ? frame : .zero
        }
        var best = home
        var area: CGFloat = 0
        if usable(frame) {
            for screen in displays.isEmpty ? [home] : displays {
                let overlap = screen.intersection(frame)
                guard !overlap.isNull, !overlap.isEmpty else { continue }
                let next = overlap.width * overlap.height
                if next > area || (next == area && screen == home) {
                    best = screen
                    area = next
                }
            }
        }
        let w = frame.size.width.isFinite && frame.size.width > 0 ? frame.size.width : min(220, best.width)
        let h = frame.size.height.isFinite && frame.size.height > 0 ? frame.size.height : min(312.5, best.height)
        let scale = min(1, best.width / w, best.height / h)
        let width = min(best.width, w * scale)
        let height = min(best.height, h * scale)
        let right = best.maxX - width
        let top = best.maxY - height
        // A disconnected display no longer intersects the panel. Recall to
        // the same lower-right inset as a newly created companion.
        let x = area > 0 ? frame.origin.x : right - 12
        let y = area > 0 ? frame.origin.y : best.minY + 12
        return CGRect(x: max(best.minX, min(right, x)), y: max(best.minY, min(top, y)), width: width, height: height)
    }
}
