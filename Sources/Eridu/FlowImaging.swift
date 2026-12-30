import AppKit
import CoreImage
import CoreText
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

final class FlowImaging {
    private lazy var ci = CIContext(options: [.cacheIntermediates: false])
    private let gate: FlowGate
    private let report: (String) -> Void
    init(_ gate: FlowGate, _ report: @escaping (String) -> Void) {
        self.gate = gate
        self.report = report
    }
    static func info(_ u: URL) -> (Int, Int, String) {
        guard let source = CGImageSourceCreateWithURL(u as CFURL, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return (0, 0, "") }
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let date = exif?[kCGImagePropertyExifDateTimeOriginal] as? String ?? ""
        let w = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        let h = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        return (properties[kCGImagePropertyOrientation] as? Int ?? 1) > 4 ? (h, w, date) : (w, h, date)
    }
    private func bitmap(_ w: Int, _ h: Int) throws -> CGContext {
        guard w > 0, h > 0, w <= 40000, h <= 40000, w * h <= 64_000_000,
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
        else { throw FlowError("图片尺寸过大，请缩小尺寸或分批处理") }
        ctx.interpolationQuality = .high
        return ctx
    }
    private func paper(_ image: CGImage) throws -> CIImage {
        let request = VNDetectRectanglesRequest()
        request.maximumObservations = 3
        request.minimumSize = 0.55
        request.minimumConfidence = 0.75
        request.minimumAspectRatio = 0.42
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let source = CIImage(cgImage: image)
        guard
            let rect = request.results?.max(by: {
                $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height
            }),
            rect.boundingBox.width * rect.boundingBox.height > 0.45
        else {
            report("没有可靠的纸张边缘，保留全图")
            return source
        }
        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else { throw FlowError("系统不支持透视校正") }
        filter.setValue(source, forKey: kCIInputImageKey)
        for (key, p) in [
            ("inputTopLeft", rect.topLeft), ("inputTopRight", rect.topRight), ("inputBottomLeft", rect.bottomLeft),
            ("inputBottomRight", rect.bottomRight),
        ] {
            filter.setValue(CIVector(x: p.x * source.extent.width, y: p.y * source.extent.height), forKey: key)
        }
        guard filter.inputKeys.contains("inputCrop") else {
            report("系统不支持保留完整边缘，略过纠偏")
            return source
        }
        filter.setValue(false, forKey: "inputCrop")
        guard let corrected = filter.outputImage, !corrected.extent.isInfinite, !corrected.extent.isEmpty,
            corrected.extent.width * corrected.extent.height < 55_000_000
        else {
            report("纠偏范围不可靠，保留全图")
            return source
        }
        report("已按纸张四角校正，请预览核对边缘")
        return corrected
    }
    // Only remove a continuous strip of fully white pixels, at most 5% per edge.
    private func whiteBorder(_ image: CGImage) throws -> CGImage {
        let w = image.width
        let h = image.height
        guard min(w, h) > 60 else { return image }
        let ctx = try bitmap(w, h)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let memory = ctx.data else { return image }
        let bytes = memory.assumingMemoryBound(to: UInt8.self)
        func white(_ x: Int, _ y: Int) -> Bool {
            let i = 4 * (y * w + x)
            return bytes[i] == 255 && bytes[i + 1] == 255 && bytes[i + 2] == 255 && bytes[i + 3] == 255
        }
        var t = 0
        var b = 0
        var l = 0
        var r = 0
        while t < h / 20, (0..<w).allSatisfy({ white($0, t) }) { t += 1 }
        while b < h / 20, (0..<w).allSatisfy({ white($0, h - 1 - b) }) { b += 1 }
        while l < w / 20, (0..<h).allSatisfy({ white(l, $0) }) { l += 1 }
        while r < w / 20, (0..<h).allSatisfy({ white(w - 1 - r, $0) }) { r += 1 }
        t = max(0, t - 12)
        b = max(0, b - 12)
        l = max(0, l - 12)
        r = max(0, r - 12)
        return image.cropping(to: CGRect(x: l, y: t, width: w - l - r, height: h - t - b)) ?? image
    }
    func read(_ u: URL, _ n: FlowNode) throws -> CGImage {
        guard u.flowKind == .image, let source = CGImageSourceCreateWithURL(u as CFURL, nil) else {
            throw FlowError("无法读取图片")
        }
        let cap = n.width > 0 ? n.width : 12000
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: cap,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
        ]
        let (w, h, _) = Self.info(u)
        guard w > 0, h > 0, min(cap, w) * min(cap, h) <= 64_000_000 else { throw FlowError("源图片过大或损坏，请设置较小的最长边") }
        guard var image = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) else {
            throw FlowError("图片解码失败")
        }
        if max(w, h) > cap && n.width == 0 { report("超长图片已限制为 12000 px") }
        if CGImageSourceGetCount(source) > 1 { report("多帧图像仅使用第一帧") }
        if n.rectify || n.enhance || n.rotation != 0 {
            var frame = CIImage(cgImage: image)
            if n.rectify {
                do { frame = try paper(image) } catch { report("未能检测纸张，保留全图 · " + error.localizedDescription) }
            }
            if n.enhance { frame = frame.applyingFilter("CISharpenLuminance", parameters: ["inputSharpness": 0.35]) }
            if n.rotation != 0 { frame = frame.oriented(n.rotation == 90 ? .right : n.rotation == 180 ? .down : .left) }
            guard let rendered = ci.createCGImage(frame, from: frame.extent.integral) else { throw FlowError("图片处理失败") }
            image = rendered
        }
        if n.trim { image = try whiteBorder(image) }
        if n.crop > 0 {
            let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            guard
                let clipped = image.cropping(
                    to: rect.insetBy(dx: rect.width * CGFloat(n.crop) / 100, dy: rect.height * CGFloat(n.crop) / 100))
            else { throw FlowError("裁剪比例无效") }
            image = clipped
        }
        return image
    }
    func encode(_ image: CGImage, _ url: URL, _ quality: Double) throws {
        if url.flowExt == "webp", let bin = FlowTools.cwebp {
            let png = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
            defer { try? FileManager.default.removeItem(at: png) }
            try encode(image, png, 100)
            try gate.run(bin, ["-quiet", "-q", String(Int(quality)), png.path, "-o", url.path])
            return
        }
        guard let type = UTType(filenameExtension: url.flowExt),
            let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)
        else { throw FlowError("系统不支持输出 \(url.flowExt)") }
        var options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality / 100]
        if ["jpg", "jpeg", "bmp"].contains(url.flowExt) {
            options[kCGImageDestinationBackgroundColor] = CGColor(gray: 1, alpha: 1)
        }
        CGImageDestinationAddImage(dest, image, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) && url.flowSize > 0 else { throw FlowError("图像编码失败") }
    }
    func stitch(_ urls: [URL], _ n: FlowNode) throws -> CGImage {
        let dimensions = urls.map { Self.info($0) }
        guard dimensions.allSatisfy({ $0.0 > 0 && $0.1 > 0 }) else { throw FlowError("拼接需要有效图片") }
        let w = min(n.width == 0 ? 3000 : n.width, dimensions.map { $0.0 }.max() ?? 1)
        var heights = [Int]()
        var total = 0
        for (iw, ih, _) in dimensions {
            let height = (Double(ih) * Double(w) / Double(iw)).rounded()
            guard height <= 40000, total <= 40000 - Int(height) else { throw FlowError("拼接高度超过 40000 px，请缩小宽度") }
            let pixels = max(1, Int(height))
            heights.append(pixels)
            total += pixels
        }
        let context = try bitmap(w, total)
        var y = total
        for (i, u) in urls.enumerated() {
            try gate.check()
            try autoreleasepool {
                let img = try read(u, n)
                y -= heights[i]
                context.draw(img, in: CGRect(x: 0, y: y, width: w, height: heights[i]))
            }
        }
        guard let result = context.makeImage() else { throw FlowError("拼接失败") }
        return result
    }
    func openPDF(_ u: URL) throws -> PDFDocument {
        guard let d = PDFDocument(url: u), d.pageCount > 0, !d.isLocked else { throw FlowError("PDF 损坏、加密或无页面") }
        return d
    }
    func select(_ n: FlowNode, _ count: Int) throws -> [Int] {
        let all = Array(0..<count)
        if n.pageList.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return all }
        var result: [Int] = []
        for part in n.pageList.replacingOccurrences(of: "，", with: ",").replacingOccurrences(of: " ", with: "").split(
            separator: ",")
        {
            let bounds = part.split(separator: "-", omittingEmptySubsequences: false)
            guard bounds.count <= 2, let l = Int(bounds.first ?? ""), let r = Int(bounds.last ?? ""), l > 0, r >= l,
                r <= count, result.count + r - l < 20000
            else { throw FlowError("页码超出范围或格式不正确，共 \(count) 页") }
            result.append(contentsOf: (l - 1)..<r)
        }
        if n.format == "删除所选" {
            let drop = Set(result)
            result = all.filter { !drop.contains($0) }
        }
        guard !result.isEmpty else { throw FlowError("至少需要保留一页") }
        return result
    }
    func render(_ page: PDFPage, _ width: Int) throws -> CGImage {
        guard let p = page.pageRef else { throw FlowError("无法解析 PDF 页面") }
        let size = page.bounds(for: .cropBox).size
        let side = page.rotation % 180 == 0 ? size : CGSize(width: size.height, height: size.width)
        guard side.width.isFinite, side.height.isFinite, min(side.width, side.height) > 0.001,
            max(side.width, side.height) < 1e9
        else { throw FlowError("页面尺寸无效") }
        let scale = CGFloat(width == 0 ? 2200 : width) / max(side.width, side.height)
        let w = Int(ceil(side.width * scale))
        let h = Int(ceil(side.height * scale))
        let c = try bitmap(w, h)
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        c.setFillColor(CGColor(gray: 1, alpha: 1))
        c.fill(rect)
        // CGPDFPageGetDrawingTransform will not enlarge a small page by itself.
        c.scaleBy(x: scale, y: scale)
        c.concatenate(
            p.getDrawingTransform(
                .cropBox, rect: CGRect(origin: .zero, size: side), rotate: 0, preserveAspectRatio: true))
        c.drawPDFPage(p)
        guard let image = c.makeImage() else { throw FlowError("页面渲染失败") }
        return image
    }
    private func jpeg(_ raw: CGImage, _ quality: Double) throws -> CGImage {
        let bytes = NSMutableData()
        guard let d = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw FlowError("JPEG 不可用")
        }
        CGImageDestinationAddImage(d, raw, [kCGImageDestinationLossyCompressionQuality: quality / 100] as CFDictionary)
        guard CGImageDestinationFinalize(d), let src = CGDataProvider(data: bytes),
            let image = CGImage(
                jpegDataProviderSource: src, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw FlowError("JPEG 压缩失败") }
        return image
    }
    func merge(_ urls: [URL], to output: URL, _ n: FlowNode) throws {
        var box = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
        guard let context = CGContext(output as CFURL, mediaBox: &box, nil) else { throw FlowError("无法创建 PDF") }
        var number = 0
        func append(_ image: CGImage?, _ pdf: CGPDFPage?, _ size: CGSize) throws {
            guard size.width.isFinite && size.height.isFinite && min(size.width, size.height) > 0 else {
                throw FlowError("页面尺寸无效")
            }
            var page = n.a4 ? box : CGRect(origin: .zero, size: size)
            let data = Data(bytes: &page, count: MemoryLayout<CGRect>.size)
            context.beginPDFPage([kCGPDFContextMediaBox: data] as CFDictionary)
            number += 1
            context.saveGState()
            var rect = n.a4 ? page.insetBy(dx: 18, dy: 18) : page
            if n.footer {
                rect.origin.y += 20
                rect.size.height -= 20
            }
            if let image {
                let k = min(rect.width / CGFloat(image.width), rect.height / CGFloat(image.height))
                let w = k * CGFloat(image.width)
                let h = k * CGFloat(image.height)
                context.interpolationQuality = .high
                context.draw(image, in: CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h))
            } else if let pdf {
                let scale = min(rect.width / size.width, rect.height / size.height)
                context.translateBy(x: rect.midX - size.width * scale / 2, y: rect.midY - size.height * scale / 2)
                context.scaleBy(x: scale, y: scale)
                context.concatenate(
                    pdf.getDrawingTransform(
                        .cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true))
                context.drawPDFPage(pdf)
            }
            context.restoreGState()
            if n.footer {
                let title = "\(output.flowBase.prefix(48))   ·   \(number)"
                let label = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 9)])
                context.textPosition = CGPoint(x: 20, y: 10)
                CTLineDraw(CTLineCreateWithAttributedString(label), context)
            }
            context.endPDFPage()
        }
        for u in urls {
            try gate.check()
            if u.flowKind == .image {
                try autoreleasepool {
                    let image = try read(u, n)
                    try append(image, nil, CGSize(width: image.width, height: image.height))
                }
            } else {
                let doc = try openPDF(u)
                for i in 0..<doc.pageCount {
                    try gate.check()
                    try autoreleasepool {
                        guard let page = doc.page(at: i), let ref = page.pageRef else {
                            throw FlowError("无法读取第 \(i+1) 页")
                        }
                        var size = page.bounds(for: .cropBox).size
                        if page.rotation % 180 != 0 { size = CGSize(width: size.height, height: size.width) }
                        if n.op == .compress {
                            let image = try jpeg(render(page, n.width), n.quality)
                            try append(image, nil, size)
                        } else {
                            try append(nil, ref, size)
                        }
                    }
                }
            }
        }
        context.closePDF()
        guard number > 0, try openPDF(output).pageCount == number else { throw FlowError("PDF 页数核对失败") }
    }
    func writePages(_ d: PDFDocument, _ indices: [Int], _ n: FlowNode, _ u: URL) throws {
        let out = PDFDocument()
        for i in indices {
            try gate.check()
            guard let page = d.page(at: i)?.copy() as? PDFPage else { throw FlowError("找不到页面") }
            if n.crop > 0 {
                let b = page.bounds(for: .cropBox)
                page.setBounds(
                    b.insetBy(dx: b.width * CGFloat(n.crop) / 100, dy: b.height * CGFloat(n.crop) / 100), for: .cropBox)
            }
            page.rotation = (page.rotation + n.rotation) % 360
            out.insert(page, at: out.pageCount)
        }
        guard out.write(to: u), try openPDF(u).pageCount == indices.count else { throw FlowError("无法保存 PDF") }
    }
    func recognize(_ image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
    func text(_ u: URL, _ n: FlowNode) throws -> String {
        if n.op == .ocr && u.flowKind == .image { return try recognize(read(u, n)) }
        let d = try openPDF(u)
        var result = [String]()
        for i in try select(n, d.pageCount) {
            try gate.check()
            try autoreleasepool {
                guard let page = d.page(at: i) else { throw FlowError("页面读取失败") }
                result.append(n.op == .ocr ? try recognize(render(page, 2400)) : page.string ?? "")
            }
        }
        return result.joined(separator: "\n\n")
    }
}
