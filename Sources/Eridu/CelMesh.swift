import MetalKit
import simd

// A triangulated drawing, joint transforms in bind-pose coordinates. Alpha
// follows the original contour. The GPU also uses this mesh for hit testing.
private let celCode = """
    #include <metal_stdlib>
    using namespace metal;
    struct Vary { float4 pos [[position]]; float2 uv; };
    vertex Vary dance(uint i [[vertex_id]], constant float4 *k [[buffer(0)]], constant float2 *offset [[buffer(1)]]) {
        float2 uv=float2(i%73,i/73)/float2(72,92);
        float2 coord=uv*float2(18,23);
        uint2 cell=min(uint2(coord),uint2(17,22));
        uint j=cell.y*19+cell.x;
        float2 t=coord-float2(cell);
        float2 delta=mix(mix(offset[j],offset[j+1],t.x),mix(offset[j+19],offset[j+20],t.x),t.y);
        float2 screen=((uv-.5)*k[0].xy+delta)*k[10].z/k[0].zw + k[10].xy;
        return {float4(screen*float2(2,-2)+float2(-1,1),0,1),uv};
    }
    fragment float4 paint(Vary f [[stage_in]],texture2d<float> img [[texture(0)]],constant float4 *k [[buffer(0)]]) {
        constexpr sampler s(filter::linear,mip_filter::linear,address::clamp_to_edge);
        float2 size=k[0].xy, p=f.uv*size;
        float lod=max(0.,log2(max(length(dfdx(p)),length(dfdy(p))))-.18);
        float4 col=img.sample(s,f.uv,level(lod));
        if(distance(p,k[1].xy)<k[1].z*1.6 && col.a>.92) {
            float2 gap=k[12].xy-k[11].xy;
            float2 axis=length(gap)>.5 ? normalize(gap) : float2(1,0);
            float2 normal=float2(-axis.y,axis.x);
            for(int j=11;j<=12;j++) {
                float w=k[j].z;
                if(w<.5) continue;  // eyelid already closed, or hidden by hair
                float2 d=p-k[j].xy;
                float2 e=float2(dot(d,axis),dot(d,normal))/w;
                float lid=k[j].w;
                if(length(e)<1.54) {
                    float2 aim=k[14].xy/max(1.,length(k[14].xy))*(1.-smoothstep(.05,.65,lid));
                    float4 eye=img.sample(s,(p-w*aim*(1.-smoothstep(.28,1.19,length(e)))*.16)/size,level(lod));
                    col.rgb=mix(col.rgb,eye.rgb,smoothstep(.92,.99,eye.a));
                    float cover=(1.-smoothstep(.8,1.27,length(e*float2(.86,1.13))))*smoothstep(.12,.86,lid);
                    float3 light=img.sample(s,(k[j].xy+normal*w*1.06)/size,level(lod)).rgb;
                    float3 skin=mix(float3(1.,.899,.85),light,.65*smoothstep(.68,.98,light.r));
                    col.rgb=mix(col.rgb,skin,cover);
                    float arc=abs(e.y-.27+.31*e.x*e.x);
                    float stroke=(1.-smoothstep(.048,.21,arc))*(1.-smoothstep(.81,1.12,abs(e.x)));
                    col.rgb=mix(col.rgb,float3(.19,.118,.179),stroke*smoothstep(.49,.92,lid));
                }
                float2 blush=(e-float2(j==11?-.46:.46,1.13))*float2(.8,1.92);
                col.rgb=mix(col.rgb,float3(1.,.42,.50),.42*k[14].z*exp(-dot(blush,blush)));
            }
            if(k[13].z>.5) {
                float2 d=p-k[13].xy;
                float2 v=float2(dot(d,axis),dot(d,normal))/k[13].z;
                float amount=k[13].w;
                if(length(v)<1.5) {
                    float dyn=dot(v,v);
                    float jaw=amount*.23*exp(-dyn)*(1.-smoothstep(.78,1.46,length(v)));
                    float4 lip=img.sample(s,(p-normal*v.y*k[13].z*jaw)/size,level(lod));
                    float open=(1.-smoothstep(.60,.94,length(v*float2(1.28,2.3))))*saturate(amount);
                    float3 tint=mix(float3(.42,.12,.18),float3(1.,.48,.51),smoothstep(-.12,.25,v.y));
                    col.rgb=mix(mix(col.rgb,lip.rgb,smoothstep(.92,.99,lip.a)*smoothstep(.0,.06,abs(amount))),tint,open);
                }
            }
        }
        return float4(min(col.rgb,float3(col.a)),col.a)*k[10].w;
    }
    """

private final class CelPipeline {
    static let shared = CelPipeline()
    let pipe: MTLRenderPipelineState?
    let grid: MTLBuffer?
    init() {
        var idx: [UInt16] = []
        for y in 0..<92 {
            for x in 0..<72 {
                let i = UInt16(y * 73 + x)
                idx += [i, i + 1, i + 73, i + 73, i + 1, i + 74]
            }
        }
        let device = PuppetGPU.shared.device
        grid = device?.makeBuffer(bytes: idx, length: idx.count * 2)
        do {
            let lib = try device?.makeLibrary(source: celCode, options: nil)
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib?.makeFunction(name: "dance")
            d.fragmentFunction = lib?.makeFunction(name: "paint")
            let target = d.colorAttachments[0]!
            target.pixelFormat = .bgra8Unorm
            target.isBlendingEnabled = true
            target.sourceRGBBlendFactor = .one
            target.sourceAlphaBlendFactor = .one
            target.destinationRGBBlendFactor = .one
            target.destinationAlphaBlendFactor = .one
            pipe = try device?.makeRenderPipelineState(descriptor: d)
        } catch {
            journal(error.localizedDescription)
            if isAudit { print(error.localizedDescription) }
            pipe = nil
        }
    }
}

#if CEL_GEOMETRY_TEST
extension CGImage {
    var allocatedSize: Int { bytesPerRow * height }
}
#endif

final class CelMesh {
    typealias Joints = [String: [Double]]
    @LibraryCached static var map: [String: [Joints]] = loadJSON(resources.appendingPathComponent("PoseBones.json")) ?? [:]
    @LibraryCached static var pool: NSCache<NSString, CelMesh> = {
        let cache = NSCache<NSString, CelMesh>()
        cache.totalCostLimit = 18 << 20
        return cache
    }()
    let title, detail: String
    let index: Int
    #if CEL_GEOMETRY_TEST
    // Headless geometry checks still load and crop the original drawings.
    let tex: CGImage
    #else
    let tex: MTLTexture
    #endif
    let coords: [Float]
    let duration: Double
    let registration: ShowPlacement?
    static func find(_ name: String, look: Costume, _ i: Int) -> CelMesh? {
        guard look.stage != nil, let list = map[look.detail], list.indices.contains(i) else { return nil }
        let key = (name + look.detail + String(i)) as NSString
        if let hit = pool.object(forKey: key) { return hit }
        let images = DrawnPose.images(name, look)
        guard images.indices.contains(i), let mesh = CelMesh(images[i], look.detail, i, list[i]) else { return nil }
        pool.setObject(mesh, forKey: key, cost: mesh.tex.allocatedSize)
        return mesh
    }
    init?(_ image: DrawnPose, _ detail: String, _ i: Int, _ joints: Joints, registration: ShowPlacement? = nil) {
        self.registration = registration
        self.title = image.title
        self.detail = detail
        index = i
        switch image.title {
        case "静坐听风", "坐读手记", "悬空打坐", "倚剑小憩", "蜷身打盹": duration = 4.65
        case "踏步突进", "疾步冲刺", "接花轻跃", "纵身应援", "跃起欢呼": duration = 2.86
        default: duration = 3.68
        }
        let w = image.frame.width
        let h = image.frame.height
        #if CEL_GEOMETRY_TEST
        tex = image.frame
        #else
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: true)
        d.usage = .shaderRead
        d.storageMode = .shared
        guard let made = PuppetGPU.shared.device?.makeTexture(descriptor: d),
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let cmd = PuppetGPU.shared.queue?.makeCommandBuffer(), let blit = cmd.makeBlitCommandEncoder(),
            CelPipeline.shared.pipe != nil, CelPipeline.shared.grid != nil
        else { return nil }
        ctx.draw(image.frame, in: CGRect(x: 0, y: 0, width: w, height: h))
        made.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: ctx.data!, bytesPerRow: w * 4)
        blit.generateMipmaps(for: made)
        blit.endEncoding()
        cmd.commit()
        tex = made
        #endif
        let fields = [
            "head": 4, "neck": 2, "hip": 2, "left": 6, "right": 6, "leg": 6, "tail": 5, "prop": 5, "eyes": 6,
            "mouth": 3,
        ]
        guard fields.allSatisfy({ joints[$0.key]?.count == $0.value }),
            joints.values.joined().allSatisfy({ $0.isFinite && abs($0) < 65536 }),
            joints["head"]![2] > 0, joints["head"]![3] > 0
        else { return nil }
        var a = [Double(w), Double(h), 0, 0]
        for key in ["head", "neck", "hip", "left", "right", "leg"] { a += joints[key]! }
        let tail = joints["tail"]!
        let prop = joints["prop"]!
        let eyes = joints["eyes"]!
        a += [tail[4], prop[4]]
        a += tail.prefix(4)
        a += prop.prefix(4)
        a += [0, 0, 0, 0, eyes[0], eyes[1], eyes[2], 0, eyes[3], eyes[4], eyes[5], 0]
        a += joints["mouth"]!
        a += [0, 0, 0, 0, 0]
        coords = a.map(Float.init)
    }
}

// One continuous displacement field for the entire drawing. Each control
// cell is subdivided 4x4 by Metal. A 19x24 float2 grid fits setVertexBytes.
struct CelSurface {
    typealias V = SIMD2<Float>
    static let columns = 19, rows = 24
    let step: V
    let displacement: [V]

    init(_ k: [Float], _ transforms: [simd_float4x4], roll: Double) {
        let columns = Self.columns, rows = Self.rows
        let count = columns * rows
        func point(_ i: Int) -> V { [k[i], k[i + 1]] }
        let pitch = point(0) / V(Float(columns - 1), Float(rows - 1))
        step = pitch
        let center = point(0) * 0.5
        let head = point(4), radius = point(6)
        let r = radius.x
        func smooth(_ a: Float, _ b: Float, _ v: Float) -> Float {
            let x = min(1, max(0, (v - a) / (b - a)))
            return x * x * (3 - 2 * x)
        }
        func project(_ p: V, _ bone: Int) -> V {
            let q = transforms[bone] * SIMD4(p.x, p.y, 0, 1)
            return center + (V(q.x, q.y) - center) / max(0.5, 1 - q.z / (5 * k[1]))
        }
        // Keep perspective translation, but never foreshorten the drawing
        // between the eyes. Protect every cell touched by an eye or mouth.
        let origin = project(head, 1)
        let angle = Float(max(-15, min(15, roll))) * .pi / 180
        let axis = V(cos(angle), sin(angle))
        let normal = V(-axis.y, axis.x)
        var bounds = [SIMD4<Float>]()
        var locks = [SIMD4<Float>]()
        bounds.reserveCapacity(count)
        locks.reserveCapacity(count)
        for y in 0..<rows {
            for x in 0..<columns {
                let p = V(Float(x), Float(y)) * pitch
                let delta = p - head
                let face = origin + delta.x * axis + delta.y * normal
                func touches(_ i: Int, _ size: V) -> Bool {
                    let d = simd_abs(p - point(i)) - pitch
                    return d.x <= size.x && d.y <= size.y
                }
                func feature(_ i: Int) -> Bool { touches(i, V(repeating: 1.5 * k[i + 2])) }
                let fixed = touches(4, radius * 0.66) || feature(44) || feature(48) || feature(52)
                func encode(_ q: V) -> SIMD4<Float> {
                    let d = q - p
                    return [d.x, d.y, -d.x, -d.y]
                }
                locks.append(fixed ? encode(face) : SIMD4(repeating: .infinity))
                if fixed {
                    bounds.append(encode(face))
                    continue
                }
                func strand(_ a: Int, _ width: Float) -> V {
                    let start = point(a)
                    let segment = point(a + 2) - start
                    let t = simd_dot(p - start, segment) / max(1, simd_length_squared(segment))
                    let d = simd_length(p - start - min(1, max(0, t)) * segment)
                    return [1 - smooth(0.26, 1.66, d / max(1, width)), smooth(-0.12, 0.51, t)]
                }
                let floor = smooth(k[11] - 0.62 * r, k[11] + 1.8 * r, p.y)
                var q = p + (1 - floor) * (project(p, 0) - p)
                func chain(_ root: Int, _ bone: Int, _ width: Float) {
                    let a = strand(root, width)
                    let b = strand(root + 2, width * 0.91)
                    let weight = max(a.x * a.y, b.x)
                    if weight <= 0 { return }
                    // Distance to both segments stays meaningful for a folded
                    // arm, even if the wrist comes back to the shoulder.
                    let bend = b.x / max(0.0001, a.x + b.x)
                    let upper = project(p, bone)
                    let target = upper + bend * (project(p, bone + 1) - upper)
                    q += weight * (target - q)
                }
                chain(24, 6, 0.84 * r)
                chain(12, 2, 0.69 * r)
                chain(18, 4, 0.69 * r)
                let tail = strand(32, k[30]), prop = strand(36, k[31])
                q += tail.x * tail.y * (project(p, 8) - q)
                q += prop.x * prop.y * (project(p, 9) - q)
                q += (1 - smooth(0.94, 1.97, simd_length(delta / radius))) * (face - q)
                bounds.append(encode(q))
            }
        }
        // The min/max distance envelopes bound each displacement derivative
        // along a grid edge. This also bounds every bilinear subcell. Even at
        // both shear limits det(J) >= (1 - .18)^2 - .27^2 > .59.
        let dx = SIMD4<Float>(0.18, 0.27, 0.18, 0.27) * pitch.x
        let dy = SIMD4<Float>(0.27, 0.18, 0.27, 0.18) * pitch.y
        func propagate(_ v: inout [SIMD4<Float>]) {
            for i in 0..<count {
                if i >= columns { v[i] = simd_min(v[i], v[i - columns] + dy) }
                if i % columns > 0 { v[i] = simd_min(v[i], v[i - 1] + dx) }
            }
            for i in (0..<count).reversed() {
                if i + columns < count { v[i] = simd_min(v[i], v[i + columns] + dy) }
                if i % columns < columns - 1 { v[i] = simd_min(v[i], v[i + 1] + dx) }
            }
        }
        propagate(&bounds)
        propagate(&locks)
        var offsets = [V]()
        offsets.reserveCapacity(count)
        for i in 0..<count {
            let b = bounds[i], l = locks[i]
            let middle = V(b.x - b.z, b.y - b.w) * 0.5
            offsets.append(simd_max(V(-l.z, -l.w), simd_min(V(l.x, l.y), middle)))
        }
        displacement = offsets
    }

    // Hit testing, accent anchoring and the vertex shader sample the same field.
    func position(_ p: V) -> V {
        let n = Self.columns
        let u = simd_clamp(p / step, .zero, V(Float(n - 1), Float(Self.rows - 1)))
        let x = min(n - 2, Int(u.x)), y = min(Self.rows - 2, Int(u.y))
        let i = y * n + x
        let t = u - V(Float(x), Float(y))
        func row(_ j: Int) -> V {
            displacement[j] + t.x * (displacement[j + 1] - displacement[j])
        }
        let a = row(i)
        return p + a + t.y * (row(i + n) - a)
    }
}

// A rehearsal spans three independently cropped pairs. Normalize their sizes
// to the 512-point landmark sheet before choosing one camera for all six keys.
private final class CelRehearsalCamera {
    @LibraryCached private static var cache = NSCache<NSString, CelRehearsalCamera>()
    let height, reach: Double
    let offsets: [String: Double]

    static func find(_ detail: String) -> CelRehearsalCamera? {
        if let hit = cache.object(forKey: detail as NSString) { return hit }
        guard let camera = CelRehearsalCamera(detail) else { return nil }
        cache.setObject(camera, forKey: detail as NSString)
        return camera
    }
    private init?(_ detail: String) {
        guard let slots = GestureReel.rehearsal[detail]?.0,
            let stage = CostumeStage.all[detail] else { return nil }
        var h = 0.0, w = 0.0
        var prior: (title: String, head: Double)?
        var bias: [String: Double] = [:]
        for slot in slots {
            guard let title = stage.piece(slot)?.title,
                let pair = ShowLibrary.pair(detail, slot, title: title),
                let a = pair.first.registration, let b = pair.second.registration else { return nil }
            h = max(h, a.standingHeight / a.scale)
            w = max(w, a.maxReach / a.scale)
            let first = (Double(pair.first.coords[4]) - a.anchorX) / a.scale
            let last = (Double(pair.second.coords[4]) - b.anchorX) / b.scale
            // One small, constant reframe per pair. Don't slide the feet to
            // chase each head movement. Preserve the original landing line.
            if let prior {
                let shift = (first - prior.head) / 3
                bias[prior.title, default: 0] += shift
                bias[title, default: 0] -= shift
            }
            prior = (title, last)
        }
        guard h > 0, w > 0 else { return nil }
        height = h
        reach = w
        offsets = bias
    }
}

struct CelFrame {
    let mesh: CelMesh
    let act: CelAct
    var alpha: Double
    // Keep the continuous envelope for interruption timing. Switch the
    // unregistered silhouettes once, at peak anticipation, without two faces.
    var renderAlpha: Double { alpha > 0.5 ? 1 : 0 }
    let intensity, entrance: Double
    var accent: ShowAccent? = nil
    var rehearsing = false
    var desktop = false
    // Match the floor of the normal portrait. Airborne poses keep extra room above.
    func layout(_ width: Double, _ height: Double) -> (Double, Double, Double) {
        let w = Double(mesh.tex.width)
        let h = Double(mesh.tex.height)
        let deskHeight = DesktopProjection.drawingHeight(height)
        let baseline = desktop ? DesktopProjection.floor : 0.953
        let travelUnit = desktop ? 0.80 * height / (DesktopProjection.factor * width) : 1
        let liftUnit = desktop ? 1 / DesktopProjection.factor : 1
        if let mark = mesh.registration {
            let camera = rehearsing ? CelRehearsalCamera.find(mesh.detail) : nil
            let standing = camera.map { $0.height * mark.scale } ?? mark.standingHeight
            let reach = camera.map { $0.reach * mark.scale } ?? mark.maxReach
            // IndexShows adds five transparent pixels above and below a key.
            // Measure the drawing inside that border. The tea sheets already
            // have an explicit metric from their orthographic camera.
            let padded = mesh.detail == "铃铛" ? standing : max(1, standing - 10)
            let z = desktop ? deskHeight / padded : min(0.88 * height / standing, 0.454 * width / max(1, reach))
            let bias = (camera?.offsets[mesh.title] ?? 0) * mark.scale * z / width
            let travel = max(-0.027, min(0.027, act.travel * intensity * travelUnit + bias))
            let x = 0.5 + (w * 0.5 - mark.anchorX) * z / width + travel
            let y = baseline + (h * 0.5 - mark.ground) * z / height - act.lift * intensity * liftUnit
            return (x, y, z)
        }
        let airborne = ["纵身应援", "接花轻跃", "跃起欢呼", "旋身展翼", "悬空打坐"].contains(mesh.title)
        let zoom = desktop ? deskHeight / h : min(width * 0.842 / w, height * (airborne ? 0.834 : 0.876) / h)
        let x = 0.5 + act.travel * intensity * travelUnit
        let y = baseline - 0.5 * h * zoom / height - (act.lift * intensity + 0.021 * entrance) * liftUnit
        return (x, y, zoom)
    }
    // Hit regions use the same spine, shoulder, wrist, perspective and
    // camera transforms as the Metal pass. Test in normalized view space.
    private func skeleton() -> [simd_float4x4] {
        let k = mesh.coords
        let gain = Float(intensity) * .pi / 180
        func bone(_ anchor: Int, _ roll: Double, _ yaw: Double = 0, _ dy: Double = 0) -> simd_float4x4 {
            let q =
                simd_quatf(angle: Float(roll) * gain, axis: [0, 0, 1])
                * simd_quatf(angle: Float(yaw) * gain, axis: [0, 1, 0])
            let pivot = SIMD3<Float>(k[anchor], k[anchor + 1], 0)
            let t = pivot - q.act(pivot) + SIMD3(0, k[1] * Float(dy * intensity), 0)
            var m = simd_float4x4(q)
            m.columns.3 = SIMD4(t, 1)
            return m
        }
        let spine = bone(10, act.body, act.yaw, act.dip)
        let head = spine * bone(8, act.head, -act.yaw * 0.36)
        let left = spine * bone(12, act.arms.x)
        let right = spine * bone(18, act.arms.z)
        let thigh = bone(24, act.leg.x)
        let tail = spine * bone(32, act.trail)
        let handProp = ["刀鞘", "披风", "剑柄", "扩音器", "袖口"].contains(mesh.detail)
        let useLeft = mesh.registration.map { $0.side < 0 } ?? (k[36] < k[8])
        let arm = useLeft ? left * bone(14, act.arms.y) : right * bone(20, act.arms.w)
        let followsArm =
            mesh.registration.map { $0.side != 0 }
            ?? ((handProp || mesh.title == "捧茶浅尝") && mesh.title != "静坐听风" && mesh.title != "眨眼比耶")
        let prop = (followsArm ? arm : spine) * bone(36, act.prop)
        return [
            spine, head, left, left * bone(14, act.arms.y), right, right * bone(20, act.arms.w),
            thigh, thigh * bone(26, act.leg.y), tail, prop,
        ]
    }
    func surface() -> CelSurface {
        CelSurface(mesh.coords, skeleton(), roll: (act.body + act.head) * intensity)
    }
    func projected(_: Int, at index: Int, in size: CGSize) -> CGPoint {
        let k = mesh.coords
        let point = surface().position([k[index], k[index + 1]])
        let (x, y, scale) = layout(size.width, size.height)
        return CGPoint(
            x: x + Double(point.x - k[0] * 0.5) * scale / size.width,
            y: y + Double(point.y - k[1] * 0.5) * scale / size.height)
    }
    func headBox(_ size: CGSize) -> CGRect {
        let (_, _, z) = layout(size.width, size.height)
        let k = mesh.coords
        let c = projected(1, at: 4, in: size)
        let rx = Double(k[6]) * z / size.width
        let ry = Double(k[7]) * z / size.height
        return CGRect(x: c.x - rx, y: c.y - ry, width: 2 * rx, height: 2 * ry)
    }
    func draw(_ encoder: MTLRenderCommandEncoder, _ w: Int, _ h: Int, _ pose: Pose) {
        #if !CEL_GEOMETRY_TEST
        guard let pipe = CelPipeline.shared.pipe, let grid = CelPipeline.shared.grid else { return }
        var k = mesh.coords
        let (x, y, z) = layout(Double(w), Double(h))
        k[2] = Float(w)
        k[3] = Float(h)
        k[40] = Float(x)
        k[41] = Float(y)
        k[42] = Float(z)
        k[43] = Float(renderAlpha)
        k[47] = Float(min(1, max(0, act.lid, act.wink, pose.blink, pose.leftLid)))
        k[51] = Float(min(1, max(0, act.lid, pose.blink, pose.rightLid)))
        let speech = ExpressionAct.jawOpening(pose.speech, act.mouth)
        k[55] = Float(max(-0.6, min(1, speech + min(0, act.mouth))))
        k[56] = Float(pose.gaze.x)
        k[57] = Float(pose.gaze.y)
        k[58] = Float(max(0, min(1, act.pink)))
        let field = surface()
        encoder.setRenderPipelineState(pipe)
        encoder.setFragmentTexture(mesh.tex, index: 0)
        k.withUnsafeBytes {
            encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 0)
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0)
        }
        field.displacement.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 1) }
        encoder.drawIndexedPrimitives(
            type: .triangle, indexCount: grid.length / 2, indexType: .uint16, indexBuffer: grid, indexBufferOffset: 0)
        if let mark = mesh.registration, let accent {
            let pin = field.position([Float(mark.point.x), Float(mark.point.y)])
            let anchor =
                SIMD2(Float(w) * k[40], Float(h) * k[41]) + (SIMD2(pin.x, pin.y) - SIMD2(k[0], k[1]) * 0.5) * k[42]
            accent.draw(
                encoder, width: w, height: h, at: anchor, unit: Float(mark.standingHeight) * k[42], opacity: k[43])
        }
        #endif
    }
}
