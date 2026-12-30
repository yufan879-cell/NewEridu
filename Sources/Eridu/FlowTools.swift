import Foundation
import PDFKit
import UniformTypeIdentifiers

/// Each job gets a fresh gate. Pause is cooperative between items, cancellation also interrupts child processes.
final class FlowGate {
    private let lock = NSCondition()
    private var stopped = false
    private var paused = false
    private var child: Process?
    var cancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }
    func cancel() {
        lock.lock()
        stopped = true
        if let task = child, task.isRunning { task.terminate() }
        lock.broadcast()
        lock.unlock()
    }
    func pause(_ p: Bool) {
        lock.lock()
        paused = p
        lock.broadcast()
        lock.unlock()
    }
    func check() throws {
        lock.lock()
        while paused && !stopped { lock.wait() }
        lock.unlock()
        if cancelled { throw FlowError("已取消") }
    }
    @discardableResult
    func run(
        _ path: String, _ args: [String], in directory: URL? = nil, timeout: TimeInterval = 7200,
        env: [String: String] = [:]
    ) throws -> String {
        try check()
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        if !env.isEmpty {
            process.environment = ProcessInfo.processInfo.environment.merging(env, uniquingKeysWith: { _, new in new })
        }
        process.currentDirectoryURL = directory
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        lock.lock()
        child = process
        if stopped && process.isRunning { process.terminate() }
        lock.unlock()
        let guardTimer = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: guardTimer)
        defer {
            guardTimer.cancel()
            lock.lock()
            child = nil
            lock.unlock()
        }
        var output = Data()
        var truncated = false
        while let d = try pipe.fileHandleForReading.read(upToCount: 16384), !d.isEmpty {
            if output.count + d.count > 4_194_304 {
                truncated = true
                continue
            }
            output.append(d)
        }
        process.waitUntilExit()
        try check()
        guard !truncated else { throw FlowError("工具返回的清单过大，已停止") }
        let log = String(decoding: output, as: UTF8.self)
        guard process.terminationStatus == 0 else {
            let reason = log.trimmingCharacters(in: .whitespacesAndNewlines)
            throw FlowError(reason.isEmpty ? "外部引擎超时或退出（\(process.terminationStatus)）" : String(reason.suffix(800)))
        }
        return log
    }
}

struct FlowMedia {
    var width = 0
    var height = 0
    var seconds = 0.0
    var fps = 0.0
    var kbps = 0
    var summary: String {
        [
            width > 0 ? "\(width)×\(height)" : "", fps > 0 ? String(format: "%.2f fps", fps) : "",
            "\(kbps) kb/s", String(format: "%.1f 秒", seconds),
        ].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    func suggested(_ node: FlowNode) -> Int {
        let length = min(node.seconds > 0 ? node.seconds : seconds, seconds - node.start)
        if node.targetMB > 0 && length > 0 {
            let estimate = Double(node.targetMB) * 7_800 / max(0.01, length)
            return Int(max(64, min(999999, estimate - 128)))
        }
        return node.kbps
    }
}

enum FlowTools {
    static func executable(_ name: String) -> String? {
        ["/opt/homebrew/bin/", "/usr/local/bin/", "/opt/local/bin/"].map { $0 + name }.first(
            where: FileManager.default.isExecutableFile(atPath:))
    }
    static var ffmpeg: String? { executable("ffmpeg") }
    static var ffprobe: String? { executable("ffprobe") }
    static var cwebp: String? { executable("cwebp") }
    static var office: String? {
        let bundled = Bundle.main.bundleURL.deletingLastPathComponent()
        let candidates = [
            URL(fileURLWithPath: "/Applications/LibreOffice.app"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/LibreOffice.app"),
            bundled.appendingPathComponent("Tools/FlowExtras/LibreOffice.app"),
            bundled.deletingLastPathComponent().appendingPathComponent("Tools/FlowExtras/LibreOffice.app"),
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Tools/FlowExtras/LibreOffice.app"),
        ]
        return candidates.map { $0.appendingPathComponent("Contents/MacOS/soffice").path }.first(
            where: FileManager.default.isExecutableFile(atPath:))
    }
    static let destinations = Set(CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])
    static var imageFormats: [String] {
        var types = ["jpg", "png", "heic", "tiff", "gif", "bmp", "avif"].filter {
            destinations.contains(UTType(filenameExtension: $0)?.identifier ?? "")
        }
        if cwebp != nil { types.append("webp") }
        return types
    }
    private static let encoderLock = NSLock()
    private static var encoders = Set<String>()
    private static var inspected = false
    static func probe() {
        guard let bin = ffmpeg, let text = try? FlowGate().run(bin, ["-hide_banner", "-encoders"], timeout: 8) else {
            return
        }
        let items = text.components(separatedBy: "\n").compactMap { line -> String? in
            let chunks = line.split(separator: " ")
            guard chunks.count >= 2 && chunks[0].count == 6 else { return nil }
            return String(chunks[1])
        }
        encoderLock.lock()
        encoders = Set(items)
        inspected = true
        encoderLock.unlock()
    }
    static func supports(_ name: String) -> Bool {
        encoderLock.lock()
        defer { encoderLock.unlock() }
        return !inspected || encoders.contains(name)
    }
    static var videoFormats: [String] {
        var result = [String]()
        if supports("libx264") || supports("h264_videotoolbox") { result += ["mp4", "mov", "mkv"] }
        if supports("mpeg4") { result.append("avi") }
        if supports("libvpx-vp9") && supports("libopus") { result.append("webm") }
        return result
    }
    static var audioFormats: [String] {
        ["mp3", "wav", "flac", "aac", "m4a", "ogg"].filter { supports(audioCodec($0)) }
    }
    static func audioCodec(_ format: String) -> String {
        ["mp3": "libmp3lame", "wav": "pcm_s16le", "flac": "flac", "ogg": "libopus"][format] ?? "aac"
    }
    private static let safeInput = [
        "-protocol_whitelist", "file", "-format_whitelist",
        "mov,mp4,m4a,3gp,3g2,mj2,matroska,webm,avi,flv,mpeg,mpegts,wav,mp3,ogg,flac,aac,aiff,caf",
    ]
    static func media(_ file: URL, _ gate: FlowGate) throws -> FlowMedia {
        guard let probe = ffprobe else { throw FlowError("未找到 ffprobe") }
        let raw = try gate.run(
            probe,
            ["-v", "error"] + safeInput + [
                "-show_entries", "stream=width,height,avg_frame_rate:format=duration,bit_rate", "-of", "json",
                file.path,
            ], timeout: 30)
        guard let json = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
            let info = json["format"] as? [String: String]
        else { throw FlowError("无法读取媒体信息") }
        var m = FlowMedia()
        m.seconds = Double(info["duration"] ?? "") ?? 0
        m.kbps = (Int(info["bit_rate"] ?? "") ?? 0) / 1000
        let tracks = json["streams"] as? [[String: Any]] ?? []
        if let video = tracks.first(where: { $0["width"] != nil }) {
            m.width = video["width"] as? Int ?? 0
            m.height = video["height"] as? Int ?? 0
            let r = (video["avg_frame_rate"] as? String ?? "0/1").split(separator: "/").compactMap { Double($0) }
            if r.count == 2 && r[1] > 0 { m.fps = r[0] / r[1] }
        }
        return m
    }
    static func transcode(_ src: URL, _ dest: URL, _ n: FlowNode, _ gate: FlowGate) throws {
        guard let tool = ffmpeg else { throw FlowError("未安装 FFmpeg") }
        guard [.video, .audio].contains(src.flowKind) else { throw FlowError("请选择视频或音频") }
        var args = ["-v", "error", "-nostdin", "-n", "-threads", "2", "-filter_threads", "2"] + safeInput
        if n.start > 0 { args += ["-ss", String(n.start)] }
        args += ["-i", src.path, "-threads", "2", "-map_metadata", "-1"]
        if n.seconds > 0 { args += ["-t", String(n.seconds)] }
        switch n.op {
        case .audio:
            args += ["-map", "0:a:0", "-vn", "-c:a", audioCodec(n.format), "-af", "volume=\(Double(n.volume)/100)"]
            if n.audioRate > 0 { args += ["-ar", String(n.audioRate)] }
            if n.kbps > 0 && !["wav", "flac"].contains(n.format) { args += ["-b:a", "\(n.kbps)k"] }
        case .frame: args += ["-frames:v", "1", "-update", "1"]
        case .gif:
            let scale = n.width > 0 ? ",scale=\(n.width):-2:flags=lanczos" : ""
            args += ["-an", "-vf", "fps=\(max(1,n.fps))\(scale),split[a][b];[a]palettegen[p];[b][p]paletteuse"]
        default:
            let codec =
                n.format == "webm"
                ? "libvpx-vp9" : (n.format == "avi" ? "mpeg4" : (supports("libx264") ? "libx264" : "h264_videotoolbox"))
            args += [
                "-map", "0:v:0", "-map", "0:a:0?", "-c:v", codec, "-pix_fmt", "yuv420p", "-c:a",
                n.format == "webm" ? "libopus" : (n.format == "avi" ? "libmp3lame" : "aac"), "-b:a", "128k",
            ]
            args += [
                "-vf", n.width > 0 ? "scale=-2:'min(\(n.width),trunc(ih/2)*2)'" : "scale=trunc(iw/2)*2:trunc(ih/2)*2",
            ]
            if n.fps > 0 { args += ["-r", String(n.fps)] }
            let rate = n.targetMB > 0 ? try media(src, gate).suggested(n) : n.kbps
            if rate > 0 { args += ["-b:v", "\(rate)k"] }
            if codec == "libx264" {
                args += ["-preset", "veryfast"]
                if rate == 0 { args += ["-crf", "24"] }
            }
            if codec == "libvpx-vp9" { args += ["-deadline", "realtime", "-cpu-used", "6"] }
        }
        try gate.run(tool, args + [dest.path])
        guard dest.flowSize > 0 else { throw FlowError("输出为空，请检查起始时间及输入文件") }
    }
    static func verifyOffice(_ tool: String, _ gate: FlowGate) throws {
        let app = URL(fileURLWithPath: tool).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        try gate.run(
            "/usr/bin/codesign",
            [
                "--verify", "--strict",
                "-R=anchor apple generic and identifier \"org.libreoffice.script\" and certificate leaf[subject.OU] = \"7P5S3ZLCN7\"",
                app.path,
            ], timeout: 40)
    }
    static func document(_ src: URL, _ dest: URL, _ n: FlowNode, _ gate: FlowGate) throws {
        guard let bin = office else { throw FlowError("未安装 LibreOffice") }
        guard src.flowKind == .office else { throw FlowError("此操作需要 Word、PPT、Excel 或文本文件") }
        guard n.format == "pdf" || !["ppt", "pptx", "odp", "xls", "xlsx", "ods", "csv"].contains(src.flowExt) else {
            throw FlowError("演示文稿和表格仅支持输出 PDF")
        }
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent("Eridu-Office-" + UUID().uuidString)
        let profile = staging.appendingPathComponent("profile")
        try FileManager.default.createDirectory(
            at: profile.appendingPathComponent("user"), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: staging) }
        let noLinks = """
            <?xml version="1.0" encoding="UTF-8"?>
            <oor:items xmlns:oor="http://openoffice.org/2001/registry">
             <item oor:path="/org.openoffice.Office.Common/Security/Scripting"><prop oor:name="MacroSecurityLevel" oor:op="fuse"><value>3</value></prop></item>
             <item oor:path="/org.openoffice.Office.Common/Security/Scripting"><prop oor:name="BlockUntrustedRefererLinks" oor:op="fuse"><value>true</value></prop></item>
             <item oor:path="/org.openoffice.Office.Writer/Content/Update"><prop oor:name="Link" oor:op="fuse"><value>1</value></prop></item>
             <item oor:path="/org.openoffice.Office.Calc/Content/Update"><prop oor:name="Link" oor:op="fuse"><value>1</value></prop></item>
            </oor:items>
            """
        try Data(noLinks.utf8).write(to: profile.appendingPathComponent("user/registrymodifications.xcu"))
        let format = n.format == "txt" ? "txt:Text (encoded):UTF8" : n.format
        // Headless LibreOffice needs explicit Fontconfig discovery on macOS. Without
        // it, text extraction may pass even when all Chinese glyphs render as boxes.
        let config = staging.appendingPathComponent("fonts.conf")
        let fonts = """
            <?xml version="1.0"?>
            <fontconfig>
                <dir>/System/Library/Fonts</dir>
                <dir>/Library/Fonts</dir>
                <dir>~/Library/Fonts</dir>
                <dir>/System/Library/AssetsV2/com_apple_MobileAsset_Font8</dir>
                <cachedir prefix="xdg">fontconfig</cachedir>
            </fontconfig>
            """
        try Data(fonts.utf8).write(to: config)
        let fontConfig =
            ["/opt/homebrew/etc/fonts/fonts.conf", "/usr/local/etc/fonts/fonts.conf"].first(
                where: FileManager.default.isReadableFile(atPath:)) ?? config.path
        let result = try gate.run(
            bin,
            [
                "-env:UserInstallation=\(profile.absoluteString)", "--headless", "--norestore", "--nodefault",
                "--nofirststartwizard", "--convert-to", format, "--outdir", staging.path, src.path,
            ], in: staging, timeout: 300, env: ["FONTCONFIG_FILE": fontConfig])
        let out = staging.appendingPathComponent(src.flowBase).appendingPathExtension(n.format)
        guard out.flowSize > 0 else { throw FlowError("文档转换未生成结果。\(result.suffix(400))") }
        if n.format == "pdf", (PDFDocument(url: out)?.pageCount ?? 0) == 0 { throw FlowError("转换后的 PDF 未通过页数检查") }
        try FileManager.default.copyItem(at: out, to: dest)
    }
}
