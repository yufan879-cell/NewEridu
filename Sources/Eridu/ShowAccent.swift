import MetalKit
import simd

/// Tiny incidental effects. The drawing and its silhouette tell the story
/// without them. Coordinates follow the transformed prop joint in CelFrame.
private let accentCode = """
    #include <metal_stdlib>
    using namespace metal;
    struct V { float4 pos [[position]]; float2 uv; float4 color; float4 motion; };
    vertex V cueVertex(uint idx [[vertex_id]], uint item [[instance_id]], constant float4 *v [[buffer(0)]]) {
        float2 q = float2((idx<<1)&2,idx&2)-1.;
        float4 k = v[item*3+1], m=v[item*3+3];
        float cs = cos(m.x), sn=sin(m.x);
        float2 p=k.xy+float2(cs*q.x-sn*q.y,sn*q.x+cs*q.y)*k.zw;
        return {float4(p*float2(2,-2)/v[0].xy+float2(-1,1),0,1),q,v[item*3+2],m};
    }
    fragment float4 cuePixel(V v [[stage_in]]) {
        float2 p=v.uv;
        float a=atan2(p.y,p.x), r=length(p), t=v.motion.y;
        int kind=int(v.motion.z);
        float d=1., shine=0.;
        if(kind==0) { // glint
            d=pow(abs(p.x),.56)+pow(abs(p.y),.56)-.90;
            shine=.27*exp(-r*r*8.);
        } else if(kind==1) { // drifting blossom
            d=length(float2(p.x*.95,(p.y+.08)*1.58))-.72;
            d=max(d,.16-length(float2(p.x-.68,p.y)));
            shine=.19*exp(-r*r*5.);
        } else if(kind==2) { // pointed leaf or quill
            float vline=p.y-.18*p.x*p.x;
            d=abs(vline)-.30*(1.-1.4*p.x*p.x);
            d=max(d,.027-abs(vline+.04));
            if (p.x>0. && vline>0.) d=max(d,.025-abs(fract(5.*(p.x-.52*vline))-.5));
        } else if(kind==3) { // a pressure wave
            d=abs(r-.75)-.036;
            d=max(d,abs(a)-.78);
        } else if(kind==4) { // tapering stroke
            float q = (p.y-.42*p.x*p.x);
            float w = (.10-.069*p.x)*(1.-p.x*p.x);
            d=max(abs(q)-w,abs(p.x)-.9);
            shine=.24*exp(-35.*q*q)*(1.-smoothstep(.26,.89,abs(p.x)));
        } else if(kind==5) { // pool
            d=abs(length(p*float2(1.,3.7))-.82)-.039;
            d=max(d,.31-p.y*2.5-abs(p.x));
        } else if(kind==6) { // dark ink drop
            d=length(p*float2(1.1,1.32))-.69+.032*sin(7.*a+2.*t);
        } else if(kind==7) { // little two-tone lozenge
            d=abs(p.x)*1.3+abs(p.y)-.82;
            d=max(d,.42-abs(p.x)*1.3-abs(p.y));
        }
        float feather=max(.015,.65*fwidth(d));
        float core=1.-smoothstep(-feather,feather,d);
        float alpha=saturate(core+shine)*v.color.w*(1.-smoothstep(.92,1.0,r));
        float3 fill=mix(v.color.rgb,float3(1.,.97,.90),v.motion.w*saturate(1.-r*1.65));
        return float4(fill*alpha,alpha);
    }
    """
private final class AccentGPU {
    static let shared = AccentGPU()
    let pipeline: MTLRenderPipelineState?
    init() {
        do {
            let device = PuppetGPU.shared.device
            let lib = try device?.makeLibrary(source: accentCode, options: nil)
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib?.makeFunction(name: "cueVertex")
            d.fragmentFunction = lib?.makeFunction(name: "cuePixel")
            let c = d.colorAttachments[0]!
            c.pixelFormat = .bgra8Unorm
            c.isBlendingEnabled = true
            c.sourceRGBBlendFactor = .one
            c.sourceAlphaBlendFactor = .one
            c.destinationRGBBlendFactor = .oneMinusSourceAlpha
            c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipeline = try device?.makeRenderPipelineState(descriptor: d)
        } catch {
            journal(error.localizedDescription)
            if isAudit { print(error.localizedDescription) }
            pipeline = nil
        }
    }
}

struct ShowAccent {
    let detail: String, slot: Int, title: String, age: Double, sign: Double, intensity: Double
    static var ready: Bool { AccentGPU.shared.pipeline != nil }
    func draw(
        _ enc: MTLRenderCommandEncoder, width: Int, height: Int, at anchor: SIMD2<Float>,
        unit: Float, opacity: Float
    ) {
        guard age > 0, age < 1.34, unit > 0, intensity > 0, opacity > 0,
            let pipe = AccentGPU.shared.pipeline
        else { return }
        typealias Vec = SIMD2<Float>
        typealias Ink = SIMD3<Float>
        let t = Float(age)
        let d = Float(sign)
        let gold = Ink(1.0, 0.77, 0.34)
        let mint = Ink(0.4, 0.97, 0.89)
        let blue = Ink(0.35, 0.83, 1)
        let pink = Ink(1, 0.60, 0.77)
        let ice = Ink(0.87, 0.91, 1.0)
        let violet = Ink(0.68, 0.54, 1)
        let ink = Ink(0.15, 0.145, 0.22)
        let w = Float(width)
        let h = Float(height)
        let left: Float = anchor.x < w * 0.5 ? -1 : 1
        var batch = [SIMD4<Float>(w, h, 0, 0)]
        func sprite(_ type: Int, _ at: Vec, _ size: Float, _ angle: Float, _ color: Ink, _ alpha: Float) {
            guard alpha > 0.01 && size > 0 else { return }
            let radius = max(size * unit, 2.0)
            batch.append(SIMD4(at.x, at.y, radius, radius))
            batch.append(SIMD4(color, opacity * min(1, alpha) * min(1, Float(intensity))))
            batch.append(SIMD4(angle, t, Float(type), type == 6 ? 0 : 0.68))
        }
        func point(_ x: Float, _ y: Float) -> Vec { anchor + Vec(x, y) * unit }
        func pulse(_ t: Float) -> Float { sin(min(1, max(0, t)) * .pi) }
        func flash(_ color: Ink) {
            let f = pulse(t / 0.42)
            sprite(0, anchor, 0.036 * f, 0.4 * t, color, f)
            sprite(0, point(-left * 0.026, -0.033), 0.017 * f, -0.7 * t, ice, f * 0.84)
        }
        func scatter(_ kind: Int, _ color: Ink, _ count: Int) {
            for i in 0..<count {
                let j = Float(i)
                let x = (t - 0.104 * j) / 0.94
                let f = pulse(x)
                let dx = left * (0.035 + 0.042 * j) * x + 0.031 * sin(7 * x + j * 1.21)
                let dy = 0.14 * x * x - (0.075 + 0.05 * j) * x
                sprite(kind, point(dx, dy), 0.019 + 0.003 * j, d * 2.3 * x + 1.6 * j, color, 0.91 * f)
            }
        }
        switch detail {
        case "刀鞘" where slot == 5, "青溟" where slot == 1 || slot == 7:
            scatter(2, detail == "刀鞘" ? mint : gold, 2)
        case "刀鞘" where [1, 4, 6].contains(slot), "剑柄" where [0, 1, 2, 3, 6].contains(slot):
            flash(detail == "刀鞘" ? blue : gold)
            if title == "转腕试锋" || title == "引剑向前" {
                let f = pulse(t / 0.37)
                sprite(4, point(-0.05 * left, 0.02), 0.13 * f, 0.83 * d, ice, f * 0.88)
            }
        case "掌心", "裙摆":
            if title == "掌心接花" || title == "低头寻花" {
                flash(gold)
            } else {
                scatter(slot == 7 ? 7 : 1, detail == "掌心" ? pink : gold, 3)
            }
        case "鬓边" where (1...5).contains(slot):
            let f = pulse(t / 0.56)
            sprite(4, point(-0.024 + 0.12 * t, 0.009), 0.094 * f, 0.3 * d, ink, 0.95 * f)
            scatter(6, ink, 2)
        case "披风" where [3, 6].contains(slot), "发饰" where [0, 1, 2].contains(slot),
            "手套" where [0, 2, 3, 6].contains(slot), "袖边" where [0, 2, 4].contains(slot):
            flash(gold)
        case "袖口" where [0, 1, 2, 4, 6].contains(slot), "指尖" where slot != 6:
            flash(pink)
            scatter(7, slot % 2 == 0 ? pink : blue, 2)
        case "铃铛" where [0, 2, 4, 6].contains(slot):
            flash(gold)
            scatter(7, slot == 2 ? mint : pink, 2)
        case "扩音器" where [0, 4].contains(slot):
            for i in 0..<2 {
                let x = (t - Float(i) * 0.126) / 0.47
                sprite(3, anchor, 0.051 + 0.082 * x, left < 0 ? .pi : 0, i == 0 ? pink : mint, pulse(x))
            }
        case "扩音器" where [2, 3, 5].contains(slot), "手心" where slot != 7:
            flash(mint)
            scatter(7, pink, 2)
        case "白翼" where slot != 7, "夜翼" where ![3, 5].contains(slot):
            scatter(2, detail == "白翼" ? ice : violet, slot == 1 ? 3 : 2)
        case "羽尖" where slot == 4:
            for i in 0..<2 {
                let x = (t - Float(i) * 0.16) / 0.64
                sprite(5, anchor, 0.026 + 0.11 * x, 0, i == 0 ? blue : ice, pulse(x) * 0.88)
            }
        case "羽尖": scatter(7, blue, 3)
        default: return
        }
        guard batch.count > 1 else { return }
        enc.setRenderPipelineState(pipe)
        batch.withUnsafeBytes { enc.setVertexBytes($0.baseAddress!, length: $0.count, index: 0) }
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: (batch.count - 1) / 3)
    }
}
