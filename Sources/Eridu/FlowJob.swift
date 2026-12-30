import CryptoKit
import Foundation
import PDFKit

struct FlowRequest: Identifiable {
    var id = UUID()
    let recipe: FlowRecipe
    let files: [URL]
    let destination: URL
    let actor: String
    let custom: String
    var auto = false
    var test = false
}

enum FlowNaming {
    // Foundation canonicalizes /private/tmp as /tmp only after the path exists.
    // Resolve an existing ancestor before deriving a new, stable output path.
    static func destination(_ url: URL) -> URL {
        var parent = url.standardizedFileURL
        var missing = [String]()
        while parent.pathComponents.count > 1 && !FileManager.default.fileExists(atPath: parent.path) {
            missing.append(parent.lastPathComponent)
            parent = parent.deletingLastPathComponent()
        }
        return missing.reversed().reduce(parent.resolvingSymlinksInPath().standardizedFileURL) {
            $0.appendingPathComponent($1, isDirectory: true)
        }
    }
    static func safe(_ s: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:").union(.controlCharacters)
        var name = s.components(separatedBy: invalid).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        while name.utf8.count > 190 { name.removeLast() }
        return name.isEmpty ? "未命名" : name
    }
    static func fresh(_ parent: URL, _ stem: String, _ ext: String = "") -> URL {
        var i = 1
        while true {
            let suffix = i == 1 ? "" : " (\(i))"
            let file = parent.appendingPathComponent(safe(stem) + suffix + (ext.isEmpty ? "" : "." + safe(ext)))
            if !FileManager.default.fileExists(atPath: file.path)
                && (try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) == nil
            {
                return file
            }
            i += 1
        }
    }
    static func date(_ fmt: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = fmt
        return f.string(from: Date())
    }
}

final class FlowJob {
    let request: FlowRequest
    let gate: FlowGate
    let notify: (String, String) -> Void
    let interaction: (FlowNode, [URL]) throws -> String
    private lazy var images = FlowImaging(gate) { [weak self] in self?.notify("log", $0) }
    private let fm = FileManager.default
    private(set) var created: [URL] = []
    private(set) var errors: [String] = []
    private(set) var root: URL
    private var reserved = false
    private var output: URL
    private var custom: String
    private var verified = false
    private var groupMap = [URL: String]()
    private var originals = [URL: String]()
    private struct Receipt: Equatable {
        let inode: UInt64
        let device: UInt64
        let size: UInt64
        let modified: Date
        init?(_ url: URL) {
            guard let stats = try? FileManager.default.attributesOfItem(atPath: url.path),
                stats[.type] as? FileAttributeType == .typeRegular,
                let ino = (stats[.systemFileNumber] as? NSNumber)?.uint64Value,
                let dev = (stats[.systemNumber] as? NSNumber)?.uint64Value,
                let bytes = (stats[.size] as? NSNumber)?.uint64Value,
                let date = stats[.modificationDate] as? Date
            else { return nil }
            inode = ino
            device = dev
            size = bytes
            modified = date
        }
    }
    private var receipts = [URL: Receipt]()
    private var shared = Set<URL>()
    private func owns(_ file: URL) -> Bool {
        guard !shared.contains(file), let receipt = receipts[file],
            file.standardizedFileURL.path.hasPrefix(root.path + "/"),
            file.resolvingSymlinksInPath().standardizedFileURL.path == file.standardizedFileURL.path,
            Receipt(file) == receipt
        else { return false }
        return true
    }
    private var count = 0
    private var title = ""
    private(set) var active: [URL] = []
    init(
        _ request: FlowRequest, _ gate: FlowGate, notify: @escaping (String, String) -> Void,
        interaction: @escaping (FlowNode, [URL]) throws -> String
    ) {
        self.request = request
        self.gate = gate
        self.notify = notify
        self.interaction = interaction
        var stem = FlowNaming.safe(request.recipe.name)
        while stem.utf8.count > 145 { stem.removeLast() }
        root = FlowNaming.fresh(
            FlowNaming.destination(request.destination),
            "\(stem)_\(FlowNaming.date("yyyyMMdd_HHmmss"))_\(request.id.uuidString.prefix(12))")
        output = root
        custom = request.custom
    }
    func variables(_ template: String, _ file: URL, _ index: Int) -> String {
        let values: [String: String] = [
            "原文件名": originals[file] ?? file.flowBase, "扩展名": file.flowExt,
            "当前日期": FlowNaming.date("yyyy-MM-dd"), "当前时间": FlowNaming.date("HHmmss"),
            "序号": String(format: "%03d", index + 1), "文件数量": "\(count)", "文件类型": file.flowKind.rawValue,
            "输出目录": output.lastPathComponent, "自定义名称": custom, "当前角色": request.actor,
            "任务名称": request.recipe.name, "年": FlowNaming.date("yyyy"), "月": FlowNaming.date("MM"),
            "日": FlowNaming.date("dd"),
        ]
        // Never reparse a user-supplied value as another template.
        var result = ""
        var remaining = template[...]
        while let start = remaining.firstIndex(of: "{"), let end = remaining[start...].firstIndex(of: "}") {
            let key = String(remaining[remaining.index(after: start)..<end])
            result += remaining[..<start]
            result += values[key] ?? String(remaining[start...end])
            if result.utf8.count > 8192 { return String(result.prefix(8192)) }
            remaining = remaining[remaining.index(after: end)...]
        }
        return result + remaining
    }
    private func matches(_ f: URL, _ n: FlowNode) throws -> Bool {
        let x: String
        switch n.field {
        case .all: return true
        case .kind: x = f.flowKind.rawValue
        case .ext: x = f.flowExt
        case .count: x = "\(count)"
        case .size: x = String(format: "%g", Double(f.flowSize) / 1e6)
        case .name: x = f.lastPathComponent
        case .source: x = f.deletingLastPathComponent().path
        case .hour: x = "\(Calendar.current.component(.hour,from:Date()))"
        case .custom: x = custom
        case .pages: x = f.flowKind == .pdf ? "\(try images.openPDF(f).pageCount)" : "0"
        case .width, .height, .direction:
            var (w, h, _) = FlowImaging.info(f)
            if f.flowKind == .video {
                let media = try FlowTools.media(f, gate)
                w = media.width
                h = media.height
            }
            x = n.field == .width ? "\(w)" : n.field == .height ? "\(h)" : (w == h ? "方形" : w > h ? "横向" : "纵向")
        }
        return n.comparison.test(x, n.value)
    }
    private func directory(_ path: URL) throws -> URL {
        let target = path.standardizedFileURL.path
        guard target == root.path || target.hasPrefix(root.path + "/"),
            path.resolvingSymlinksInPath().standardizedFileURL.path == target
        else { throw FlowError("输出文件夹已改变") }
        if !reserved {
            try fm.createDirectory(
                at: root.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            reserved = true
        }
        try fm.createDirectory(at: path, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard path.resolvingSymlinksInPath().standardizedFileURL.path == target else { throw FlowError("输出文件夹已改变") }
        return path
    }
    private func append(_ u: URL, from original: URL? = nil) throws -> URL {
        guard fm.fileExists(atPath: u.path) else { throw FlowError("输出未生成") }
        if let f = original { originals[u] = originals[f] ?? f.flowBase }
        created.append(u)
        receipts[u] = Receipt(u)
        return u
    }
    private func measure(_ urls: [URL]) throws {
        let grouped = Dictionary(grouping: urls.filter { !$0.hasDirectoryPath }, by: \.flowSize)
        var duplicated = [String]()
        for files in grouped.values where files.count > 1 {
            var hashes = [SHA256.Digest: String]()
            for f in files {
                try gate.check()
                let stream = try FileHandle(forReadingFrom: f)
                defer { try? stream.close() }
                var hash = SHA256()
                while let chunk = try stream.read(upToCount: 1_048_576), !chunk.isEmpty {
                    try gate.check()
                    hash.update(data: chunk)
                }
                if let other = hashes.updateValue(f.lastPathComponent, forKey: hash.finalize()) {
                    duplicated.append(other + " = " + f.lastPathComponent)
                }
            }
        }
        let size = flowBytes(urls.reduce(0) { $0 + $1.flowSize })
        notify(
            "log",
            "\(urls.count) 项 · \(size)（目录不递归） · 重复 \(duplicated.count) 项"
                + (duplicated.isEmpty ? "" : " · " + duplicated.prefix(12).joined(separator: "，")))
    }
    private func archive(_ urls: [URL], _ dest: URL) throws {
        // Group names are inherited from the grouping step. Staging always holds independent copies.
        let stage = try directory(root.appendingPathComponent(".zip-" + UUID().uuidString))
        defer { try? fm.removeItem(at: stage) }
        for f in urls {
            try gate.check()
            let dir = try groupMap[f].map { try directory(stage.appendingPathComponent($0)) } ?? stage
            let file = FlowNaming.fresh(dir, f.flowBase, f.pathExtension)
            try fm.copyItem(at: f, to: file)
        }
        try gate.run("/usr/bin/tar", ["--no-mac-metadata", "-a", "-cf", dest.path, "-C", stage.path, "."])
        try gate.run("/usr/bin/unzip", ["-tqq", dest.path])
    }
    private func unpack(_ file: URL, to dir: URL) throws {
        guard file.flowExt == "zip" else { throw FlowError("只接受 ZIP 格式") }
        let names = try gate.run("/usr/bin/zipinfo", ["-1", file.path]).split(separator: "\n")
        let details = try gate.run("/usr/bin/zipinfo", ["-l", file.path])
        guard names.count <= 10000,
            names.allSatisfy({ !$0.hasPrefix("/") && !$0.contains("\\") && !$0.split(separator: "/").contains("..") })
        else { throw FlowError("ZIP 中存在不安全路径或文件过多") }
        let rows = details.split(separator: "\n").dropFirst(2).dropLast()
        guard rows.count == names.count else { throw FlowError("无法核对 ZIP 清单") }
        var total: Int64 = 0
        for row in rows {
            let fields = row.split(separator: " ")
            guard let flag = row.first, "-d?".contains(flag), fields.count > 4, let n = Int64(fields[3]),
                0...8_000_000_000 ~= n
            else { throw FlowError("不支持链接或异常 ZIP 条目") }
            total += n
        }
        guard total <= 8_000_000_000 else { throw FlowError("解压上限为 8 GB") }
        _ = try directory(dir)
        try gate.run(
            "/usr/bin/tar",
            ["-xkf", file.path, "--no-same-owner", "--no-same-permissions", "--no-mac-metadata", "-C", dir.path])
    }
    private func process(_ f: URL, _ n: FlowNode, _ index: Int) throws -> [URL] {
        let ext = f.pathExtension
        let base = f.flowBase
        let prefix = n.text.isEmpty ? base : variables(n.text, f, index)
        var dir = try directory(output)
        if n.op == .group || n.byDate {
            let cat = n.byDate ? FlowNaming.date("yyyy-MM-dd") : f.flowKind.rawValue
            dir = try directory(dir.appendingPathComponent(cat))
        }
        func dest(_ ext: String, _ name: String? = nil) -> URL { FlowNaming.fresh(dir, name ?? prefix, ext) }
        let file: URL
        switch n.op {
        case .copy, .rename, .group, .move:
            file = dest(ext)
            if n.op == .move {
                guard owns(f) else { throw FlowError("仅能移动本次新建、未修改且未分享的普通文件副本") }
                try fm.moveItem(at: f, to: file)
                created.removeAll { $0 == f }
            } else {
                try fm.copyItem(at: f, to: file)
            }
            if n.op == .group { groupMap[file] = f.flowKind.rawValue }
        case .image, .correct:
            file = dest(n.format)
            try images.encode(images.read(f, n), file, n.quality)
        case .pages:
            let doc = try images.openPDF(f)
            file = dest("pdf")
            try images.writePages(doc, images.select(n, doc.pageCount), n, file)
        case .split, .raster:
            let doc = try images.openPDF(f)
            var files = [URL]()
            for i in try images.select(n, doc.pageCount) {
                try gate.check()
                try autoreleasepool {
                    let u = dest(n.op == .split ? "pdf" : n.format, prefix + String(format: "_%03d", i + 1))
                    if n.op == .split {
                        try images.writePages(doc, [i], n, u)
                    } else if let page = doc.page(at: i) {
                        try images.encode(images.render(page, n.width), u, n.quality)
                    }
                    files.append(try append(u, from: f))
                }
            }
            return files
        case .extract, .ocr:
            file = dest("txt")
            let result = try images.text(f, n)
            if result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw FlowError("未识别到文字，扫描件可尝试 OCR") }
            try Data(result.utf8).write(to: file, options: .withoutOverwriting)
        case .compress:
            file = dest("pdf", prefix + "_压缩")
            try images.merge([f], to: file, n)
        case .office:
            guard let tool = FlowTools.office else { throw FlowError("未安装 LibreOffice") }
            if !verified {
                try FlowTools.verifyOffice(tool, gate)
                verified = true
            }
            file = dest(n.format)
            try FlowTools.document(f, file, n, gate)
        case .video, .frame, .gif, .audio:
            let suffix = n.op == .frame ? "png" : n.op == .gif ? "gif" : n.format
            file = dest(suffix)
            try FlowTools.transcode(f, file, n, gate)
        case .unzip:
            file = dest("", prefix + "_解压")
            try unpack(f, to: file)
        default: throw FlowError("不支持的节点")
        }
        if let group = groupMap[f] { groupMap[file] = group }
        return [try append(file, from: f)]
    }
    private func execute(_ n: FlowNode) throws {
        count = active.count
        if n.op == .load {
            active = request.files
            return
        }
        var matched = [URL]()
        var rest = [URL]()
        for u in active {
            try gate.check()
            if try matches(u, n) { matched.append(u) } else { rest.append(u) }
        }
        if n.op == .filter {
            guard !matched.isEmpty else { throw FlowError("没有符合筛选条件的文件") }
            active = matched
            return
        }
        guard let first = matched.first else {
            notify("log", "条件不匹配，已跳过")
            return
        }
        try n.validated()
        var results: [URL] = []
        switch n.op {
        case .folder:
            output = try directory(FlowNaming.fresh(output, variables(n.text, first, 0)))
            return
        case .sort:
            switch n.format {
            case "拍摄时间":
                let keyed = matched.map { ($0, FlowImaging.info($0).2) }
                results = keyed.sorted { ($0.1, $0.0.lastPathComponent) < ($1.1, $1.0.lastPathComponent) }.map(\.0)
            case "大小": results = matched.sorted { $0.flowSize < $1.flowSize }
            case "文件类型": results = matched.sorted { $0.flowKind.rawValue < $1.flowKind.rawValue }
            case "反向": results = matched.reversed()
            case "当前顺序": return
            default:
                results = matched.sorted {
                    $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
                }
            }
        case .analyze:
            try measure(matched)
            return
        case .notice, .action, .voice:
            notify(n.op == .notice ? "notice" : n.op == .voice ? "voice" : "action", variables(n.text, first, 0))
            return
        case .preview, .confirm, .prompt, .share, .clean:
            if request.test {
                notify("log", "试运行跳过对话及外发")
                return
            }
            if n.op == .clean {
                let retained = Set(active)
                let obsolete = created.filter { !retained.contains($0) && owns($0) }
                // Only safely reproducible intermediates are offered for removal.
                guard !obsolete.isEmpty, errors.isEmpty, active.contains(where: created.contains) else { return }
                if try interaction(n, obsolete) == "clean" {
                    for u in obsolete {
                        try gate.check()
                        guard owns(u) else {
                            notify("log", "文件已变更，保留 " + u.lastPathComponent)
                            continue
                        }
                        try fm.trashItem(at: u, resultingItemURL: nil)
                        created.removeAll { $0 == u }
                        receipts[u] = nil
                    }
                }
            } else {
                let answer = try interaction(n, matched)
                if n.op == .prompt { custom = answer }
                if n.op == .share { shared.formUnion(matched) }
            }
            return
        case .archive, .pdf, .stitch:
            let ext = n.op == .pdf ? "pdf" : n.op == .stitch ? n.format : "zip"
            let dest = FlowNaming.fresh(
                try directory(output), n.text.isEmpty ? request.recipe.name : variables(n.text, first, 0), ext)
            if n.op == .archive {
                try archive(matched, dest)
            } else if n.op == .pdf {
                try images.merge(matched, to: dest, n)
            } else {
                try images.encode(images.stitch(matched, n), dest, n.quality)
            }
            results = [try append(dest)]
        default:
            var ordered = [URL]()
            var i = 0
            for u in active {
                guard i < matched.count, matched[i] == u else {
                    ordered.append(u)
                    continue
                }
                try gate.check()
                notify("step", "\(title) · \(i+1)/\(matched.count) · \(u.lastPathComponent)")
                do {
                    let array = try autoreleasepool { try process(u, n, i) }
                    ordered += array
                    results += array
                } catch {
                    if gate.cancelled { throw error }
                    let msg = "\(title) · \(u.lastPathComponent) · \(error.localizedDescription)"
                    errors.append(msg)
                    notify("log", msg)
                }
                i += 1
            }
            // Stop before aggregating or sharing an incomplete batch. Retain valid outputs.
            if !errors.isEmpty { throw FlowError(errors.first ?? "部分文件处理失败") }
            active = ordered
            return
        }
        active = results + rest
    }
    func run() throws -> [URL] {
        try request.recipe.validateBounds()
        guard request.destination.flowLocal else { throw FlowError("请选择本地输出目录") }
        let nodes = request.recipe.nodes.filter(\.enabled)
        guard !nodes.isEmpty, !request.files.isEmpty else { throw FlowError("请添加文件和步骤") }
        guard request.files.allSatisfy({ $0.flowLocal && fm.isReadableFile(atPath: $0.path) }) else {
            throw FlowError("输入文件不存在或无读取权限")
        }
        for f in request.files {
            let path = f.resolvingSymlinksInPath().standardizedFileURL.path
            let type = try fm.attributesOfItem(atPath: f.path)[.type] as? FileAttributeType
            guard type == .typeRegular || type == .typeDirectory else { throw FlowError("请直接选择普通文件或文件夹，不能使用链接或设备") }
            if request.auto && path != f.standardizedFileURL.path { throw FlowError("自动化输入位置已改变") }
            if path == "/" || root.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(path + "/") {
                throw FlowError("输出目录不能位于输入文件夹中")
            }
        }
        active = request.files
        for (i, n) in nodes.enumerated() {
            try gate.check()
            title = "\(i+1)/\(nodes.count) · \(n.op.rawValue)"
            notify("step", title)
            do { try execute(n) } catch {
                throw FlowError(
                    error.localizedDescription.hasPrefix(title)
                        ? error.localizedDescription : title + " · " + error.localizedDescription)
            }
        }
        try gate.check()
        return active
    }
}
