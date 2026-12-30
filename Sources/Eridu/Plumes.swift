import MetalKit

/// Pivots are measured in pixels in the supplied design sheet coordinate system.
/// Wings stay behind the opaque body, even where a sleeve crosses the root.
struct PlumeRig {
    let detail: String
    let height, width, dividerA, dividerB: Int
    let mid, rootL, rootR, rootY, spread, backY, sx, sy: Double
    let eyes, lip, neck, arm, hair, legs, secondary, gains: [Double]
    let variant: Double
    init(_ detail: String, _ variant: Double, _ w: Int, _ h: Int, _ a: Int, _ b: Int,
         _ mid: Double, _ plumes:[Double], _ eyes:[Double], _ lip:[Double], _ neck:[Double],
         _ arm:[Double], _ hair:[Double], _ legs:[Double], _ secondary:[Double], _ gains:[Double]) {
        self.detail = detail; self.variant = variant
        width = w; height = h; dividerA = a; dividerB = b; self.mid = mid
        rootL = plumes[0]; rootR = plumes[1]; rootY = plumes[2]; spread = plumes[3]
        backY = plumes[4]; sx = plumes[5]; sy = plumes[6]
        self.eyes = eyes; self.lip = lip; self.neck = neck; self.arm = arm; self.hair = hair
        self.legs = legs; self.secondary = secondary; self.gains = gains
    }
    static let library: [String:Self] = [
        "白翼": .init("白翼",1,816,1024,510,1060,765,
                    [400,1136,552,41,369,0.82,0.645],
                    [730,111,753,114,6.2,6.0,778,114,801,111,6.2,6.0],
                    [766,143,9.2,-0.5,0.8],[766,177,88,99],[903,395,971,480],
                    [825,119,32,61],[757,427,758,680],[656,346,754,222,822,310,827,365,724,86,0.56,0],
                    [0.94,0.92,0.85,1]),
        "夜翼": .init("夜翼",2,808,887,673,1122,878,
                    [600,1174,274,35,266,0.553,0.72],
                    [850,106,871,104,5.7,5.1,894,101,914,97,5.4,5.4],
                    [887,130,8.4,-7,1.2],[887,157,80,87],[1002,354,1063,427],
                    [828,106,32,53],[872,380,873,604],[764,277,813,177,867,320,867,424,917,67,0.46,0],
                    [0.88,0.83,0.75,1]),
        "羽尖": .init("羽尖",3,644,1024,511,1019,758,
                    [415,1122,333,46,408,0.801,0.786],
                    [723,113,747,116,6.4,6.2,772,116,796,113,6.1,6.3],
                    [759,147,9.2,0,0.75],[760,183,88,97],[887,402,924,517],
                    [819,132,34,56],[761,453,779,678],[660,358,603,522,827,432,850,561,723,72,0.89,0],
                    [0.82,0.78,0.86,1])
    ]
    static func forLook(_ name:String,_ item:Costume) -> Self? {
        usingSheet(name, item) ? nil : bundled(name, item)
    }
    static func bundled(_ name: String, _ item: Costume) -> Self? {
        guard name == "蕾米埃尔", !item.staticOnly, let spec = library[item.detail],
              lookAsset(name,item.file).standardizedFileURL == bundledLook(name,item.file)?.standardizedFileURL else { return nil }
        return spec
    }
    static func usingSheet(_ name:String,_ item:Costume) -> Bool {
        name == "蕾米埃尔" && item.detail == "羽尖" && room.opt(name).sheetFront == true && suppliedFront != nil
    }
    @LibraryCached static var suppliedFront: NSImage? = {
        let source = resources.appendingPathComponent("Plumes/三视图原稿.png")
        guard let src = CGImageSourceCreateWithURL(source as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil),
              let front = Wardrobe.front(image) else { return nil }
        return NSImage(cgImage: front, size: NSSize(width: front.width, height: front.height))
    }()
    var factor:Double { 400 / Double(width) }
    func x(_ v:Double) -> Double { (v-mid)*factor+200 }
    func y(_ v:Double) -> Double { v*factor }
    var rigValues:[Double] {
        [y(Double(height)),x(eyes[0]),y(eyes[1]),x(eyes[8]),y(eyes[9]),6.3,4.4,x(arm[2]),y(arm[3]),x(hair[0]),y(hair[1])]
    }
    var landmarks: [String:[Double]] {
        func eye(_ i:Int) -> [Double] { [x(eyes[i]),y(eyes[i+1]),x(eyes[i+2]),y(eyes[i+3]),y(eyes[i+4]),y(eyes[i+5])] }
        func zone(_ v:[Double]) -> [Double] { [x(v[0]),y(v[1]),y(v[2]),y(v[3])] }
        func limb(_ v:[Double]) -> [Double] { [x(v[0]),y(v[1]),x(v[2]),y(v[3])] }
        return ["left":eye(0),"right":eye(6),"mouth":[x(lip[0]),y(lip[1]),y(lip[2]),lip[3],y(lip[4])],
                "neck":zone(neck),"arm":limb(arm),"hair":zone(hair),"legs":limb(legs),
                "ear":[200+y(spread),y(backY),377,y(backY)],"gains":gains]
    }
    var supplementary:[Double] {
        (0..<10).map { $0%2 == 0 ? x(secondary[$0]):y(secondary[$0]) } + Array(secondary[10...11])
    }
    @LibraryCached static var cache: NSCache<NSString, PlumeLayers> = {
        let c = NSCache<NSString, PlumeLayers>()
        c.totalCostLimit = 34*1024*1024
        return c
    }()
    func layers() -> PlumeLayers? {
        if let prev = Self.cache.object(forKey:detail as NSString) { return prev }
        let source = resources.appendingPathComponent("Plumes/" + detail + ".png")
        func buffer() -> CGContext? {
            CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
                      space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
        }
        guard let src = CGImageSourceCreateWithURL(source as CFURL,nil), let img = CGImageSourceCreateImageAtIndex(src,0,nil),
              img.height == height, img.width > dividerB,
              let fore = buffer(), let back = buffer() else { return nil }
        func part(_ from:Int, _ to:Int) -> CGImage? {
            img.cropping(to:CGRect(x:from,y:0,width:to-from,height:height))
        }
        guard let l = part(0,dividerA), let r = part(dividerB,img.width), let c = part(dividerA,dividerB) else { return nil }
        let center = Double(width)/2
        fore.draw(c,in:CGRect(x:center-mid+Double(dividerA),y:0,width:Double(c.width),height:Double(height)))
        func wing(_ image:CGImage,_ root:Double,_ side:Double) {
            let y = Double(height)-backY-(Double(height)-rootY)*sy
            back.draw(image,in:CGRect(x:center+side*spread-root*sx, y:y, width:Double(image.width)*sx, height:Double(height)*sy))
        }
        back.interpolationQuality = .high
        wing(l,rootL,-1); wing(r,rootR-Double(dividerB),1)
        guard let body = fore.makeImage(), let wings = back.makeImage() else { return nil }
        back.draw(body,in:CGRect(x:0,y:0,width:width,height:height))
        guard let both = back.makeImage() else { return nil }
        let result = PlumeLayers(body,wings,both)
        Self.cache.setObject(result,forKey:detail as NSString,cost:width*height*12)
        return result
    }
}

final class PlumeLayers {
    let body,wings,assembled:CGImage
    lazy var display = NSImage(cgImage: assembled, size: NSSize(width: assembled.width, height: assembled.height))
    init(_ body:CGImage,_ wings:CGImage,_ assembled:CGImage) {
        self.body = body; self.wings = wings; self.assembled = assembled
    }
    func texture(_ device:MTLDevice?) -> MTLTexture? {
        guard let device, let bytes = wings.dataProvider?.data, let ptr = CFDataGetBytePtr(bytes) else { return nil }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:wings.width,height:wings.height,mipmapped:true)
        d.storageMode = .shared; d.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor:d), let cmd = PuppetGPU.shared.queue?.makeCommandBuffer(),
              let blit = cmd.makeBlitCommandEncoder() else { return nil }
        texture.replace(region:MTLRegionMake2D(0,0,wings.width,wings.height),mipmapLevel:0,withBytes:ptr,bytesPerRow:wings.bytesPerRow)
        blit.generateMipmaps(for:texture)
        blit.endEncoding(); cmd.commit()
        return texture
    }
}

// The two feather chains articulate behind the torso. Keep roots pinned to the
// spine. A folding wing rotates about its humerus and fans at its second joint.
// Different resting angles and fold axes preserve each outfit's silhouette.
let plumeShader = """
float4 featherLayer(float2 p,float2 sz,texture2d<float> feathers,constant float4 *u,constant float *k) {
    constexpr sampler s(filter::linear,mip_filter::linear,address::clamp_to_zero);
    float2 root=pairAt(k,33);
    float variant=u[15].y;
    float h=sz.y;
    float breath=u[0].w, flick=u[4].y, lag=u[4].z, balance=u[15].x;
    float turnX=u[11].y, dip=u[4].w;
    float acting=u[14].w;
    float lift=(.021*dip+.022*acting*max(0.,dip-.84))*h;
    float2 origin=float2(200.,root.y);
    origin.x+=u[3].x*6.5-turnX*(root.y-k[30])*.055;
    origin.y+=lift-u[3].w*h-breath*h*.003;
    float side=(p.x < origin.x) ? -1. : 1.;
    origin.x+=side*(root.x-200.);
    float2 q=p-origin;
    float gain=variant<1.5 ? .153 : (variant<2.5 ? .207:.127);
    float amplitude=clamp(flick*gain+.042*breath+.023*lag+balance*side*.16,-.32,.32);
    float sweep=clamp(u[11].x*.08+u[10].z*.057,-.14,.14);
    float2 shoulder=turn(q,float2(0),side*amplitude+sweep);
    // Orthographic foreshortening of the span on the downstroke.
    float fold=abs(amplitude)*1.32;
    shoulder.x/=max(.79,cos(fold));
    float2 elbow=variant<1.5 ? float2(54.*side,-46.) : (variant<2.5 ? float2(66.*side,7.):float2(74.*side,-18.));
    float section=smoothstep(.13,.98,length(shoulder)/180.);
    float wrist=side*(.068*lag+.05*u[8].w+.21*amplitude);
    float2 v=turn(shoulder,elbow,wrist*section);
    float flex=variant>2.5 ? smoothstep(25.,235.,v.y) : smoothstep(60.,178.,abs(v.x));
    v.x+=side*flex*(lag*3.6+u[11].z*4.3);
    float2 rest=float2(200.+side*(root.x-200.),root.y)+v;
    float2 margin=min(p,sz-p)/sz;
    rest=mix(rest,p,.94*(1.-smoothstep(float2(-.047),float2(.093),margin)));
    float4 ink=feathers.sample(s,rest/sz);
    // Suppress residual alpha from the transparent sheet. There are no
    // feathers in front of the face, even at maximum upstroke.
    float2 head=(p-pairAt(k,12)+float2(0.,.27*k[20]))/pairAt(k,19);
    return ink*smoothstep(.66,.88,length(head))*smoothstep(.017,.08,ink.a);
}
"""

extension Costume {
    var previewFolder: String {
        detail == "羽尖" && PlumeRig.usingSheet("蕾米埃尔", self) ? "羽尖原稿" : detail
    }
}

extension Companion {
    func wingTouch(_ right: Bool, count: Int) -> Bool {
        guard model.plumeID > 0, !model.still else { return false }
        let line: String, piece: Int, event: String
        let again = count > 1
        let address = option.salutation
        switch (model.plumeID, right) {
        case (1, false):
            piece = again ? 1 : 2; event = "摸头"
            line = again ? "两边一起？好，站稳了。" : address + "，左边有风。你也感觉到了吗？"
        case (1, true):
            piece = again ? 5 : 0; event = "开心"
            line = again ? "再转一圈，拉紧我的手。" : "羽毛扫到你了？把手给我。"
        case (2, false):
            piece = again ? 4 : 1; event = "专属彩蛋"
            line = again ? "我可一直都看着你哦。" : "嘘……别让影子发现我们。"
        case (2, true):
            piece = again ? 6 : 5; event = "点击"
            line = again ? "收好翅膀，就只剩我们两个了。" : address + "，靠近些。只说给你听。"
        case (3, false):
            piece = again ? 4 : 2; event = "害羞"
            line = again ? "呀，水溅到脚尖了。" : "看，涟漪跟着翼尖转了一圈。"
        case (3, true):
            piece = again ? 5 : 3; event = "开心"
            line = again ? address + "，下一支舞，和我一起吧。" : "是风啊……还带着一点海盐的味道。"
        default: return false
        }
        guard performPiece(piece, level: 4) else { return false }
        wingAt = start
        wingSide = right ? 1 : -1
        speak(line, duration: 2.8)
        Voice.shared.respond(name, event: option.voices[right ? "右翼" : "左翼"] ?? (again ? "连续点击" : event))
        return true
    }

    func wingMotion(_ now: Double, into p: inout Pose) {
        let v = model.plumeID
        let seconds = now - wingAt
        let strength = option.motionScale
        // A small asymmetric drift between breaths. The tip settles after the joint.
        let period = v == 1 ? 5.7 : (v == 2 ? 7.3 : 4.8)
        let omega = now * (.pi * 2 / period)
        if performance == nil, cue == nil {
            p.wingBalance += (0.085 * sin(omega) + 0.024 * sin(omega * 2.3)) * strength
        }
        guard (0.0..<1.65).contains(seconds) else { return }
        let phase = seconds * (v == 1 ? 8.1 : (v == 2 ? 10.8 : 6.7))
        let decay = exp(-seconds * 2.55) * softEdge((1.65 - seconds) / 0.52)
        let flick = sin(phase) * decay * strength
        p.wingBalance += wingSide * flick * 0.91
        p.ears += flick * (v == 1 ? 0.78 : (v == 2 ? 0.58 : 0.94))
        p.gaze.x += wingSide * sin(min(1, seconds / 1.2) * .pi) * 0.48
    }
}
