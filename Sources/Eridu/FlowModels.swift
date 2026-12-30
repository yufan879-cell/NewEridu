import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

struct FlowError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum FlowKind: String, CaseIterable, Codable {
    case image = "图片"
    case pdf = "PDF"
    case office = "文档"
    case video = "视频"
    case audio = "音频"
    case archive = "压缩包"
    case folder = "文件夹"
    case other = "其他"
    static func detect(_ u: URL) -> Self {
        if u.hasDirectoryPath { return .folder }
        switch u.pathExtension.lowercased() {
        case "png", "jpeg", "jpg", "webp", "heic", "heif", "tif", "tiff", "bmp", "gif", "avif", "jp2", "ico", "dng":
            return .image
        case "pdf": return .pdf
        case "docx", "doc", "xlsx", "xls", "pptx", "ppt", "odt", "ods", "odp", "txt", "rtf", "md", "markdown", "html",
            "htm", "csv":
            return .office
        case "mp4", "mov", "mkv", "avi", "webm", "m4v", "mpeg", "mpg", "ts": return .video
        case "mp3", "wav", "flac", "aac", "m4a", "ogg", "opus", "aiff", "aif", "caf": return .audio
        case "zip", "rar", "tar", "gz", "7z", "xz": return .archive
        default: return .other
        }
    }
}

extension URL {
    var flowSize: Int64 { (try? resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0 }
    var flowLocal: Bool {
        isFileURL && (host ?? "").isEmpty && path.hasPrefix("/") && !path.contains("\0") && !path.hasPrefix("/dev/")
    }
    var flowBase: String { deletingPathExtension().lastPathComponent }
    var flowExt: String { pathExtension.lowercased() }
    var flowKind: FlowKind { .detect(self) }
}
func flowBytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

enum FlowOp: String, Codable, CaseIterable, Identifiable {
    case load = "重新读取输入"
    case filter = "仅保留匹配文件"
    case sort = "文件排序"
    case analyze = "大小与重复检查"
    case group = "按类型复制分组"
    case rename = "批量命名副本"
    case folder = "新建输出子目录"
    case copy = "保存副本"
    case move = "移动本次中间副本"
    case image = "图片转换与压缩"
    case correct = "纸张纠偏与增强"
    case stitch = "纵向拼接图片"
    case ocr = "扫描文字识别"
    case pdf = "合并 PDF 与图片"
    case split = "拆分 PDF"
    case pages = "PDF 页面编辑"
    case compress = "压缩 PDF"
    case raster = "PDF 转图片"
    case extract = "提取 PDF 文字"
    case office = "办公文档转换"
    case video = "视频转码与压缩"
    case frame = "视频提帧"
    case gif = "视频转 GIF"
    case audio = "音频转换与提取"
    case archive = "打包 ZIP"
    case unzip = "解压 ZIP"
    case prompt = "填写自定义名称"
    case preview = "预览并确认"
    case confirm = "用户确认"
    case share = "调用系统分享"
    case notice = "显示提示"
    case voice = "播放语音"
    case action = "角色动作"
    case clean = "清理本次中间副本"
    var id: String { rawValue }
    var family: String {
        switch self {
        case .load, .filter, .sort, .analyze, .group, .rename, .folder, .copy, .move: return "整理"
        case .image, .correct, .stitch, .ocr: return "图像"
        case .pdf, .split, .pages, .compress, .raster, .extract, .office: return "文档"
        case .video, .frame, .gif, .audio, .archive, .unzip: return "媒体与压缩"
        default: return "交互"
        }
    }
    var symbol: String {
        switch family {
        case "整理": return "folder"
        case "图像": return "photo"
        case "文档": return "doc.richtext"
        case "媒体与压缩": return "play.square.stack"
        default: return "bubble.left.and.bubble.right"
        }
    }
    var missing: String? {
        switch self {
        case .video, .frame, .gif, .audio: return FlowTools.ffmpeg == nil ? "需要 FFmpeg" : nil
        case .office: return FlowTools.office == nil ? "需要 LibreOffice" : nil
        default: return nil
        }
    }
    var formats: [String] {
        switch self {
        case .image, .correct, .stitch, .raster:
            return FlowTools.imageFormats
        case .audio: return FlowTools.audioFormats
        case .video: return FlowTools.videoFormats
        case .office: return ["pdf", "docx", "txt", "md"]
        case .sort: return ["文件名", "拍摄时间", "大小", "文件类型", "当前顺序", "反向"]
        case .pages: return ["保留与重排", "删除所选"]
        default: return []
        }
    }
    static var quick: [FlowOp] {
        [
            .image, .correct, .stitch, .ocr, .pdf, .split, .pages, .compress, .raster, .extract, .office, .video,
            .frame, .gif, .audio, .archive, .unzip, .rename, .group, .copy, .analyze,
        ].filter { $0.missing == nil }
    }
    static func choices(_ urls: [URL]) -> [FlowOp] {
        if urls.isEmpty { return quick }
        let kinds = Set(urls.map(\.flowKind))
        return quick.filter { op in
            switch op {
            case .image, .correct, .stitch: return kinds == [.image]
            case .pdf, .ocr: return kinds.isSubset(of: [.pdf, .image])
            case .split, .pages, .compress, .raster, .extract: return kinds == [.pdf]
            case .office: return kinds == [.office]
            case .video, .frame, .gif: return kinds == [.video]
            case .audio: return kinds.isSubset(of: [.audio, .video])
            case .unzip: return urls.allSatisfy { $0.flowExt == "zip" }
            default: return true
            }
        }
    }
    static func suggest(_ urls: [URL]) -> FlowOp {
        let kinds = Set(urls.map(\.flowKind))
        if kinds.count == 1, let k = kinds.first {
            switch k {
            case .image: return urls.count > 1 ? .pdf : .image
            case .pdf: return urls.count > 1 ? .pdf : .compress
            case .office: if office.missing == nil { return .office }
            case .video: if video.missing == nil { return .video }
            case .audio: if audio.missing == nil { return .audio }
            case .archive: if urls.allSatisfy({ $0.flowExt == "zip" }) { return .unzip }
            default: break
            }
        }
        return .archive
    }
}

enum FlowField: String, Codable, CaseIterable {
    case all = "无条件"
    case kind = "文件类型"
    case ext = "扩展名"
    case count = "文件数量"
    case size = "大小 MB"
    case name = "文件名"
    case width = "图片或视频宽"
    case height = "图片或视频高"
    case direction = "图片方向"
    case pages = "PDF 页数"
    case source = "所在目录"
    case hour = "小时"
    case custom = "自定义名称"
}
enum FlowCompare: String, Codable, CaseIterable {
    case equals = "等于"
    case not = "不等于"
    case contains = "包含"
    case above = "大于"
    case below = "小于"
    func test(_ a: String, _ b: String) -> Bool {
        let x = a.lowercased()
        let y = b.lowercased()
        switch self {
        case .equals: return x == y
        case .not: return x != y
        case .contains: return x.contains(y)
        case .above: return (Double(x) ?? 0) > (Double(y) ?? 0)
        case .below: return (Double(x) ?? 0) < (Double(y) ?? 0)
        }
    }
}

struct FlowNode: Identifiable, Codable, Equatable {
    var id = UUID()
    var op: FlowOp
    var enabled = true
    var field: FlowField = .all
    var comparison: FlowCompare = .equals
    var value = ""
    var text = ""
    var format = ""
    var quality = 84.0
    var width = 0
    var rotation = 0
    var crop = 0
    var trim = false
    var enhance = false
    var rectify = false
    var a4 = false
    var footer = false
    var pageList = ""
    var start = 0.0
    var seconds = 0.0
    var fps = 0
    var kbps = 0
    var audioRate = 0
    var volume = 100
    var targetMB = 0
    var byDate = false
    init(
        _ op: FlowOp, _ text: String = "", format: String? = nil, when field: FlowField = .all, is value: String = "",
        enabled: Bool = true
    ) {
        self.op = op
        self.text = text
        self.field = field
        self.value = value
        self.enabled = enabled
        self.format = format ?? op.formats.first ?? ""
        switch op {
        case .action: if text.isEmpty { self.text = "开心" }
        case .voice: if text.isEmpty { self.text = "随机" }
        case .gif:
            seconds = 4
            fps = 12
            width = 480
        case .video: width = 1080
        case .rename: if text.isEmpty { self.text = "{序号}_{原文件名}" }
        case .folder: if text.isEmpty { self.text = "{任务名称}_{当前日期}" }
        case .correct:
            self.format = format ?? "png"
            rectify = true
        case .pdf: a4 = true
        case .compress:
            width = 1700
            quality = 72
        case .raster: width = 2200
        case .filter where field == .all:
            self.field = .kind
            self.value = "图片"
        default: break
        }
    }
    func validated() throws {
        if let unavailable = op.missing { throw FlowError(unavailable) }
        guard op.formats.isEmpty || op.formats.contains(format) else { throw FlowError("此引擎不支持 \(format)，请改选输出格式") }
        try validateBounds()
    }
    /// Used before binding editable JSON to SwiftUI. Missing engines are a runtime concern.
    func validateBounds() throws {
        guard (0...12000).contains(width), (0...100).contains(quality), [0, 90, 180, 270].contains(rotation),
            (0...40).contains(crop), (0...240).contains(fps), (0...999999).contains(kbps),
            (0...192000).contains(audioRate), (0...500).contains(volume), (0...1_000_000).contains(targetMB),
            (0...864000).contains(start), (0...864000).contains(seconds), text.count <= 1024, pageList.count <= 8192,
            format.utf8.count <= 128, value.count <= 1024
        else { throw FlowError("参数超出安全范围") }
    }
}

struct FlowRecipe: Identifiable, Codable, Equatable {
    var version = 1
    var id = UUID()
    var name: String
    var icon: String
    var category = "自定义"
    var color = 0
    var note: String
    var nodes: [FlowNode]
    var favorite = false
    var pinned = false
    init(_ name: String, _ icon: String = "square.stack.3d.up", _ note: String = "", _ nodes: [FlowNode] = []) {
        self.name = name
        self.icon = icon
        self.note = note
        self.nodes = nodes
    }
    func validateBounds() throws {
        guard version == 1, nodes.count <= 200, Set(nodes.map(\.id)).count == nodes.count,
            name.count < 512, category.count <= 512, note.count <= 8192, icon.utf8.count <= 256,
            (0...1024).contains(color)
        else { throw FlowError("工作流版本、名称、步骤数量或标识无效") }
        try nodes.forEach { try $0.validateBounds() }
    }
    func clone() -> Self {
        var copy = self
        copy.id = UUID()
        copy.pinned = false
        for i in copy.nodes.indices { copy.nodes[i].id = UUID() }
        return copy
    }
    static func presets() -> [Self] {
        var exam = FlowNode(.correct)
        exam.trim = true
        exam.rectify = true
        var pages = FlowNode(.pdf, "高二物理_试卷批改_{当前日期}")
        pages.footer = true
        var photo = FlowNode(.image, format: "jpg")
        photo.width = 2560
        var name = FlowNode(.rename, "照片_{当前日期}_{序号}")
        name.byDate = true
        var study = FlowNode(.pdf, "学习资料_{当前日期}")
        study.footer = true
        var pack = FlowNode(.archive, "{任务名称}_{当前日期}")
        pack.enabled = false
        var optionalShare = FlowNode(.share)
        optionalShare.enabled = false
        var presets: [Self] = [
            Self(
                "家教试卷整理", "doc.text.viewfinder", "试卷照片 → A4 PDF。检测纸张并保留四周内容，只裁纯白边。拖动调整后请切换为当前顺序。",
                [
                    FlowNode(.filter), FlowNode(.sort), exam, pages, FlowNode(.preview, "核对题号、作图与页边批注。"),
                    FlowNode(.share),
                ]),
            Self(
                "微格教案及课程作业提交", "person.and.background.dotted", "Word、PPT、Excel → PDF。可选合并和打包。",
                [
                    FlowNode(.office, when: .kind, is: "文档"), FlowNode(.preview, "请检查字体、图片、公式、表格及分页。"),
                    FlowNode(.rename, "课程作业_{序号}_{原文件名}"),
                    FlowNode(.pdf, "课程作业_{当前日期}", enabled: false), pack, FlowNode(.share),
                ]),
            Self(
                "物理实验报告整理", "atom", "保留整套分组副本。将 DOCX 报告另转 PDF，再与原实验数据一起打包。",
                [
                    FlowNode(.folder, "大学物理实验报告_{当前日期}"), FlowNode(.rename, "{序号}_{原文件名}"), FlowNode(.group),
                    FlowNode(.office, when: .ext, is: "docx"),
                    FlowNode(.pdf, "大学物理实验报告_{当前日期}", when: .kind, is: "PDF", enabled: false),
                    FlowNode(.preview, "核实附件及实验数据。"), FlowNode(.archive, "物理实验_{当前日期}"), optionalShare,
                ]),
            Self(
                "视频压缩与分享", "film", "选择高度或保留原尺寸。目标体积以源片时长估算。",
                [
                    FlowNode(.filter, when: .kind, is: "视频"), FlowNode(.video), FlowNode(.preview), FlowNode(.share),
                ]),
            Self(
                "照片格式统一", "photo.stack", "按日期归档，默认最长边 2560 px，支持修改质量及命名。",
                [
                    FlowNode(.filter), photo, name, pack, optionalShare,
                ]),
            Self(
                "临时截图快速转发", "rectangle.dashed", "将截图拖入或主动粘贴。预览后调用系统分享。",
                [
                    FlowNode(.filter), FlowNode(.image, format: "png", enabled: false), FlowNode(.preview),
                    FlowNode(.share),
                ]),
            Self(
                "多文件快速打包", "shippingbox", "按内容检查重复，保留全部副本并按类型分组打包。",
                [
                    FlowNode(.analyze), FlowNode(.rename), FlowNode(.group), FlowNode(.archive, "资料包_{当前日期}"),
                    FlowNode(.clean), optionalShare,
                ]),
            Self(
                "PDF 学习资料整理", "books.vertical", "课件、PDF 和图片按输入顺序合并。可选指定页范围与压缩。",
                [
                    FlowNode(.office, when: .kind, is: "文档"), FlowNode(.pages, when: .kind, is: "PDF", enabled: false),
                    study, FlowNode(.compress, enabled: false), FlowNode(.preview),
                ]),
        ]
        for index in presets.indices {
            presets[index].category = "内置"
            presets[index].color = index % 6
            presets[index].pinned = [0, 6].contains(index)
        }
        return presets
    }
}
