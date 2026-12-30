import AppKit
import QuartzCore

/// The room, pointer and saved positions always use the original pet rectangle.
/// A wide sword stroke can use pixels on either side of it. The extra pixels
/// are transparent to hit testing and never participate in room layout.
struct StageMargins: Equatable {
    var left: CGFloat = 0, right: CGFloat = 0, bottom: CGFloat = 0, top: CGFloat = 0
    init() {}
    init(around box: CGRect, showing content: CGRect) {
        guard !content.isEmpty else { return }
        left = ceil(max(0, box.minX - content.minX))
        bottom = ceil(max(0, box.minY - content.minY))
        right = ceil(max(0, content.maxX - box.maxX))
        top = ceil(max(0, content.maxY - box.maxY))
    }
    func outer(_ f: CGRect) -> CGRect {
        CGRect(x: f.minX - left, y: f.minY - bottom,
               width: f.width + left + right, height: f.height + bottom + top)
    }
    func inner(_ f: CGRect) -> CGRect {
        CGRect(x: f.minX + left, y: f.minY + bottom,
               width: max(0, f.width - left - right), height: max(0, f.height - bottom - top))
    }
}

final class DesktopStage: NSView {
    let actor: Companion
    var margins = StageMargins()
    var fitting = false
    init(_ pet: Companion, rect: CGRect) {
        actor = pet
        super.init(frame: rect)
        wantsLayer = true
        // Keep the Metal drawable and the frame player attached permanently.
        // This also prevents an intermediate, scaled drawable on a change of pose.
        addSubview(pet.model)
        addSubview(pet.gameStage)
        addSubview(pet)
        sync()
    }
    required init?(coder: NSCoder) { fatalError() }
    override func resizeSubviews(withOldSize oldSize: NSSize) { sync() }
    func sync() {
        let origin = CGPoint(x: -margins.left, y: -margins.bottom)
        if bounds.origin != origin { setBoundsOrigin(origin) }
        let rect = CGRect(origin: .zero, size: margins.inner(bounds).size)
        if actor.frame != rect { actor.frame = rect }
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return actor.bounds.contains(local) ? actor : nil
    }
    func show(_ content: CGRect) {
        guard !fitting, let window, !actor.bounds.isEmpty else { return }
        let next = StageMargins(around: actor.bounds, showing: content)
        guard next != margins else { return }
        let original = margins.inner(window.frame)
        fitting = true
        defer { fitting = false }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        margins = next
        let target = next.outer(original)
        if window.frame != target { window.setFrame(target, display: false, animate: false) }
        sync()
        CATransaction.commit()
    }
}

extension NSWindow {
    private var stageMargins: StageMargins { (contentView as? DesktopStage)?.margins ?? StageMargins() }
    var petFrame: CGRect { stageMargins.inner(frame) }
    func placePet(_ rect: CGRect) {
        let target = stageMargins.outer(rect)
        if target != frame { setFrame(target, display: false, animate: false) }
    }
    func movePet(_ point: CGPoint) {
        setFrameOrigin(CGPoint(x: point.x - stageMargins.left, y: point.y - stageMargins.bottom))
    }
}

/// All distances are in multiples of the normal portrait's fitted canvas.
/// The bottom and top gutters are for travel and airborne poses.
enum DesktopProjection {
    static let art: CGFloat = 0.91, bottom: CGFloat = 0.065, top: CGFloat = 0.205
    static let padding = (1 - art) * 0.5
    static let factor = 1 + bottom + top
    static let fullAspect: CGFloat = 1.30
    static let previewAspect = fullAspect / factor
    static let floor = 1 - (bottom + padding) / factor
    static func drawingHeight(_ full: CGFloat) -> CGFloat { full / factor * art }
    static func portrait(in box: CGRect, aspect: CGFloat) -> CGRect {
        let h = box.height / factor
        return CGRect(x: box.midX - h * aspect * 0.5, y: box.minY + h * bottom, width: h * aspect, height: h)
    }
    static func canvas(center: CGFloat, y: CGFloat, height: CGFloat, width: CGFloat) -> CGRect {
        CGRect(x: center - width * 0.5, y: y - height * bottom, width: width, height: height * factor)
    }
}

