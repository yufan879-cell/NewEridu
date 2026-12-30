import AppKit
import MetalKit

// Coordinates are measured on a 400-point-wide drawing, from its upper left.
// The weight fields blend at the neck, shoulders, waist and knees. Eyes are
// sampled in the bent head's local space, so lids do not slide on a head turn.
private let metalSource = """
    #include <metal_stdlib>
    using namespace metal;
    struct Vertex { float4 pos [[position]]; float2 uv; };
    vertex Vertex petVertex(uint id [[vertex_id]]) {
        float2 q=float2((id<<1)&2,id&2);
        return {float4(q*float2(2,-2)+float2(-1,1),0,1),q};
    }
    float bell(float2 d,float2 r){float2 k=d/r;return exp(-dot(k,k));}
    float soft(float x){return 1.0-smoothstep(0.0,1.0,abs(x));}
    \(portraitShader)
    \(plumeShader)
    fragment float4 drawPet(Vertex f [[stage_in]], texture2d<float> art [[texture(0)]], texture2d<float> feathers [[texture(1)]], constant float4 *u [[buffer(0)]], constant float *k [[buffer(1)]], device const float2 *offsets [[buffer(2)]]) {
        constexpr sampler s(filter::linear,mip_filter::linear,address::clamp_to_zero);
        float2 size=u[0].xy;
        float h=size.y,t=u[0].z,b=u[0].w;
        float2 p=(f.uv-0.5)*size/0.91+size*0.5;
        float2 l=u[1].xy,r=u[1].zw, c=(l+r)*0.5;
        float2 eye=u[2].xy, gaze=u[2].zw;
        float lean=u[3].x, arm=u[3].y, walk=u[3].z, hop=u[3].w;
        float blink=u[4].x, ear=u[4].y, cloth=u[4].z, sit=u[4].w;
        if(u[9].z>0.) p=u[9].xy+(f.uv-0.5)*u[9].zw;
        if(u[15].y>0.5) {
            float4 fore = u[6].z>.5 ? art.sample(s,p/size) : originalArt(p,size,art,u,k,offsets);
            fore*=smoothstep(.017,.08,fore.a);
            float4 back = featherLayer(p,size,feathers,u,k);
            return (fore+back*(1.-fore.a))*(1.-u[14].z);
        }
        if(u[6].z>0.5) return art.sample(s,p/size);
        if(u[7].x>0.5) return originalArt(p,size,art,u,k,offsets)*(1.-u[14].z);
        float nx=(p.x-200.0)/400.0,y=p.y/h;
        float torso=1.-smoothstep(.34,.92,y);
        p.y+=hop*h - sit*h*.16*(1.-smoothstep(.56,1.,y));
        y=p.y/h;
        float side=tanh((p.x-202.)*.052);
        float leg=smoothstep(.52,.88,y);
        p.y+=h*.018*leg*max(0.,side*walk);
        p.x+=side*leg*walk*17.;
        p.x-=400.*lean*torso*(.85-y)+sin(t*1.4)*1.55*torso;
        p.y+=h*b*.0057*torso;
        float2 hair=u[5].zw;
        float2 hand=u[5].xy;
        p.x-=(p.x-200.)*.012*b*soft((y-.32)*6.);
        float skirt=soft((y-.55)*5.)*smoothstep(.09,.33,abs(nx));
        p.x-=skirt*(sin(t*2.+nx*4.)*2.4+cloth*12.);
        float lock=bell(p-hair,float2(76.,94.));
        p.x-=lock*(sin(t*2.3+nx*5.)*3.6+cloth*19.);
        p.y+=lock*(cos(t*2.1)*1.8+ear*3.);
        float2 d=p-hand;
        float w=bell(d,float2(58.,h*.119));
        p+=w*float2(arm*(10.+d.y*.24),arm*(23.-d.x*.22)+1.9*b);
        float2 delta=p-c;
        float head=bell(delta,float2(103.,100.));
        float above=smoothstep(24.,95.,-delta.y);
        p.x-=ear*above*sign(delta.x)*soft(delta.x/78.)*12.;
        p+=head*(float2(-gaze.x*3.6,-gaze.y*1.8)+float2(delta.y,-delta.x)*(.027*sin(t*1.76)+lean*.3+gaze.x*.036));
        float2 o=distance(p,l)<distance(p,r)?l:r;
        float2 v=(p-o)/eye;
        float around=1.-smoothstep(.9,1.64,length(v));
        float2 uv=p;
        int em=int(u[6].w);
        // Squint or widen the eye locally while keeping the iris anchored.
        if(em==9 || em==10 || em==1 || em==6 || em==7 || em==8) {
            float tilt=(em==7 || em==8) ? -.46:.38;
            uv.y+=(p.y-o.y)*around*.27+tilt*(p.x-o.x)*around*(o.x<c.x?1.:-1.);
        }
        if(em==15 || em==16 || em==27) uv-=.11*(p-o)*around;
        uv-=gaze*eye*.14*around;
        uv.y+=blink*(p.y-o.y)*2.1*around;
        float4 col=art.sample(s,uv/size,bias(-0.27));
        if (eye.x>1.1 && abs(v.x)<1.55 && abs(v.y)<1.45) {
            float curve=.19-.29*v.x*v.x;
            float lash=1.-smoothstep(.09,.24,abs(v.y-curve));
            float4 skin=art.sample(s,(o+float2(0.,eye.y*1.2))/size);
            skin.rgb=mix(skin.rgb,float3(1.,.87,.81),.78);
            float4 closed=mix(float4(skin.rgb,1.),float4(.14,.072,.117,1.),lash*(1.-smoothstep(.83,1.25,abs(v.x))));
            col=mix(col,closed,blink*(1.-smoothstep(1.,1.45,length(v)))*col.a);
        }
        if(eye.x>1.1 && em>0){
            float2 z=(p-o)/eye;
            if(em==14 || em==27) {
                float spark=min(length(z*float2(4.,1.3)),length(z*float2(1.4,4.)));
                col.rgb=mix(col.rgb,float3(1.,.97,.48),(1.-smoothstep(.31,.87,spark))*(1.-blink));
            }
            if(em==13 || em==25 || em==24) {
                float2 q=z*float2(.95,1.);
                float skin=1.-smoothstep(.96,1.4,length(q));
                float cut=em==25 ? min(abs(q.x-q.y),abs(q.x+q.y))*2. : length(q);
                if(em==24) cut=abs(length(q)-.3-.024*(atan2(q.y,q.x)+sin(t*7.)));
                float stroke=1.-smoothstep(.23,.32,cut);
                if(em==24) stroke=1.-smoothstep(.10,.22,cut);
                col.rgb=mix(col.rgb,mix(float3(1.,.87,.81),float3(.15,.075,.11),stroke),skin*col.a);
            }
            if(em==9 || em==10){
                float2 drop=z-float2(o.x<c.x?-.64:.64,1.05+(em==10 ? fract(t*.83)*1.8:.0));
                float seam=1.-smoothstep(.26,.43,length(drop*float2(1.4,.8)));
                col.rgb=mix(col.rgb,float3(.6,.9,1.),seam*.94*col.a);
            }
            if(em==3 || em==2 || em==23){
                float arc=abs(z.y-.47*z.x*z.x+.12);
                float ink=(1.-smoothstep(.11,.26,arc))*(1.-smoothstep(.75,1.22,abs(z.x)));
                float3 smile=mix(float3(1.,.86,.78),float3(.18,.08,.14),ink);
                float opacity=(1.-smoothstep(.95,1.5,length(z)))*(em==23 && o.x>c.x ? 0.:1.);
                col.rgb=mix(col.rgb,smile,opacity*col.a);
            }
        }
        float2 cheek=(p-o-float2(0.,eye.y*1.53))/eye;
        col.rgb=mix(col.rgb,float3(1.,.35,.43),u[6].x*.50*bell(cheek,float2(1.18,.52))*col.a);
        if(u[6].y>0.) col.rgb=mix(col.rgb,float3(dot(col.rgb,float3(.27,.60,.13))),u[6].y);
        return col;
    }
    """
final class PuppetGPU {
    static let shared = PuppetGPU()
    let device: MTLDevice?
    let queue: MTLCommandQueue?
    private init() {
        let metal = MTLCreateSystemDefaultDevice()
        device = metal
        queue = metal?.makeCommandQueue()
    }
    lazy var pipeline: MTLRenderPipelineState? = {
        do {
            guard let device else { return nil }
            let lib = try device.makeLibrary(source: metalSource, options: nil)
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "petVertex")
            d.fragmentFunction = lib.makeFunction(name: "drawPet")
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            return try device.makeRenderPipelineState(descriptor: d)
        } catch {
            journal(error.localizedDescription)
            return nil
        }
    }()
    var gpuSeconds = 0.0
}
struct Pose {
    var cel: CelFrame?
    var strideFrame: WalkFrame?
    var stageWide = false
    var gestureWeight = 0.0, wingBalance = 0.0
    var expressionWeight = 0.0, expressionPhase = 0.0
    var otherArm = 0.0, wrist = 0.0, hipRoll = 0.0, knee = 0.0, ornament = 0.0, spine = 0.0, fringe = 0.0
    var leftLid = 0.0, rightLid = 0.0, leftBrow = 0.0, rightBrow = 0.0, smirk = 0.0, gleam = 0.0, tears = 0.0
    var expression = 0
    var roll = 0.0, nod = 0.0, smile = 0.0, speech = 0.0, widen = 0.0, brows = 0.0, trail = 0.0
    var time = 0.0, breath = 0.0, gaze = CGPoint.zero, lean = 0.0, arm = 0.0, walk = 0.0, hop = 0.0, blink = 0.0,
        ears = 0.0, hair = 0.0, seat = 0.0, blush = 0.0, stone = 0.0
}
protocol CharacterRenderer: AnyObject {
    func update(_ pose: Pose)
    func load(_ name: String, _ style: String)
    func opaque(at point: CGPoint) -> Bool
}
final class Puppet: MTKView, CharacterRenderer, MTKViewDelegate {
    private var texture: MTLTexture?
    private var plumeTexture: MTLTexture?
    private(set) var plumeID = 0.0
    private var rig = Rig("")
    private(set) var original: PortraitRig?
    private var surface: PortraitSurface?
    var viewport = CGRect.zero
    var desktopCanvas = false
    // Normalized in the source image, including the poster's transparent area.
    // The same transform is used for the GPU, picking and gaze.
    private(set) var desktopArt = CGRect(x: 0, y: 0, width: 1, height: 1)
    func registerPortrait(_ detail: String) {
        guard original != nil, let texture else { return }
        let raw = CGFloat(texture.width) / CGFloat(texture.height)
        var band = PosterMask.standingBand(detail)
        if plumeID > 0 {
            // The three layered sheets have a clear strip at the hair and heel.
            band = CGRect(x: 0, y: 0.011, width: 1, height: 0.979)
        } else if detail == "羽尖", let front = PlumeRig.suppliedFront, snapshot === front {
            // The supplied three-view keeps the header gap and the bottom
            // margin so the original landmarks remain at their sheet pixels.
            band = CGRect(x: 0, y: 36.0 / 600, width: 1, height: 554.0 / 600)
        }
        // Include room for moving wrists and loose strands on narrow artwork.
        // Keep exactly the same pixels per body unit before and after expanding.
        let margin = min(0.10, max(0, (0.790 * band.height / raw - 1) * 0.5))
        desktopArt = band.insetBy(dx: -margin, dy: 0)
        aspect = raw * desktopArt.width / desktopArt.height
        needsLayout = true
    }
    func sourcePoint(_ normalized: CGPoint) -> CGPoint {
        CGPoint(x: desktopArt.minX + normalized.x * desktopArt.width,
                y: desktopArt.minY + normalized.y * desktopArt.height)
    }
    func viewPoint(_ pin: CGPoint) -> CGPoint {
        CGPoint(x: (pin.x / 400 - desktopArt.minX) / desktopArt.width,
                y: (pin.y / rig.v[0] - desktopArt.minY) / desktopArt.height)
    }
    var capture = false
    private var stamp = 0, masks = [MTLBuffer]()
    private var coverage: (MTLBuffer, Int, Int, Int)?
    private var wantsStillFrame = true
    var aspect: Double = 0.5
    var snapshot: NSImage?
    var pose = Pose()
    var frames = 0
    var still = false { didSet { if still != oldValue { wantsStillFrame = true } } }
    var exportFrame: URL?
    var valid: Bool { texture != nil && PuppetGPU.shared.pipeline != nil }
    var fallback = NSImageView()
    private var walkPoster = false
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    init() {
        super.init(frame: .zero, device: PuppetGPU.shared.device)
        colorPixelFormat = .bgra8Unorm
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
        clearColor = MTLClearColorMake(0, 0, 0, 0)
        isPaused = true
        enableSetNeedsDisplay = false
        framebufferOnly = false
        delegate = self
        fallback.imageScaling = .scaleProportionallyUpOrDown
        addSubview(fallback)
    }
    required init(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        if walkPoster { fallback.frame = bounds; return }
        let area = desktopCanvas ? DesktopProjection.portrait(in: bounds, aspect: aspect) : bounds
        let art = area.insetBy(dx: area.width * 0.045, dy: area.height * 0.045)
        let w = art.width / desktopArt.width, h = art.height / desktopArt.height
        fallback.frame = CGRect(x: art.minX - desktopArt.minX * w, y: art.maxY - (1 - desktopArt.minY) * h,
                                width: w, height: h)
    }
    func load(_ name: String, _ style: String) {
        stamp += 1
        desktopArt = CGRect(x: 0, y: 0, width: 1, height: 1)
        coverage = nil
        masks.removeAll()
        wantsStillFrame = true
        texture = nil
        pose = Pose()
        surface = nil
        original = style == "原图" ? PortraitRig(name) : nil
        snapshot = loadArt(name, style, limit: style == "原图" && original != nil ? 2048 : 1350)
        let key =
            style == "原图"
            ? Wardrobe.rig(name)
            : ["表情包", "Q 版"].contains(style) ? "chibi" : (style == "夏日" ? "alt" : style == "精致二维" ? "main" : "user")
        rig = Rig(name, key)
        plumeTexture = nil
        plumeID = 0
        var layered: CGImage?
        if original != nil, name == "蕾米埃尔" {
            let item = Wardrobe.choice(name)
            if PlumeRig.usingSheet(name, item) { rig = Rig(name, "outfit") }
            if let spec = PlumeRig.forLook(name, item), let layers = spec.layers(), let back = layers.texture(device) {
                plumeTexture = back
                plumeID = spec.variant
                layered = layers.body
                rig.v = spec.rigValues
            }
        }
        fallback.image = snapshot
        fallback.isHidden = false
        guard let image = layered ?? snapshot?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let w = image.width
        let h = image.height
        aspect = Double(w) / Double(h)
        if key == "user" || rig.v[5] <= 1 || (original != nil && name == "蕾米埃尔") { rig.v[0] = 400 / aspect }
        if let original { surface = PortraitSurface(original, height: rig.v[0]) }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: true)
        d.usage = .shaderRead
        d.storageMode = .shared
        guard let tex = device?.makeTexture(descriptor: d),
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        if let data = ctx.data {
            tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: data, bytesPerRow: w * 4)
        }
        if let command = PuppetGPU.shared.queue?.makeCommandBuffer(), let encoder = command.makeBlitCommandEncoder() {
            encoder.generateMipmaps(for: tex)
            encoder.endEncoding()
            command.commit()
        }
        texture = tex
        fallback.isHidden = valid
    }
    func opaque(at p: CGPoint) -> Bool {
        guard let texture else { return p.x > 0.25 && p.x < 0.75 && p.y > 0.1 && p.y < 0.95 }
        if let (mask, w, h, row) = coverage, p.x >= 0, p.y >= 0, p.x < 1, p.y < 1 {
            let offset = Int(p.y * Double(h)) * row + 4 * Int(p.x * Double(w)) + 3
            return mask.contents().load(fromByteOffset: offset, as: UInt8.self) > 38
        }
        var p = p
        if desktopCanvas && bounds.width > 0 && bounds.height > 0 {
            let frame = DesktopProjection.portrait(in: bounds, aspect: aspect)
            p = CGPoint(x: (p.x * bounds.width - frame.minX) / frame.width,
                        y: 1 - ((1 - p.y) * bounds.height - frame.minY) / frame.height)
        }
        let shift =
            original == nil ? pose.lean * (0.85 - p.y) * max(0, 1 - p.y) : pose.lean * 0.016 * min(1, 2 * (1 - p.y))
        let source = sourcePoint(CGPoint(x: (p.x - 0.5) / 0.91 + 0.5, y: (p.y - 0.5) / 0.91 + 0.5))
        let x = source.x - shift
        let y =
            source.y + pose.hop - pose.seat * (original == nil ? 0.16 : 0.021)
            * min(1, max(0, (1 - p.y) * 2.4))
        guard x >= 0, x < 1, y >= 0, y < 1 else { return false }
        var rgba: UInt32 = 0
        texture.getBytes(
            &rgba, bytesPerRow: 4,
            from: MTLRegionMake2D(Int(x * Double(texture.width)), Int(y * Double(texture.height)), 1, 1), mipmapLevel: 0
        )
        if rgba >> 24 > 38 { return true }
        if let wings = plumeTexture {
            wings.getBytes(&rgba, bytesPerRow: 4,
                           from: MTLRegionMake2D(Int(x * Double(wings.width)), Int(y * Double(wings.height)), 1, 1),
                           mipmapLevel: 0)
            return rgba >> 24 > 38
        }
        return false
    }
    func retire() {
        stamp += 1
        masks.removeAll()
        coverage = nil
        delegate = nil
        releaseDrawables()
        snapshot = nil
        texture = nil
        plumeTexture = nil
        plumeID = 0
        fallback.image = nil
    }
    /// The wardrobe's posters and layered sheets keep transparent margins
    /// in source coordinates. Use the same visible standing band as Companion.
    func loadInspector(_ name: String) {
        load(name, "原图")
        registerPortrait(Wardrobe.choice(name).detail)
    }
    /// The controls, still, timeline and replay use the same camera. Even
    /// when there is no cel yet, the opening pose already has its headroom.
    func inspectorPose(_ input: Pose, face: Bool) -> Pose {
        desktopCanvas = !face
        viewport = face ? (original?.closeup ?? .zero) : .zero
        var p = input
        p.stageWide = !face
        p.cel?.desktop = !face
        p.strideFrame?.desktop = !face
        return p
    }
    func update(_ p: Pose) {
        if still && !wantsStillFrame && exportFrame == nil { return }
        pose = p
        pose.cel?.desktop = desktopCanvas
        pose.strideFrame?.desktop = desktopCanvas
        draw()
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        stamp += 1
        coverage = nil
        masks.removeAll()
        wantsStillFrame = true
    }
    func draw(in view: MTKView) {
        let p = pose
        guard let texture, let pipeline = PuppetGPU.shared.pipeline, let queue = PuppetGPU.shared.queue,
            bounds.width > 0, let buffer = queue.makeCommandBuffer(), let pass = currentRenderPassDescriptor,
            let drawable = currentDrawable, let enc = buffer.makeRenderCommandEncoder(descriptor: pass)
        else { return }
        encode(p, texture, pipeline, enc, drawable.texture)
        wantsStillFrame = false
        // A readback only when the pointer is nearby, or once for a static pose.
        // Never wait for the GPU on the event path. Alpha comes from the completed
        // drawable, so a moving hand or a closed eye uses the same silhouette.
        if capture || still || p.cel != nil || p.strideFrame != nil || p.stageWide {
            readCoverage(buffer, drawable.texture)
        } else if coverage != nil {
            coverage = nil
            stamp += 1
        }
        if frames % 12 == 0 {
            buffer.addCompletedHandler { b in
                let dt = b.gpuEndTime - b.gpuStartTime
                DispatchQueue.main.async { PuppetGPU.shared.gpuSeconds = dt }
            }
        }
        if isAudit, let file = exportFrame {
            exportFrame = nil
            let w = drawable.texture.width
            let h = drawable.texture.height
            let row = (w * 4 + 255) / 256 * 256
            if let mem = device?.makeBuffer(length: row * h, options: .storageModeShared),
                let blit = buffer.makeBlitCommandEncoder()
            {
                blit.copy(
                    from: drawable.texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                    sourceSize: MTLSize(width: w, height: h, depth: 1), to: mem, destinationOffset: 0,
                    destinationBytesPerRow: row, destinationBytesPerImage: row * h)
                blit.endEncoding()
                buffer.commit()
                buffer.waitUntilCompleted()
                if let ctx = CGContext(
                    data: mem.contents(), width: w, height: h, bitsPerComponent: 8, bytesPerRow: row,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue),
                    let result = ctx.makeImage()
                {
                    try? NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:])?.write(to: file)
                }
                return
            }
        }
        buffer.present(drawable)
        buffer.commit()
        frames += 1
    }

    private func encode(
        _ p: Pose, _ texture: MTLTexture, _ pipeline: MTLRenderPipelineState, _ enc: MTLRenderCommandEncoder,
        _ output: MTLTexture
    ) {
        let a = rig.v
        var uniforms: [Float] = [
            400, a[0], p.time, p.breath, a[1], a[2], a[3], a[4], a[5], a[6], Double(p.gaze.x), Double(p.gaze.y), p.lean,
            p.arm, p.walk, p.hop, p.blink, p.ears, p.hair, p.seat, p.blush, p.stone, still ? 1 : 0,
            Double(p.expression),
        ].map { Float($0) }
        uniforms.insert(contentsOf: a[7...10].map(Float.init), at: 20)
        var viewBox = viewport
        if viewBox.isEmpty, desktopCanvas || desktopArt != CGRect(x: 0, y: 0, width: 1, height: 1) {
            let source = desktopArt
            let w = 400 * source.width / DesktopProjection.art
            let h = a[0] * source.height / DesktopProjection.art
            viewBox = CGRect(x: source.midX * 400 - w * 0.5, y: source.midY * a[0] - h * 0.5,
                             width: w, height: h)
            if desktopCanvas {
                // A viewport limited to the portrait would still crop a wrist
                // at its old edge even inside the enlarged Metal drawable.
                let fullWidth = w * DesktopProjection.factor * Double(output.width) / Double(output.height) / aspect
                viewBox = CGRect(x: viewBox.midX - fullWidth * 0.5, y: viewBox.minY - h * DesktopProjection.top,
                                 width: fullWidth, height: h * DesktopProjection.factor)
            }
        }
        uniforms += [
            original == nil ? 0.0 : 1.0, p.roll, p.nod, p.smile, p.speech, p.widen, p.brows, p.trail,
            viewBox.midX, viewBox.midY, viewBox.width, viewBox.height,
            p.otherArm, p.wrist, p.hipRoll, p.knee, p.ornament, p.spine, p.fringe, p.smirk,
            p.leftLid, p.rightLid, p.leftBrow, p.rightBrow, p.gleam, p.tears, 0, 0,
            p.expressionWeight, p.expressionPhase, p.strideFrame?.alpha ?? p.cel?.renderAlpha ?? 0, p.gestureWeight,
            p.wingBalance, plumeID, 0, 0,
        ].map(Float.init)
        // Own this frame's immutable field until the command buffer retires.
        // A completely opaque alternate drawing does not sample the portrait.
        var field: MTLBuffer?
        if let surface, !still, (p.strideFrame?.alpha ?? p.cel?.renderAlpha ?? 0) < 1 {
            let map = surface.frame(p)
            field = map.withUnsafeBytes {
                device?.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)
            }
            if field != nil {
                uniforms[62] = Float(surface.columns)
                uniforms[63] = Float(surface.rows)
            }
        }
        if let field {
            enc.setFragmentBuffer(field, offset: 0, index: 2)
        } else {
            var zero = SIMD2<Float>.zero
            enc.setFragmentBytes(&zero, length: MemoryLayout.size(ofValue: zero), index: 2)
        }
        let landmarks = original?.constants ?? Array(repeating: Float(0), count: 57)
        landmarks.withUnsafeBytes { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentTexture(texture, index: 0)
        enc.setFragmentTexture(plumeTexture ?? texture, index: 1)
        uniforms.withUnsafeBytes { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0) }
        if desktopCanvas || p.cel != nil || p.strideFrame != nil || p.stageWide {
            let w = Double(output.width)
            let h = Double(output.height)
            if (p.strideFrame?.alpha ?? p.cel?.renderAlpha ?? 0) < 1 {
                // A viewport already rounded to the portrait's pixel size has
                // the same sampling grid as idle. Do not re-fit a second time.
                if !desktopCanvas && abs(w - h * aspect) > max(1.5,aspect + 0.25) {
                    let fitted = min(h, w / max(0.1, aspect))
                    enc.setViewport(
                        MTLViewport(
                            originX: (w - fitted * aspect) / 2, originY: h - fitted, width: fitted * aspect, height: fitted,
                            znear: 0, zfar: 1))
                }
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                enc.setViewport(MTLViewport(originX: 0, originY: 0, width: w, height: h, znear: 0, zfar: 1))
            }
            if let stride = p.strideFrame, stride.alpha > 0 {
                stride.draw(enc, output.width, output.height, p)
            } else if let cel = p.cel, cel.renderAlpha > 0 { cel.draw(enc, output.width, output.height, p) }
        } else {
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        enc.endEncoding()
    }
    private func readCoverage(_ buffer: MTLCommandBuffer, _ target: MTLTexture) {
        let w = target.width
        let h = target.height
        let row = (w * 4 + 255) / 256 * 256
        let ticket = stamp
        let recycled = masks.popLast()
        guard
            let memory =
                (recycled?.length == row * h
                    ? recycled : device?.makeBuffer(length: row * h, options: .storageModeShared)),
            let blit = buffer.makeBlitCommandEncoder()
        else { return }
        blit.copy(
            from: target, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: w, height: h, depth: 1), to: memory, destinationOffset: 0,
            destinationBytesPerRow: row, destinationBytesPerImage: row * h)
        blit.endEncoding()
        buffer.addCompletedHandler { [weak self] command in
            guard command.status == .completed else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.stamp == ticket else { return }
                if let old = self.coverage, self.masks.count < 2 { self.masks.append(old.0) }
                self.coverage = (memory, w, h, row)
            }
        }
    }
    // Render to an isolated Metal target without creating a visible desktop window.
    func proof(_ p: Pose, width: Int, height: Int) -> CGImage? {
        guard isAudit else { return nil }
        return raster(p,width:width,height:height)
    }

    // A paused, off-screen preview may have no drawable until the user
    // scrolls. Keep a still of the same Metal pose across window resizes.
    func previewStride(_ p: Pose, paused: Bool) {
        if paused, let next=p.strideFrame {
            if walkPoster, let old=pose.strideFrame, old.direction==next.direction,
               old.art.key==next.art.key, old.clock.phase==next.clock.phase {return}
            if let image=raster(p,width:440,height:440) {
                pose=p
                walkPoster=true
                fallback.frame=bounds
                fallback.image=NSImage(cgImage:image,size:NSSize(width:220,height:220))
                fallback.isHidden=false
                return
            }
        }
        walkPoster=false
        fallback.isHidden=valid
        update(p)
    }
    // The gallery also uses this for single-frame inspection. Always render
    // at display resolution instead of stretching a 216-pixel tile.
    func galleryStill(_ p: Pose, side: Int) -> CGImage? {
        raster(p, width: side, height: side)
    }
    private func raster(_ p: Pose, width: Int, height: Int) -> CGImage? {
        guard let device, let texture, let pipeline = PuppetGPU.shared.pipeline,
            let b = PuppetGPU.shared.queue?.makeCommandBuffer()
        else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.storageMode = .shared
        descriptor.usage = [.renderTarget]
        guard let target = device.makeTexture(descriptor: descriptor) else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].storeAction = .store
        guard let enc = b.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encode(p, texture, pipeline, enc, target)
        if capture { readCoverage(b, target) }
        b.commit()
        b.waitUntilCompleted()
        guard b.status == .completed else { return nil }
        PuppetGPU.shared.gpuSeconds = b.gpuEndTime - b.gpuStartTime
        let row = width * 4
        guard
            let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: row,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        else { return nil }
        target.getBytes(ctx.data!, bytesPerRow: row, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return ctx.makeImage()
    }
}
