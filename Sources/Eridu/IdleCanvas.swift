import AppKit
import QuartzCore

/// The frame rectangles are in top-left image coordinates. The desktop and
/// the preview both use this one bottom-left layer placement.
struct IdlePlacement {
    let scale: CGFloat
    let center, floor: CGFloat
    let origin: CGPoint
    init(_ pack: IdlePack, in bounds: CGRect, height: CGFloat? = nil, baseline: CGFloat = 0, anchor: CGFloat? = nil,
         entry: CGPoint = .zero) {
        if let height {
            scale = max(1, height) / pack.height
            center = anchor ?? bounds.midX
            floor = baseline
            origin = CGPoint(x: center - (pack.center + entry.x) * scale, y: floor + (pack.floor + entry.y) * scale)
            return
        }
        // The control-room preview has a fixed frame. Only here do the full
        // sword path, guests and FX participate in choosing the magnification.
        let e = pack.extent
        let padding: CGFloat = 5
        let safe = bounds.insetBy(dx: padding, dy: padding)
        let sx = max(1, safe.width) / max(1, e.width)
        let sy = max(1, safe.height) / max(1, e.height)
        let k = min(sx, sy)
        let desiredX = bounds.midX - e.midX * k
        let desiredY = bounds.midY + e.midY * k
        let left = max(safe.minX - k * e.minX, min(desiredX, safe.maxX - k * e.maxX))
        let top = max(safe.minY + k * e.maxY, min(desiredY, safe.maxY + k * e.minY))
        origin = CGPoint(x: left, y: top)
        center = left + pack.center * k
        floor = top - pack.floor * k
        scale = k
    }
    func box(_ crop: CGRect) -> CGRect {
        CGRect(x: origin.x + scale * crop.minX, y: origin.y - scale * crop.maxY,
               width: crop.width * scale, height: crop.height * scale)
    }
}

final class IdleCanvas: NSView {
    private let cell = CALayer()
    private let shade = CALayer()
    private let worker = DispatchQueue(label: "NewEridu.IdleCanvas", qos: .userInitiated, attributes: .concurrent)
    private var pack: IdlePack?
    private(set) var index: Int?
    private var picture: IdlePicture?
    private var generation = 0, requested = 0, inFlight = 0, ahead = 0
    private var running = false
    private var pending = Set<Int>()
    private var prepared = [Int: IdlePicture]()
    private var desiredHeight: CGFloat?
    private var baseline: CGFloat = 0
    private var anchor: CGFloat?
    private var entry: CGPoint = .zero
    private(set) var failed = false
    private(set) var placement: IdlePlacement?
    var ready: Bool { picture != nil && !failed }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        cell.minificationFilter = .trilinear
        cell.magnificationFilter = .linear
        cell.contentsGravity = .resize
        cell.actions = ["contents": NSNull(), "position": NSNull(), "bounds": NSNull(), "opacity": NSNull()]
        shade.actions = cell.actions
        shade.magnificationFilter = .linear
        layer?.addSublayer(shade)
        layer?.addSublayer(cell)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); align() }

    func register(height: CGFloat, baseline: CGFloat, anchor: CGFloat? = nil, entry: CGPoint = .zero) {
        desiredHeight = height
        self.entry = entry
        self.anchor = anchor
        self.baseline = baseline
        align()
    }
    private func align() {
        guard let pack, bounds.width >= 12, bounds.height >= 12 else { return }
        let map = IdlePlacement(pack, in: bounds, height: desiredHeight, baseline: baseline, anchor: anchor, entry: entry)
        placement = map
        if desiredHeight == nil {
            let band = CGRect(x: 0, y: pack.floor - 44, width: pack.size.width, height: 88)
            shade.frame = map.box(band)
        } else { shade.contents = nil }
        if let picture { cell.frame = map.box(picture.rect) }
    }
    func opaque(at point: CGPoint) -> Bool {
        picture?.contains(point, in: cell.frame) ?? false
    }
    func stop() {
        generation &+= 1
        pack?.trim()
        pack = nil
        picture = nil
        placement = nil
        cell.contents = nil
        shade.contents = nil
        index = nil
        running = false
        failed = false
        requested = 0
        ahead = 0
        pending.removeAll()
        prepared.removeAll()
    }
    /// A 60 Hz desktop has ten spare ticks per second for 50 fps artwork.
    /// After a brief stall, use them to show the next drawings in order.
    /// The wall clock still owns the end time. A larger stall, lower frame
    /// limit, new clip, or final exposure goes straight to the requested frame.
    /// Scrubbing and the variable-speed inspector use show() directly.
    func play(_ reel: IdlePack, at frame: Int, rate: Int) {
        var next = frame
        if rate >= 60, rate > reel.fps, running, pack === reel, let index,
           frame < reel.count - 1, (2...3).contains(frame - index) {
            next = index + 1
        }
        show(reel, at: next, running: true, lookahead: rate >= 45 ? 2 : 0)
    }
    func show(_ reel: IdlePack, at frame: Int, running: Bool, lookahead: Int = 2) {
        if pack !== reel {
            stop()
            pack = reel
            align()
        }
        requested = min(reel.count - 1, max(0, frame))
        self.running = running
        ahead = running ? min(2, max(0, lookahead)) : 0
        if index != requested, let image = prepared[requested] ?? reel.cached(requested) {
            install(image, at: requested)
        }
        prepared = prepared.filter { $0.key > requested && $0.key <= requested + ahead }
        pump()
    }
    private func install(_ image: IdlePicture, at i: Int) {
        picture = image
        index = i
        if let placement { cell.frame = placement.box(image.rect) }
        if desiredHeight == nil, let pack {
            shade.contents = image.shadow(in: pack)
        }
        cell.contents = image.image
    }
    /// At most two decodes per view, including callbacks from cancelled generations.
    /// A scrub or a low-rate desk only needs one exposure at a time.
    private func pump() {
        guard let reel = pack, !failed else { return }
        let limit = ahead > 0 ? 2 : 1
        let last = min(requested + ahead, reel.count - 1)
        for frame in requested...last where frame != index && !pending.contains(frame) && prepared[frame] == nil {
            if let picture = reel.cached(frame) {
                if frame == requested { install(picture, at: frame) } else { prepared[frame] = picture }
                continue
            }
            guard inFlight < limit else { break }
            let token = generation
            pending.insert(frame)
            inFlight += 1
            worker.async { [weak self] in
                let image = autoreleasepool { reel.decode(frame) }
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.inFlight -= 1
                    if self.generation == token && self.pack === reel {
                        self.pending.remove(frame)
                        if let image {
                            let delta = frame - self.requested
                            if delta == 0 ||
                                (self.running && delta < 0 && (delta >= -3 || self.index == nil)
                                    && (self.index ?? -1) < frame) {
                                self.install(image, at: frame)
                            } else if delta > 0 && delta <= self.ahead {
                                self.prepared[frame] = image
                            }
                        } else { self.failed = true }
                    }
                    self.pump()
                }
            }
        }
    }
}

private extension IdlePicture {
    /// A low resolution contact strip only for the review stage.
    /// Integrate the matte above the sole, so a raised leg stops darkening
    /// the floor. Several feet, including a guest's, can be grounded at once.
    func shadow(in pack: IdlePack) -> CGImage? {
        let w = 128, h = 13
        let step = rect.height / CGFloat(rows)
        let depth = min(119, pack.height * 0.13)
        let start = min(rows, max(0, Int((pack.floor - depth - rect.minY) / step)))
        let end = min(rows, max(start, Int((pack.floor + 18 - rect.minY) / step)))
        guard end > start else { return nil }
        let dx = rect.width / CGFloat(columns) * CGFloat(w) / pack.size.width
        let origin = rect.minX * CGFloat(w) / pack.size.width
        let distance: [Int] = (0..<columns).map { column in
            let x = origin + (CGFloat(column) + 0.5) * dx
            return min(w - 1, max(0, Int(x)))
        }
        var band = [Float](repeating: 0, count:w)
        for j in start..<end {
            let above = pack.floor - rect.minY - (CGFloat(j)+0.5) * step
            let k = Float(dx * step / depth * max(0, min(1, 1-above/depth)))
            let from = j * columns
            for i in 0..<columns where mask[from+i] > 112 { band[distance[i]] += k }
        }
        let alpha = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let out = CGContext(data:nil, width:w, height:h, bitsPerComponent:8, bytesPerRow:w*4,
            space:CGColorSpaceCreateDeviceRGB(), bitmapInfo:alpha),
            let bytes = out.data?.assumingMemoryBound(to:UInt8.self) else { return nil }
        out.clear(CGRect(x: 0, y: 0, width: w, height: h))
        for i in 0..<w {
            var core: Float = 0, glow: Float = 0
            for j in max(0, i-15)...min(w-1, i+15) where band[j] > 0 {
                let d = Float(i-j) * Float(pack.size.width/CGFloat(w))
                core += band[j] * exp(-d*d/1120)
                glow += band[j] * exp(-d*d/7900)
            }
            for j in 0..<h {
                let dy = Float(j-6)
                let v = core * 63 * exp(-dy*dy/1.62) + glow * 11.5 * exp(-dy*dy/8.8)
                bytes[(j*w+i)*4+3] = UInt8(min(136,v))
            }
        }
        return out.makeImage()
    }
}
