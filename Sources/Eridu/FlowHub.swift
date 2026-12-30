import AppKit
import Carbon
import Quartz
import SwiftUI

struct FlowRun: Identifiable, Codable {
    var id = UUID()
    var date = Date()
    var title: String
    var status: String
    var results: [URL]
    var details: [String]
}
struct FlowTrigger: Identifiable, Codable {
    var id: UUID
    var folder: URL?
    var interval = 0
    var slot = 0
    static func allowed(_ folder: URL) -> Bool {
        guard folder.flowLocal, folder.pathComponents.count > 2,
            folder.standardizedFileURL.path != FileManager.default.homeDirectoryForCurrentUser.path
        else { return false }
        return folder.standardizedFileURL.path == folder.resolvingSymlinksInPath().standardizedFileURL.path
    }
}
struct FlowComponent: Identifiable {
    let id: String
    let version: String
    let formats: String
    let path: String
    let link: String
    let space: String
}
struct FlowSettings: Codable {
    var recipes = FlowRecipe.presets()
    var destination: URL?
    var parallel: Bool?
    var triggers: [FlowTrigger] = []
    func validate() throws {
        let ids = Set(recipes.map(\.id))
        let slots = triggers.map(\.slot).filter { $0 != 0 }
        guard ids.count == recipes.count, recipes.count <= 2000,
            Set(triggers.map(\.id)).count == triggers.count, Set(slots).count == slots.count,
            destination?.flowLocal != false,
            triggers.allSatisfy({ t in
                ids.contains(t.id) && (0...9).contains(t.slot) && [0, 15, 30, 60, 180, 720, 1440].contains(t.interval)
                    && t.folder.map(FlowTrigger.allowed) != false
            })
        else { throw FlowError("工作流或自动触发设置无效") }
        try recipes.forEach { try $0.validateBounds() }
    }
}
private let flowHotkeySignature: OSType = 0x4552_4657
private func flowKeyHandler(_ next: EventHandlerCallRef?, _ event: EventRef?, _ pointer: UnsafeMutableRawPointer?)
    -> OSStatus
{
    var key = EventHotKeyID()
    guard let event,
        GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
            MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr, key.signature == flowHotkeySignature
    else { return OSStatus(eventNotHandledErr) }
    let slot = Int(key.id)
    DispatchQueue.main.async { FlowHub.shared.fire(slot: slot) }
    return noErr
}

struct FlowActivity: Identifiable {
    let request: FlowRequest
    let gate: FlowGate
    var id: UUID { request.id }
    var paused = false
    var status: String
    var report: [String] = []
}

extension FlowRequest {
    fileprivate var exclusive: Bool {
        files.contains(where: \.hasDirectoryPath)
            || recipe.nodes.contains { $0.enabled && [.clean, .move].contains($0.op) }
    }
    fileprivate var heavy: Bool {
        recipe.nodes.contains { node in
            guard node.enabled else { return false }
            switch node.op {
            case .image, .correct, .stitch, .ocr, .pdf, .split, .pages, .compress, .raster, .extract,
                .office, .video, .frame, .gif, .audio, .archive, .unzip, .analyze:
                return true
            default: return false
            }
        }
    }
}

final class FlowHub: ObservableObject {
    static let shared = FlowHub()
    @Published var inputs: [URL] = [] { didSet { if Set(inputs) != Set(oldValue) { inspect() } } }
    @Published var settings = FlowSettings() { didSet { persist() } }
    @Published var records: [FlowRun] = []
    @Published var components: [FlowComponent] = []
    @Published var scanning = false
    @Published var queue: [FlowRequest] = []
    @Published private(set) var active: [FlowActivity] = []
    var running: FlowRequest? { active.first?.request }
    var activeCount: Int { active.count }
    var paused: Bool { active.first?.paused ?? false }
    var parallel: Bool { settings.parallel ?? true }
    private var capacity: Int {
        let system = ProcessInfo.processInfo
        return parallel && !system.isLowPowerModeEnabled
            && system.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue ? 2 : 1
    }
    @Published var status = "等待添加文件"
    @Published var output: [URL] = []
    @Published var report: [String] = []
    @Published var media = [URL: FlowMedia]()
    @Published var selected: UUID?
    @Published var quick = FlowNode(.image)
    @Published var custom = ""
    @Published var message = ""
    var onResult: ([URL]) -> Void = { _ in }
    var onEvent: (String, String) -> Void = { _, _ in }
    var onShare: ([URL]) -> Void = { _ in }
    var actorName = ""
    var isBusy: Bool { running != nil || !queue.isEmpty }
    var pinned: [String] { settings.recipes.filter(\.pinned).map(\.name) }
    var protectedURLs: [URL] { active.flatMap(\.request.files) + queue.flatMap(\.files) }
    var destination: URL { settings.destination ?? appHome.appendingPathComponent("转换结果", isDirectory: true) }
    var activeRecipe: FlowRecipe? { settings.recipes.first { $0.id == selected } }
    var last: FlowRequest?
    private var attempts = [UUID: FlowRequest]()
    private let dialogs = DispatchQueue(label: "eridu.conversion.dialogs", qos: .userInitiated)
    #if FLOW_VERIFY
        var dialogResponse: ((FlowNode, [URL], Int, NSAlert, QLPreviewView?) throws -> NSApplication.ModalResponse)?
        var observeStep: ((FlowRequest, String) -> Void)?
    #endif
    private var inspector: FlowGate?
    private let worker = DispatchQueue(label: "eridu.conversion", qos: .utility, attributes: .concurrent)
    private let metadata = DispatchQueue(label: "eridu.probe", qos: .utility)
    private var editor: NSWindow?
    private var previous = [UUID: [URL: Int64]]()
    private var lastFired = [UUID: Date]()
    private var timer: Timer?
    private var handler: EventHandlerRef?
    private var keyRefs = [EventHotKeyRef]()
    private var dirty: DispatchWorkItem?
    private var settingsURL: URL { appHome.appendingPathComponent("工作流.json") }
    private var logURL: URL { appHome.appendingPathComponent("任务历史.json") }
    private var preventOverwrite = Set<URL>()
    private var shuttingDown = false
    private var generation = UUID()
    private func retainInvalid(_ url: URL) {
        let copy = appHome.appendingPathComponent(url.flowBase + "-异常-" + UUID().uuidString + ".json")
        do {
            try FileManager.default.copyItem(at: url, to: copy)
            message = "无法读取 " + url.lastPathComponent + "，原配置已另存为 " + copy.lastPathComponent
        } catch {
            preventOverwrite.insert(url)
            message = "无法读取或备份 " + url.lastPathComponent + "。本次运行暂停写入该文件。"
        }
    }
    init() {
        if FileManager.default.fileExists(atPath: settingsURL.path) {
            do {
                guard settingsURL.flowSize <= 64 * 1024 * 1024 else { throw FlowError("工作流配置过大") }
                let loaded = try JSONDecoder().decode(FlowSettings.self, from: Data(contentsOf: settingsURL))
                try loaded.validate()
                settings = loaded
            } catch { retainInvalid(settingsURL) }
        }
        selected = settings.recipes.first?.id
        if FileManager.default.fileExists(atPath: logURL.path) {
            do {
                guard logURL.flowSize <= 64 * 1024 * 1024 else { throw FlowError("历史记录过大") }
                let history = try JSONDecoder().decode([FlowRun].self, from: Data(contentsOf: logURL))
                var seen = Set<UUID>()
                records = history.prefix(100).filter { item in
                    seen.insert(item.id).inserted && item.results.allSatisfy(\.flowLocal)
                        && abs(item.date.timeIntervalSinceReferenceDate) < 100_000_000_000
                }
            } catch { retainInvalid(logURL) }
        }
        output = records.first?.results.filter { FileManager.default.fileExists(atPath: $0.path) } ?? []
        if !settings.triggers.isEmpty { updateTriggers() }
        metadata.async { FlowTools.probe() }
    }
    private func persist() {
        dirty?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.flush() }
        dirty = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24, execute: task)
    }
    func flush() {
        do {
            try FileManager.default.createDirectory(at: appHome, withIntermediateDirectories: true)
            if !preventOverwrite.contains(settingsURL) {
                try settings.validate()
                try JSONEncoder().encode(settings).write(to: settingsURL, options: .atomic)
            }
            if !preventOverwrite.contains(logURL) {
                try JSONEncoder().encode(records).write(to: logURL, options: .atomic)
            }
        } catch { message = "保存失败 · " + error.localizedDescription }
    }
    private func inspect() {
        inspector?.cancel()
        media = [:]
        let task = FlowGate()
        let files = inputs
        inspector = task
        if !files.isEmpty {
            quick = FlowNode(FlowOp.suggest(files))
            let op = quick.op
            let target: Int = [.pdf: 0, .image: 4, .video: 3, .office: 1, .compress: 7, .archive: 6][op] ?? 6
            let presets = settings.recipes.filter { $0.category == "内置" }
            if presets.indices.contains(target) { selected = presets[target].id }
        }
        metadata.async {
            for u in files where u.flowKind == .video || u.flowKind == .audio {
                if task.cancelled { return }
                if let info = try? FlowTools.media(u, task) {
                    DispatchQueue.main.async { if !task.cancelled { self.media[u] = info } }
                }
            }
        }
    }
    func add(_ files: [URL]) {
        var seen = Set(inputs)
        inputs += files.filter { $0.flowLocal && seen.insert($0).inserted }
    }
    func choose() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = true
        if p.runModal() == .OK { add(p.urls) }
    }
    func paste() {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
            !urls.isEmpty
        {
            add(urls)
            return
        }
        guard let image = NSImage(pasteboard: pb), let data = image.tiffRepresentation,
            let bitmap = NSBitmapImageRep(data: data), let png = bitmap.representation(using: .png, properties: [:])
        else {
            message = "剪贴板中没有图片或文件"
            return
        }
        do {
            let folder = appHome.appendingPathComponent("工作流粘贴")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let imageURL = FlowNaming.fresh(folder, "截图_" + FlowNaming.date("yyyyMMdd_HHmmss"), "png")
            try png.write(to: imageURL, options: .withoutOverwriting)
            add([imageURL])
            message = "粘贴图片副本保存在 \(folder.path)"
        } catch { message = error.localizedDescription }
    }
    func chooseDestination() {
        let p = NSOpenPanel()
        p.canChooseFiles = false
        p.canChooseDirectories = true
        p.canCreateDirectories = true
        if p.runModal() == .OK { settings.destination = p.url }
    }
    func revealDestination() {
        do {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            NSWorkspace.shared.open(destination)
        } catch { message = error.localizedDescription }
    }
    func launch(_ name: String) {
        let matches = settings.recipes.filter { $0.name == name }
        guard matches.count == 1, let recipe = matches.first else {
            message = "工作流不存在或重名，请从编辑器中选择。"
            return
        }
        selected = recipe.id
        if inputs.isEmpty { choose() }
        if !inputs.isEmpty { enqueue(recipe) }
    }
    func enqueue(_ recipe: FlowRecipe, files: [URL]? = nil, automatic: Bool = false, test: Bool = false) {
        guard !shuttingDown else { return }
        let source = files ?? inputs
        guard !source.isEmpty else {
            message = "先添加文件"
            return
        }
        guard recipe.nodes.contains(where: \.enabled) else {
            message = "至少启用一个步骤"
            return
        }
        if automatic && (queue + active.map(\.request)).contains(where: { $0.recipe.id == recipe.id }) { return }
        let folder = test ? appHome.appendingPathComponent("工作流试运行") : destination
        queue.append(
            FlowRequest(
                recipe: recipe, files: source, destination: folder, actor: actorName, custom: custom, auto: automatic,
                test: test))
        next()
    }
    func setParallel(_ enabled: Bool) {
        settings.parallel = enabled
        next()
    }
    func canRetry(_ id: UUID) -> Bool { attempts[id] != nil }
    func retry() { if let item = last { retry(item.id) } }
    func retry(_ id: UUID) {
        guard !shuttingDown, var copy = attempts[id] else { return }
        copy.id = UUID()
        queue.append(copy)
        next()
    }
    func pause() { if let id = running?.id { pause(id) } }
    func pause(_ id: UUID) {
        guard let i = active.firstIndex(where: { $0.id == id }), !active[i].gate.cancelled else { return }
        active[i].paused.toggle()
        active[i].gate.pause(active[i].paused)
    }
    func cancel() { for job in active { cancel(job.id) } }
    func cancel(_ id: UUID) {
        guard let i = active.firstIndex(where: { $0.id == id }) else { return }
        active[i].gate.cancel()
        active[i].paused = false
        active[i].status = "正在取消…"
        if i == 0 { status = active[i].status }
    }
    func shutdown() {
        shuttingDown = true
        timer?.invalidate()
        inspector?.cancel()
        queue.removeAll()
        cancel()
        dirty?.cancel()
        flush()
    }
    func startPending() { next() }
    private func next() {
        // Keep FIFO ordering. Only one expensive conversion runs at a time.
        while !shuttingDown, activeCount < capacity, let item = queue.first {
            if let first = running, first.exclusive || item.exclusive || (first.heavy && item.heavy) { break }
            queue.removeFirst()
            begin(item)
        }
    }
    private func begin(_ item: FlowRequest) {
        let gate = FlowGate()
        active.append(FlowActivity(request: item, gate: gate, status: item.recipe.name))
        if activeCount == 1 {
            status = item.recipe.name
            report = []
            output = []
            message = ""
        }
        onEvent("start", item.recipe.name)
        #if FLOW_VERIFY
            let observe = observeStep
        #endif
        worker.async {
            let job = FlowJob(
                item, gate,
                notify: { kind, text in
                    #if FLOW_VERIFY
                        if kind == "step" { observe?(item, text) }
                    #endif
                    DispatchQueue.main.async {
                        guard !self.shuttingDown, let i = self.active.firstIndex(where: { $0.id == item.id }) else {
                            return
                        }
                        if kind == "step", !gate.cancelled { self.active[i].status = text }
                        if kind == "notice" { self.message = text }
                        if self.active[i].report.count < 300 { self.active[i].report.append(text) }
                        if i == 0 {
                            self.status = self.active[i].status
                            self.report = self.active[i].report
                        }
                        if kind != "log" && !gate.cancelled { self.onEvent(kind, text) }
                    }
                },
                interaction: { node, urls in
                    // Serialize even while AppKit runs a nested modal event loop.
                    while true {
                        try gate.check()
                        let answer: String? = try self.dialogs.sync {
                            try DispatchQueue.main.sync {
                                guard !self.shuttingDown, !gate.cancelled else { throw FlowError("任务已取消") }
                                if self.active.first(where: { $0.id == item.id })?.paused == true { return nil }
                                return try self.prompt(
                                    node, urls, item.recipe.name, gate: gate, initialName: item.custom)
                            }
                        }
                        if let answer { return answer }
                    }
                })
            var files = [URL]()
            var failure: String?
            do { files = try job.run() } catch {
                files = job.created
                failure = error.localizedDescription
            }
            let final = files
            let error = failure
            let saved = Set(job.created)
            let before = flowBytes(item.files.reduce(0) { $0 + $1.flowSize })
            let after = flowBytes(final.reduce(0) { $0 + $1.flowSize })
            DispatchQueue.main.async {
                guard let i = self.active.firstIndex(where: { $0.id == item.id }) else { return }
                let details = self.active[i].report
                let outcome = gate.cancelled ? "已取消" : error
                let status = outcome ?? "完成 · \(final.count) 项 · \(before) → \(after)"
                self.last = item
                self.attempts[item.id] = item
                self.records.insert(
                    FlowRun(id: item.id, title: item.recipe.name, status: status, results: final, details: details),
                    at: 0)
                if self.records.count > 100 { self.attempts.removeValue(forKey: self.records.removeLast().id) }
                self.output = final
                self.flush()
                let new = final.filter(saved.contains)
                if !self.shuttingDown && !new.isEmpty && !item.test { self.onResult(new) }
                self.active.remove(at: i)
                self.status = self.active.first?.status ?? status
                self.report = self.active.first?.report ?? details
                guard !self.shuttingDown else { return }
                self.onEvent(outcome == nil ? "success" : "fail", status)
                self.next()
            }
        }
    }
    @discardableResult
    func prompt(_ n: FlowNode, _ files: [URL], _ title: String, gate: FlowGate? = nil, initialName: String? = nil)
        throws -> String
    {
        guard !files.isEmpty else { throw FlowError("没有可预览的结果") }
        #if !FLOW_VERIFY
            NSApp.activate(ignoringOtherApps: true)
        #endif
        var index = 0
        repeat {
            let dialog = NSAlert()
            dialog.messageText = title + " · " + n.op.rawValue
            var info = n.text
            let first = files[index]
            var field: NSTextField?
            var preview: QLPreviewView?
            if n.op == .preview {
                info += "\n\(index+1)/\(files.count) · \(first.lastPathComponent) · \(flowBytes(first.flowSize))"
                preview = QLPreviewView(frame: NSRect(x: 0, y: 0, width: 530, height: 385), style: .normal)
                preview?.shouldCloseWithWindow = false
                preview?.autostarts = false
                dialog.accessoryView = preview
            } else if n.op == .prompt {
                field = NSTextField(string: initialName ?? custom)
                field?.frame.size = NSSize(width: 320, height: 26)
                dialog.accessoryView = field
            } else if n.op == .clean {
                info += "只把本次生成且未经修改的中间副本移入废纸篓。最终结果和原文件保留。"
            } else if n.op == .share {
                info += "在系统面板中选择收件人并确认。取消或未确认发送时保留文件。"
            }
            if n.op == .clean {
                let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 480, height: 150))
                scroll.hasVerticalScroller = true
                let text = NSTextView(frame: scroll.bounds)
                text.isEditable = false
                text.textContainer?.widthTracksTextView = true
                text.string = files.map(\.path).joined(separator: "\n")
                scroll.documentView = text
                dialog.accessoryView = scroll
                info += "\n共 \(files.count) 项"
            } else if n.op != .preview {
                info += "\n共 \(files.count) 项\n" + files.prefix(6).map(\.lastPathComponent).joined(separator: "\n")
                if files.count > 6 { info += "\n…" }
            }
            dialog.informativeText = info.trimmingCharacters(in: .whitespacesAndNewlines)
            dialog.addButton(withTitle: n.op == .clean ? "保留" : n.op == .share ? "打开分享菜单" : "继续")
            dialog.addButton(withTitle: n.op == .clean ? "移入废纸篓" : n.op == .share ? "暂不分享" : "停止任务")
            if n.op == .preview && files.count > 1 {
                dialog.addButton(withTitle: "下一项")
                dialog.addButton(withTitle: "上一项")
            }
            if let preview {
                // Quick Look must be attached before loading or explicitly closing the view.
                dialog.layout()
                guard preview.window != nil else { throw FlowError("无法建立快速查看窗口") }
                preview.previewItem = first as NSURL
            }
            defer { preview?.close() }
            #if FLOW_VERIFY
                guard let respond = dialogResponse else { throw FlowError("缺少测试交互") }
                let response = try respond(n, files, index, dialog, preview)
            #else
                let response = dialog.runModal()
            #endif
            guard !shuttingDown, gate?.cancelled != true else { throw FlowError("任务已取消") }
            if n.op == .clean { return response == .alertSecondButtonReturn ? "clean" : "" }
            if n.op == .share {
                if response == .alertFirstButtonReturn {
                    #if !FLOW_VERIFY
                        if NSApp.keyWindow == nil { openEditor() }
                    #endif
                    onShare(files)
                }
                return ""
            }
            if response == .alertFirstButtonReturn { return field?.stringValue ?? "" }
            if response == .alertSecondButtonReturn { throw FlowError("用户停止，已保留生成结果") }
            index = (index + (response == .alertThirdButtonReturn ? 1 : files.count - 1)) % files.count
        } while true
    }
    func preview(_ url: URL) { _ = try? prompt(FlowNode(.preview), [url], "快速查看") }
    func openEditor() {
        if editor == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 910, height: 780),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.title = "工作流编辑器 · 新艾利都值班室"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: FlowPage(section: 1).padding(20))
            window.minSize = NSSize(width: 690, height: 540)
            window.center()
            editor = window
        }
        NSApp.activate(ignoringOtherApps: true)
        editor?.makeKeyAndOrderFront(nil)
    }
    func saveRecipe(_ recipe: FlowRecipe) {
        guard settings.recipes.count < 2000 else {
            message = "已达到工作流数量上限"
            return
        }
        var new = recipe.clone()
        let stem = String(new.name.prefix(490))
        var suffix = 1
        while settings.recipes.contains(where: { $0.name == new.name }) {
            new.name = stem + " 副本" + (suffix == 1 ? "" : " \(suffix)")
            suffix += 1
        }
        settings.recipes.append(new)
        selected = new.id
    }
    func remove(_ recipe: FlowRecipe) {
        let panel = NSAlert()
        panel.messageText = "移除“\(recipe.name)”？"
        panel.informativeText = "只移除步骤与触发设置，保留已处理的文件。"
        panel.addButton(withTitle: "保留")
        panel.addButton(withTitle: "移除")
        guard panel.runModal() == .alertSecondButtonReturn else { return }
        settings.triggers.removeAll { $0.id == recipe.id }
        settings.recipes.removeAll { $0.id == recipe.id }
        selected = settings.recipes.first?.id
        updateTriggers()
    }
    func importRecipe() {
        let open = NSOpenPanel()
        open.allowedContentTypes = [.json]
        guard open.runModal() == .OK, let file = open.url else { return }
        do {
            guard file.flowSize < 2_000_000 else { throw FlowError("配置体积过大") }
            let item = try JSONDecoder().decode(FlowRecipe.self, from: Data(contentsOf: file))
            try item.validateBounds()
            saveRecipe(item)
            message = "已导入，自动触发未开启。请核对步骤和参数后再执行。"
        } catch { message = error.localizedDescription }
    }
    func export(_ item: FlowRecipe) {
        let save = NSSavePanel()
        save.allowedContentTypes = [.json]
        save.nameFieldStringValue = FlowNaming.safe(item.name) + ".json"
        guard save.runModal() == .OK, let path = save.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(item).write(to: path, options: .withoutOverwriting)
        } catch { message = error.localizedDescription }
    }
    func scan() {
        guard !scanning else { return }
        scanning = true
        metadata.async {
            FlowTools.probe()
            let gate = FlowGate()
            var rows = [FlowComponent]()
            func component(_ name: String, _ path: String?, _ args: [String], _ detail: String, _ link: String) {
                var version = "未安装"
                var space = ""
                if let path {
                    do {
                        if name == "LibreOffice" { try FlowTools.verifyOffice(path, gate) }
                        version = String(try gate.run(path, args, timeout: 20).split(separator: "\n").first ?? "已安装")
                        var url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
                        if name == "LibreOffice" {
                            url = url.deletingLastPathComponent().deletingLastPathComponent()
                                .deletingLastPathComponent()
                        }
                        if let kb = try? gate.run("/usr/bin/du", ["-sk", url.path]).split(separator: "\t").first
                            .flatMap({ Int64($0) })
                        {
                            space = flowBytes(kb * 1024)
                        }
                    } catch { version = "检测失败 · " + error.localizedDescription }
                }
                rows.append(
                    FlowComponent(
                        id: name, version: version, formats: detail, path: path ?? "", link: link, space: space))
            }
            component(
                "LibreOffice", FlowTools.office, ["--version"],
                "Word、PowerPoint、Excel → PDF · Markdown、TXT、HTML 与 Word", "https://www.libreoffice.org/download/")
            component(
                "FFmpeg", FlowTools.ffmpeg, ["-version"],
                (FlowTools.videoFormats + FlowTools.audioFormats + ["gif", "png"]).joined(separator: " · "),
                "https://ffmpeg.org/download.html")
            component("ffprobe", FlowTools.ffprobe, ["-version"], "时长、尺寸、帧率及码率", "https://ffmpeg.org/download.html")
            component(
                "cwebp", FlowTools.cwebp, ["-version"], "WebP 编码", "https://developers.google.com/speed/webp/download")
            component("bsdtar", "/usr/bin/tar", ["--version"], "ZIP 归档与解压", "")
            let all = rows
            DispatchQueue.main.async {
                self.components = all
                self.scanning = false
            }
        }
    }
}

extension FlowHub {
    func trigger(_ id: UUID) -> FlowTrigger { settings.triggers.first(where: { $0.id == id }) ?? FlowTrigger(id: id) }
    func update(_ trigger: FlowTrigger) {
        guard
            !settings.triggers.contains(where: { $0.id != trigger.id && trigger.slot != 0 && $0.slot == trigger.slot })
        else {
            message = "此快捷键已绑定其他工作流。"
            return
        }
        settings.triggers.removeAll { $0.id == trigger.id }
        if trigger.folder != nil || trigger.slot != 0 { settings.triggers.append(trigger) }
        updateTriggers()
    }
    func pickFolder(_ id: UUID) {
        let open = NSOpenPanel()
        open.canChooseFiles = false
        open.canChooseDirectories = true
        open.message = "仅查看所选文件夹第一层的普通文件。新增模式从下一次变更开始，定时模式会重复处理已有文件。"
        guard open.runModal() == .OK, let url = open.url?.resolvingSymlinksInPath() else { return }
        guard FlowTrigger.allowed(url) else {
            message = "请选择专门的收件目录"
            return
        }
        var rule = trigger(id)
        rule.folder = url
        update(rule)
    }
    func fire(slot: Int) {
        guard let rule = settings.triggers.first(where: { $0.slot == slot }),
            let recipe = settings.recipes.first(where: { $0.id == rule.id })
        else { return }
        if inputs.isEmpty {
            openEditor()
            choose()
        }
        if !inputs.isEmpty { enqueue(recipe) }
    }
    private func updateTriggers() {
        for key in keyRefs { UnregisterEventHotKey(key) }
        generation = UUID()
        keyRefs.removeAll()
        timer?.invalidate()
        timer = nil
        previous = [:]
        lastFired = [:]
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), flowKeyHandler, 1, &type, nil, &handler)
        }
        let keys = [
            kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
        ]
        for rule in settings.triggers where (1...9).contains(rule.slot) {
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                UInt32(keys[rule.slot - 1]), UInt32(controlKey | optionKey | shiftKey),
                EventHotKeyID(signature: flowHotkeySignature, id: UInt32(rule.slot)), GetApplicationEventTarget(), 0,
                &ref)
            if status == noErr, let ref { keyRefs.append(ref) } else { message = "⌃⌥⇧\(rule.slot) 注册失败，可能已被使用。" }
        }
        guard settings.triggers.contains(where: { $0.folder != nil }) else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.tick() }
        timer?.tolerance = 4
        tick()
    }
    private func tick() {
        guard !shuttingDown else { return }
        let token = generation
        for trigger in settings.triggers {
            guard let folder = trigger.folder,
                let recipe = settings.recipes.first(where: { $0.id == trigger.id }),
                !(queue + active.map(\.request)).contains(where: { $0.recipe.id == recipe.id })
            else { continue }
            let old = previous[trigger.id]
            let now = Date()
            let elapsed = now.timeIntervalSince(lastFired[trigger.id] ?? now)
            if old != nil && trigger.interval > 0 && elapsed < Double(trigger.interval) * 60 { continue }
            metadata.async {
                guard FlowTrigger.allowed(folder) else { return }
                let keys: Set<URLResourceKey> = [
                    .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey,
                ]
                guard
                    let files = try? FileManager.default.contentsOfDirectory(
                        at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
                else { return }
                var snap = [URL: Int64]()
                for url in files {
                    guard let r = try? url.resourceValues(forKeys: keys), r.isRegularFile == true,
                        r.isSymbolicLink == false,
                        let modified = r.contentModificationDate, now.timeIntervalSince(modified) > 5
                    else { continue }
                    snap[url] = Int64(r.fileSize ?? 0) ^ Int64(modified.timeIntervalSince1970)
                }
                let snapshot = snap
                DispatchQueue.main.async {
                    guard self.generation == token, !self.shuttingDown,
                        let rule = self.settings.triggers.first(where: { $0.id == trigger.id }),
                        self.settings.recipes.first(where: { $0.id == trigger.id }) == recipe,
                        rule.folder == folder, rule.interval == trigger.interval
                    else { return }
                    self.previous[rule.id] = snapshot
                    self.lastFired[rule.id] = now
                    guard let old else { return }
                    let urls = snapshot.keys.filter { rule.interval > 0 || old[$0] != snapshot[$0] }.sorted {
                        $0.path < $1.path
                    }
                    if !urls.isEmpty { self.enqueue(recipe, files: urls, automatic: true) }
                }
            }
        }
    }
}

extension FlowHub {
    func restore(recipes: [FlowRecipe], records: [FlowRun]) throws {
        guard !isBusy else { throw FlowError("有转换任务运行，请稍后再恢复") }
        guard Set(recipes.map(\.id)).count == recipes.count,
            recipes.allSatisfy({
                $0.version == 1 && $0.nodes.count <= 200 && Set($0.nodes.map(\.id)).count == $0.nodes.count
            })
        else { throw FlowError("工作流版本或步骤编号无效") }
        let restored = FlowSettings(recipes: recipes)
        try restored.validate()
        settings = restored
        updateTriggers()
        attempts.removeAll()
        last = nil
        self.records = Array(records.prefix(100))
        output = []
        selected = recipes.first?.id
        flush()
    }
}
