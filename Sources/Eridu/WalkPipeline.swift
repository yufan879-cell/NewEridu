import MetalKit
import simd

// UVs are local to one layer. Joint locations are expressed on the original
// drawing board, then transformed into a common, ground-relative skeleton.
private let walkCode = """
    #include <metal_stdlib>
    using namespace metal;
    struct V { float4 pos [[position]]; float2 uv; };
    float2 affine(float2 p, constant float4 *m) {
        return m[0].xy*p.x+m[0].zw*p.y+m[1].xy;
    }
    vertex V walkVertex(uint id [[vertex_id]],constant float4 *u [[buffer(0)]]) {
        float2 uv=float2(id%25,id/25)/float2(24,72);
        float2 p=u[0].xy+uv*u[0].zw;
        float2 q=affine(p,u+4);
        if(u[2].x>1.5) {
            // Overlap skin weights around the elbow / knee and wrist / ankle.
            float2 w=smoothstep(u[3].xy-u[3].zw,u[3].xy+u[3].zw,float2(p.y));
            q=mix(mix(q,affine(p,u+6),w.x),affine(p,u+8),w.y);
        } else if(u[2].x>.5) {
            float head=1.-smoothstep(u[3].x-20.,u[3].x+24.,p.y);
            q=mix(q,affine(p,u+6),head);
            float2 lock=(p-u[3].zw)/float2(70.,96.);
            float2 delta=(p-u[12].xy)/float2(80.,84.);
            float flex=exp(-dot(lock,lock))*(1.-exp(-dot(delta,delta)*3.));
            q+=u[10].xy*flex;
            // Trailing skirt hems have a shorter delay than long hair.
            float hem=smoothstep(u[3].y+5.,u[3].y+97.,p.y);
            q+=u[10].zw*hem;
        } else {
            float2 d=(p-u[3].xy)/max(1.,u[3].z);
            q+=u[10].xy*smoothstep(.14,1.,length(d));
        }
        float2 screen=q*u[1].xy+u[1].zw;
        return {float4(2.*screen.x-1.,1.-2.*screen.y,0.,1.),uv};
    }
    fragment float4 walkPaint(V f [[stage_in]],texture2d<float> tex [[texture(0)]],
                               constant float4 *u [[buffer(0)]]) {
        constexpr sampler smp(filter::linear,mip_filter::linear,address::clamp_to_zero);
        float4 c=tex.sample(smp,f.uv,bias(-.15));
        if(u[2].x==1. && c.a>.96) {
            float2 p=u[0].xy+f.uv*u[0].zw;
            float2 e=(p-u[12].xy)/u[12].z;
            float lid=u[12].w;
            float cover=(1.-smoothstep(.9,1.57,length(e*float2(.87,.99))))*smoothstep(.1,.84,lid);
            float line=abs(e.y-.27+.27*e.x*e.x);
            float stroke=(1.-smoothstep(.06,.23,line))*(1.-smoothstep(.78,1.22,abs(e.x)));
            c.rgb=mix(c.rgb,mix(float3(1.,.884,.838),float3(.2,.108,.157),stroke),cover);
            float2 lip=(p-u[11].xy)/max(1.,u[12].z);
            float opening=1.-smoothstep(.45,.84,length(lip*float2(1.2,2.8)));
            c.rgb=mix(c.rgb,float3(.54,.14,.19),opening*u[11].z);
        }
        c.rgb*=u[2].y;
        return c*u[2].z;
    }
    """

final class WalkPipeline {
    static let shared = WalkPipeline()
    let state: MTLRenderPipelineState?
    let grid: MTLBuffer?
    static let count = 24 * 72 * 6
    private init() {
        let device = PuppetGPU.shared.device
        var indices = [UInt16]()
        for y in 0..<72 {
            for x in 0..<24 {
                let i = UInt16(y * 25 + x)
                indices += [i, i + 1, i + 25, i + 25, i + 1, i + 26]
            }
        }
        grid = device?.makeBuffer(bytes: indices, length: indices.count * 2)
        do {
            let lib = try device?.makeLibrary(source: walkCode, options: nil)
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib?.makeFunction(name: "walkVertex")
            d.fragmentFunction = lib?.makeFunction(name: "walkPaint")
            let c = d.colorAttachments[0]!
            c.pixelFormat = .bgra8Unorm
            c.isBlendingEnabled = true
            c.sourceRGBBlendFactor = .one
            c.sourceAlphaBlendFactor = .one
            c.destinationRGBBlendFactor = .oneMinusSourceAlpha
            c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            state = try device?.makeRenderPipelineState(descriptor: d)
        } catch {
            state = nil
            journal("步行着色器 \(error.localizedDescription)")
        }
    }
}
