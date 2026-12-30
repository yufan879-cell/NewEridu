import AppKit
import ApplicationServices
import SwiftUI

struct StationDownloadCandidate {
    let title: String
    let enabled: Bool
    let pressable: Bool
}

/// Only a button belonging to the actual attachment card is eligible.
/// Never guess the nearest button, open a link, or synthesize a mouse click.
enum StationDownloadRule {
    static func choose(name: String, fileMatches: Bool, imageAtOrigin: Bool, imageCount: Int,
                       buttons: [StationDownloadCandidate]) -> Int? {
        guard !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else { return nil }
        let images = ["jpg", "jpeg", "png", "heic", "heif", "gif", "tif", "tiff", "webp", "bmp"]
        let image = images.contains((name as NSString).pathExtension.lowercased())
        guard fileMatches || (image && imageAtOrigin && imageCount == 1) else { return nil }
        let labels = ["下载", "下载文件", "下载原图", "下载图片", "download", "download file", "download original"]
        let hits = buttons.indices.filter {
            labels.contains(buttons[$0].title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }
        guard hits.count == 1, let index = hits.first,
              buttons[index].enabled, buttons[index].pressable else { return nil }
        return index
    }
}

final class StationDownloadPermit {
    let start: TimeInterval
    let pid: pid_t
    private var used = false
    init(start: TimeInterval, pid: pid_t) { self.start = start; self.pid = pid }
    func claim(now: TimeInterval, pid: pid_t, trusted: Bool, current: Bool, sameElement: Bool) -> Bool {
        guard !used, trusted, current, sameElement, pid > 0, self.pid == pid,
              now >= start, now - start <= 15 else { return false }
        used = true
        return true
    }
}

// Keep only coarse result codes for the last drag. No names, paths, AX
// labels, mouse coordinates or message contents enter the diagnostic.
enum StationTrigger {
    enum Source: String {
        case absent, blocked, empty, partial, ready, invalid
        static func inspect(_ file: URL) -> Source {
            guard StationDrop.local(file), !file.hasDirectoryPath, file.fragment == nil, file.query == nil else { return .invalid }
            let opened = file.startAccessingSecurityScopedResource()
            defer { if opened { file.stopAccessingSecurityScopedResource() } }
            var info = stat()
            guard lstat(file.path, &info) == 0 else {
                return errno == EACCES || errno == EPERM ? .blocked : (errno == ENOENT ? .absent : .invalid)
            }
            guard info.st_mode & S_IFMT == S_IFREG else { return .invalid }
            if info.st_size == 0 { return .empty }
            guard StationDrop.canReadRegularFile(file) else { return .blocked }
            return Station.StationImport.completeImageIfNeeded(file) ? .ready : .partial
        }
    }
    enum Result: String {
        case disabled, permission, noMonitor, noOrigin, expired, multiple, conflict, pending
        case noAX, noButton, changed, attempted, failed, blocked, receiving, cancelled, available
        var message: String {
            switch self {
            case .disabled: return "代点已关闭。要让中转站尝试点下载，请先开启右侧开关。"
            case .permission: return "代点未执行。请点「去授权」，在辅助功能中允许值班室。"
            case .noMonitor: return "系统未提供拖动事件，请检查辅助功能权限。"
            case .noOrigin: return "没捕捉到拖动起点。请先点一下微信窗口，再拖动附件。"
            case .expired: return "拖动起点已失效，请重新拖入单个附件。"
            case .multiple: return "一次拖入多个附件时不会代点下载。"
            case .conflict: return "未能确认唯一的微信附件地址，未代点下载。"
            case .pending: return "正在核对这条微信消息的下载按钮…"
            case .noAX: return "微信没有提供可识别的附件控件，未能代点。"
            case .noButton: return "这条消息里找不到可确认的下载按钮，未能代点。"
            case .changed: return "拖动后微信卡片已变化，未代点下载。"
            case .attempted: return "已向微信的「下载」按钮发送操作，正在等文件。"
            case .failed: return "微信未确认下载操作。为避免重复，不再代点。"
            case .blocked: return "系统拒绝读取微信文件，请选取原件或连接文件夹。"
            case .receiving: return "已读到附件数据，正在检查文件是否完整。"
            case .cancelled: return "已切换窗口或开始其他操作，本次代点已取消。"
            case .available: return ""
            }
        }
    }

    static func reason(enabled: Bool, trusted: Bool, tracking: Bool, count: Int, confirmed: Bool,
                       captured: Bool, stale: Bool) -> Result {
        guard count == 1 else { return .multiple }
        guard confirmed else { return .conflict }
        guard enabled else { return .disabled }
        guard trusted else { return .permission }
        guard !stale else { return .expired }
        guard captured else { return tracking ? .noOrigin : .noMonitor }
        return .pending
    }

    // A URL promised by the sender may still be a placeholder. Ignore
    // hidden metadata. A real download in progress must not be restarted.
    static func beforePress(source: Source, stage: StationDrop?) -> Result? {
        switch source {
        case .ready: return .available
        case .invalid: return .conflict
        case .partial: return .receiving
        case .blocked, .empty, .absent: break
        }
        if let stage {
            guard stage.owns(stage.folder), StationTrashTarget.direct(stage.folder),
                  let files = try? FileManager.default.contentsOfDirectory(at: stage.folder, includingPropertiesForKeys: nil,
                                                                           options: .skipsHiddenFiles)
            else { return .changed }
            for file in files where stage.receipt(file) != nil { return .receiving }
        }
        return nil
    }

    /// Only native file flavors count. A second conflicting file address
    /// invalidates the whole match, including a previously resolved hint.
    static func unique(_ origins: [URL], home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        guard let first = origins.first, !first.lastPathComponent.hasPrefix("."),
              !first.lastPathComponent.contains("/"), !first.pathComponents.contains(".."),
              origins.allSatisfy({ Station.StationImport.weChatContainer($0, home: home) && $0.path == first.path })
        else { return nil }
        return first
    }

    static func source(_ board: NSPasteboard, hints: [Int: URL], native: URL? = nil) -> URL? {
        let items = board.pasteboardItems ?? []
        guard items.count <= 1 else { return nil }
        var urls = hints[0].map { [$0] } ?? []
        // Prefer the native URL carrying the drag grant, while still rejecting
        // any conflict with the string representations on the same board.
        if let native { urls.insert(native, at: 0) }
        if let item = items.first {
            for kind in [NSPasteboard.PasteboardType.fileURL, .URL] where item.types.contains(kind) {
                guard let text = item.string(forType: kind), text.lowercased().hasPrefix("file:"),
                      let url = URL(string: text) else { continue }
                urls.append(url)
            }
        }
        let legacy = NSPasteboard.PasteboardType("NSFilenamesPboardType")
        if board.types?.contains(legacy) == true, let paths = board.propertyList(forType: legacy) as? [String] {
            guard paths.count == 1, let path = paths.first, let file = StationDrop.path(path) else { return nil }
            urls.append(file)
        }
        return unique(urls)
    }

    static func fresh(start: TimeInterval, up: TimeInterval?, now: TimeInterval) -> Bool {
        guard now >= start, now - start <= 15 else { return false }
        return up.map { $0 >= start && now >= $0 && now - $0 <= 0.65 } ?? true
    }
}

final class StationWeChatAssist: ObservableObject {
    static let shared = StationWeChatAssist()
    @Published private(set) var enabled = false
    @Published private(set) var trusted = false
    @Published private(set) var note = ""
    private let preference = "Station.WeChatDownloadButton.v1"
    private var monitor: Any?
    private var activation: NSObjectProtocol?
    private var currentID = UUID()
    private var origin: Gesture?
    private let worker = DispatchQueue(label: "local.eridu.attachment-button", qos: .userInitiated)
    private var live: Bool {
        #if STATION_VERIFY
        return false
        #else
        return !isAudit
        #endif
    }

    final class Gesture {
        let id: UUID
        let point: CGPoint
        let permit: StationDownloadPermit
        let app: NSRunningApplication
        var up: TimeInterval?
        var exactOnly = false
        init(id: UUID, point: CGPoint, start: TimeInterval, app: NSRunningApplication) {
            self.id = id
            self.point = point
            self.app = app
            permit = StationDownloadPermit(start: start, pid: app.processIdentifier)
        }
    }

    private init() {
        guard live else { return }
        enabled = UserDefaults.standard.bool(forKey: preference)
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.update() }
        update()
    }

    private static func isWeChat(_ app: NSRunningApplication?) -> Bool {
        guard let app, !app.isTerminated, let id = app.bundleIdentifier?.lowercased() else { return false }
        return ["com.tencent.xinwechat", "com.tencent.wechat"].contains(id)
    }

    func setEnabled(_ value: Bool) {
        guard live else { return }
        ticket = UUID()
        enabled = value
        note = ""
        UserDefaults.standard.set(value, forKey: preference)
        update()
        if value && !trusted { requestPermission() }
    }

    func requestPermission() {
        guard live && enabled else { return }
        if !AXIsProcessTrusted() {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
        update()
    }

    // Observe only while opted in and WeChat is active. The first drag
    // event can rescue a missed down on activation, but requires exact file
    // identity and can never be used to infer identity from an image.
    private func update() {
        guard live else { return }
        let allow = enabled && AXIsProcessTrusted()
        if trusted != allow { trusted = allow }
        let app = NSWorkspace.shared.frontmostApplication
        guard trusted, Self.isWeChat(app) else {
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            if !trusted || app?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                origin = nil
                currentID = UUID()
            }
            return
        }
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            guard let self, self.enabled, self.trusted,
                  let active = NSWorkspace.shared.frontmostApplication, Self.isWeChat(active) else { return }
            if event.type == .leftMouseUp {
                self.origin?.up = event.timestamp
                return
            }
            let dragged = event.type == .leftMouseDragged
            if dragged, let prior = self.origin, prior.up == nil { return }
            let id = UUID()
            self.currentID = id
            self.origin = nil
            guard let point = event.cgEvent?.location else { return }
            let touch = Gesture(id: id, point: point, start: event.timestamp, app: active)
            touch.exactOnly = dragged
            self.origin = touch
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
                if self?.currentID == id { self?.origin = nil }
            }
        }
    }

    #if STATION_VERIFY
    func verificationStatus(_ outcome: StationTrigger.Result?) {
        enabled = outcome != nil
        trusted = enabled && outcome != .permission
        note = outcome?.message ?? ""
    }
    #endif

    private var stale = false
    private var ticket = UUID()
    func capture(_ sender: NSDraggingInfo?) -> Gesture? {
        guard live else { return nil }
        note = ""
        ticket = UUID()
        stale = false
        update()
        let touch = origin
        origin = nil
        currentID = UUID()
        guard let sender, sender.draggingSource == nil, trusted, enabled,
              let touch, Self.isWeChat(touch.app) else { return nil }
        guard StationTrigger.fresh(start: touch.permit.start, up: touch.up, now: ProcessInfo.processInfo.systemUptime)
        else { stale = true; return nil }
        currentID = touch.id
        return touch
    }

    // Compact, overwritten in place. Useful after a real gesture where AX
    // failed: logging the last state requires neither chat data nor a trace
    // of other applications' input.
    private func report(_ outcome: StationTrigger.Result, route: String, source: StationTrigger.Source?) {
        guard live else { return }
        note = outcome == .noAX && source == .blocked
            ? "微信未提供可确认的下载控件，临时文件也暂时不可读。"
            : outcome.message
        let code = [route, source?.rawValue ?? "unknown", outcome.rawValue].joined(separator: "/")
        UserDefaults.standard.set(code, forKey: "Station.WeChatDropResult.v187")
    }

    // A successful synchronous import bypasses schedule(). Retire the last
    // failure code when we have actually inserted the new station copy.
    func receivedAddress() {
        report(.available, route: "address", source: .ready)
    }

    private final class Probe {
        let gesture: Gesture
        let file: URL
        let stage: StationDrop?
        let route: String
        let ticket: UUID
        let waiting: (URL) -> Bool
        let app: AXUIElement
        // Only accessed from the serial AX worker.
        var anchor: AXUIElement?
        var exactOnly: Bool
        init(_ gesture: Gesture, file: URL, stage: StationDrop?, route: String, ticket: UUID, waiting: @escaping (URL) -> Bool) {
            self.gesture = gesture
            self.file = file
            self.stage = stage
            self.route = route
            self.ticket = ticket
            self.waiting = waiting
            exactOnly = gesture.exactOnly
            app = AXUIElementCreateApplication(gesture.permit.pid)
            AXUIElementSetMessagingTimeout(app, 0.15)
        }
    }

    func schedule(_ gesture: Gesture?, file: URL?, count: Int, route: String, stage: StationDrop?,
                  waiting: @escaping (URL) -> Bool) {
        guard live else { return }
        let state = file.map(StationTrigger.Source.inspect)
        let reason = StationTrigger.reason(enabled: enabled, trusted: trusted, tracking: monitor != nil,
                                           count: count, confirmed: file != nil, captured: gesture != nil, stale: stale)
        guard reason == .pending, let gesture, let file, currentID == gesture.id, waiting(file) else {
            report(reason, route: route, source: state)
            return
        }
        report(.pending, route: route, source: state)
        let probe = Probe(gesture, file: file, stage: stage, route: route, ticket: ticket, waiting: waiting)
        worker.async { [weak self] in
            probe.anchor = Self.hit(probe.app, at: gesture.point)
            if probe.anchor == nil { probe.exactOnly = true }
            DispatchQueue.main.async { self?.inspect(probe, pass: 0) }
        }
    }

    private func current(_ probe: Probe) -> Bool {
        guard ticket == probe.ticket else { return false }
        guard probe.waiting(probe.file) else {
            note = ""
            return false
        }
        guard enabled, AXIsProcessTrusted() else {
            update()
            report(enabled ? .permission : .disabled, route: probe.route, source: nil)
            return false
        }
        guard currentID == probe.gesture.id, Self.isWeChat(probe.gesture.app),
              ProcessInfo.processInfo.systemUptime - probe.gesture.permit.start <= 15 else {
            report(.cancelled, route: probe.route, source: nil)
            return false
        }
        return true
    }

    private func inspect(_ probe: Probe, pass: Int) {
        let delays = [0.55, 0.85, 1.35]
        guard current(probe), delays.indices.contains(pass) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delays[pass]) { [weak self] in
            guard let self, self.current(probe) else { return }
            self.worker.async {
                let (result, button, state) = Self.checkTarget(probe)
                DispatchQueue.main.async {
                    guard self.current(probe) else { return }
                    guard let button else {
                        if [.noAX, .noButton, .changed].contains(result), pass + 1 < delays.count {
                            self.inspect(probe, pass: pass + 1)
                        } else {
                            self.report(state == .blocked && result == .noButton ? .blocked : result,
                                        route: probe.route, source: state)
                        }
                        return
                    }
                    let gesture = probe.gesture
                    guard gesture.permit.claim(now: ProcessInfo.processInfo.systemUptime,
                                               pid: gesture.app.processIdentifier, trusted: AXIsProcessTrusted(),
                                               current: self.currentID == gesture.id, sameElement: true) else {
                        self.report(.expired, route: probe.route, source: state)
                        return
                    }
                    // This is the only action. Even an AX timeout can mean
                    // the button was pressed, so never retry this call.
                    let sent = AXUIElementPerformAction(button, kAXPressAction as CFString)
                    self.report(sent == .success ? .attempted : .failed, route: probe.route, source: state)
                }
            }
        }
    }

    private static func checkTarget(_ probe: Probe) -> (StationTrigger.Result, AXUIElement?, StationTrigger.Source) {
        let state = StationTrigger.Source.inspect(probe.file)
        if let skip = StationTrigger.beforePress(source: state, stage: probe.stage) { return (skip, nil, state) }
        let point = probe.gesture.point
        guard let hit = hit(probe.app, at: point) else { return (.noAX, nil, state) }
        if [kAXApplicationRole, kAXWindowRole, kAXUnknownRole].contains(role(hit)),
           attribute(hit, kAXSubroleAttribute) as? String != kAXDialogSubrole {
            return (.noAX, nil, state)
        }
        if let anchor = probe.anchor, !CFEqual(anchor, hit) { probe.exactOnly = true }
        if probe.anchor == nil { probe.anchor = hit }
        guard let button = downloadButton(hit, app: probe.app, file: probe.file, exactOnly: probe.exactOnly)
        else { return (.noButton, nil, state) }
        guard let final = Self.hit(probe.app, at: point), CFEqual(hit, final),
              let checked = downloadButton(final, app: probe.app, file: probe.file, exactOnly: probe.exactOnly),
              CFEqual(button, checked) else { return (.changed, nil, state) }
        let last = StationTrigger.Source.inspect(probe.file)
        if let skip = StationTrigger.beforePress(source: last, stage: probe.stage) { return (skip, nil, last) }
        return (.pending, checked, last)
    }

    static func usableHit(role: String, subrole: String?) -> Bool {
        guard !role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              role != kAXApplicationRole, role != kAXUnknownRole else { return false }
        return role != kAXWindowRole || subrole == kAXDialogSubrole
    }

    private static func hit(_ app: AXUIElement, at point: CGPoint) -> AXUIElement? {
        var expected: pid_t = 0
        guard AXUIElementGetPid(app, &expected) == .success, expected > 0 else { return nil }
        // Some app-level hit tests return only the window. Retry that exact
        // point once, rejecting overlays before reading any AX attributes.
        for attempt in 0...1 {
            let root = attempt == 0 ? app : AXUIElementCreateSystemWide()
            var element: AXUIElement?
            guard AXUIElementCopyElementAtPosition(root, Float(point.x), Float(point.y), &element) == .success,
                  let element else { continue }
            var owner: pid_t = 0
            guard AXUIElementGetPid(element, &owner) == .success, owner == expected else { return nil }
            AXUIElementSetMessagingTimeout(element, 0.12)
            let kind = role(element)
            let subrole = kind == kAXWindowRole ? attribute(element, kAXSubroleAttribute) as? String : nil
            if usableHit(role: kind, subrole: subrole) { return element }
        }
        return nil
    }
    private static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }
    private static func element(_ node: AXUIElement, _ key: String) -> AXUIElement? {
        guard let value = attribute(node, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
    private static func role(_ node: AXUIElement) -> String {
        attribute(node, kAXRoleAttribute) as? String ?? ""
    }
    private static func small(_ node: AXUIElement) -> Bool {
        guard let value = attribute(node, kAXSizeAttribute), CFGetTypeID(value) == AXValueGetTypeID() else { return false }
        var size = CGSize.zero
        return AXValueGetValue(value as! AXValue, .cgSize, &size)
            && size.width > 0 && size.width <= 1100 && size.height > 0 && size.height <= 540
    }

    // Transient, bounded metadata for one attachment. A single button may
    // expose its filename as AXTitle and its action only as AXHelp.
    struct CardPart {
        let role: String
        var labels: [String] = []
        var filenames: [String] = []
        var locations: [String] = []
        var atOrigin = false
        var enabled = false
        var pressable = false
    }

    private static func sameLocation(_ value: String, file: URL) -> Bool {
        let address: URL
        if value.hasPrefix("/") {
            address = URL(fileURLWithPath: value, isDirectory: false)
        } else {
            guard value.lowercased().hasPrefix("file:"), let url = URL(string: value) else { return false }
            address = url
        }
        return StationDrop.local(address) && address.query == nil && address.fragment == nil
            && !address.hasDirectoryPath && StationTrashTarget.native(address.path) == StationTrashTarget.native(file.path)
    }

    /// Return the index of a single control, never the index of a text field.
    /// Multiple labels on the same control count once. A conflicting action
    /// makes it ineligible even when its tooltip says "Download".
    static func cardSelection(_ parts: [CardPart], file: URL, exactOnly: Bool) -> Int? {
        guard StationDrop.local(file), !file.hasDirectoryPath, file.query == nil, file.fragment == nil,
              !parts.isEmpty, parts.count <= 24 else { return nil }
        let name = file.lastPathComponent
        var matched = false, imageHit = false, images = 0
        var controls = [StationDownloadCandidate](), owners = [Int]()
        let neutral = ["按钮", "图片", "图像", "文件", "附件", "button", "image", "file", "attachment", "↓", "⬇"]
        for (index, part) in parts.enumerated() {
            // A distinct explicit path is stronger evidence than an equal basename.
            for location in part.locations {
                guard sameLocation(location, file: file) else { return nil }
                matched = true
            }
            for filename in part.filenames {
                guard filename == name || sameLocation(filename, file: file) else { return nil }
                matched = true
            }
            if part.labels.contains(name) { matched = true }
            if part.role == kAXImageRole {
                images += 1
                imageHit = imageHit || part.atOrigin
            }
            guard part.role == kAXButtonRole else { continue }
            var action: String?
            var conflicting = false
            for label in part.labels {
                let title = label.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty, label != name, !neutral.contains(title.lowercased()) else { continue }
                let candidate = StationDownloadCandidate(title: title, enabled: true, pressable: true)
                if StationDownloadRule.choose(name: name, fileMatches: true, imageAtOrigin: false,
                                              imageCount: 0, buttons: [candidate]) != nil {
                    action = title
                } else { conflicting = true }
            }
            guard let action else { continue }
            controls.append(.init(title: action, enabled: part.enabled, pressable: part.pressable && !conflicting))
            owners.append(index)
        }
        guard let index = StationDownloadRule.choose(name: name, fileMatches: matched,
              imageAtOrigin: !exactOnly && imageHit, imageCount: images, buttons: controls) else { return nil }
        return owners[index]
    }

    private static func cardPart(_ node: AXUIElement, kind: String, hit: AXUIElement) -> CardPart {
        func text(_ key: String) -> String? {
            guard let value = attribute(node, key) else { return nil }
            if let url = value as? URL { return url.absoluteString }
            if let rich = value as? NSAttributedString { return rich.string }
            return value as? String
        }
        var part = CardPart(role: kind)
        var keys = [kAXTitleAttribute, kAXDescriptionAttribute]
        if kind == kAXStaticTextRole || kind == kAXButtonRole { keys.append(kAXValueAttribute) }
        if kind == kAXButtonRole {
            keys.append(kAXHelpAttribute)
            var actions: CFArray?
            part.pressable = AXUIElementCopyActionNames(node, &actions) == .success
                && (actions as? [String])?.contains(kAXPressAction) == true
            part.enabled = attribute(node, kAXEnabledAttribute) as? Bool == true
        }
        part.labels = keys.compactMap(text)
        part.filenames = [kAXFilenameAttribute, kAXDocumentAttribute].compactMap(text).filter { !$0.isEmpty }
        part.locations = [kAXURLAttribute].compactMap(text).filter { !$0.isEmpty }
        part.atOrigin = CFEqual(node, hit)
        return part
    }

    static func downloadButton(_ hit: AXUIElement, app: AXUIElement, file: URL,
                               exactOnly: Bool = false) -> AXUIElement? {
        let limit = ProcessInfo.processInfo.systemUptime + 1.5
        guard let focused = element(app, kAXFocusedWindowAttribute),
              CFEqual(hit, focused) || element(hit, kAXWindowAttribute).map({ CFEqual($0, focused) }) == true
        else { return nil }
        let containers = [kAXGroupRole, kAXRowRole, kAXCellRole]
        let leaves = [kAXImageRole, kAXStaticTextRole, kAXButtonRole]
        var card = hit
        // Only examine a small ancestor of the hit. Never descend through a
        // window, table, list, text input, web area, or another message row.
        for _ in 0..<5 {
            guard ProcessInfo.processInfo.systemUptime < limit else { return nil }
            AXUIElementSetMessagingTimeout(card, 0.12)
            let kind = role(card)
            let dialog = kind == kAXSheetRole || (kind == kAXWindowRole
                && (attribute(card, kAXSubroleAttribute) as? String) == kAXDialogSubrole)
            if containers.contains(kind) || dialog {
                guard small(card) else { return nil }
                var nodes = [card], parts = [CardPart]()
                while parts.count < nodes.count {
                    guard ProcessInfo.processInfo.systemUptime < limit else { return nil }
                    let node = nodes[parts.count]
                    AXUIElementSetMessagingTimeout(node, 0.12)
                    let type = role(node)
                    guard !type.isEmpty else { return nil }
                    let root = parts.isEmpty
                    if !root && type == kAXRowRole { return nil }
                    if containers.contains(type) || (root && dialog) {
                        var count = 0
                        guard AXUIElementGetAttributeValueCount(node, kAXChildrenAttribute as CFString, &count) == .success,
                              count >= 0, count <= 24 - nodes.count else { return nil }
                        if count > 0 {
                            var raw: CFArray?
                            guard AXUIElementCopyAttributeValues(node, kAXChildrenAttribute as CFString, 0, count, &raw) == .success,
                                  let children = raw as? [AXUIElement], children.count == count else { return nil }
                            for child in children where !nodes.contains(where: { CFEqual($0, child) }) {
                                nodes.append(child)
                            }
                        }
                    } else if !leaves.contains(type) {
                        // Do not read private attributes of unrelated controls.
                        parts.append(CardPart(role: type))
                        continue
                    }
                    parts.append(cardPart(node, kind: type, hit: hit))
                }
                guard parts.contains(where: { $0.atOrigin }), ProcessInfo.processInfo.systemUptime < limit else { return nil }
                if let chosen = cardSelection(parts, file: file, exactOnly: exactOnly || dialog) {
                    let target = nodes[chosen]
                    AXUIElementSetMessagingTimeout(target, 0.18)
                    return target
                }
                if dialog || kind == kAXRowRole { return nil }
            } else if !leaves.contains(kind) { return nil }
            guard let parent = element(card, kAXParentAttribute), !CFEqual(parent, card) else { break }
            card = parent
        }
        return nil
    }
}

struct StationWeChatActions: View {
    @ObservedObject var shelf: Station
    var browsing: Bool
    @ObservedObject private var assist = StationWeChatAssist.shared

    private func enable(_ value: Bool) {
        if !value { assist.setEnabled(false); return }
        let alert = NSAlert()
        alert.messageText = "允许在微信中代点「下载」？"
        alert.informativeText = "需要在系统设置的「隐私与安全性 → 辅助功能」中允许本应用。开启后，仅在微信位于前台时短暂记住按下或刚开始拖动的位置。单个附件拖入后，若原件未到，会核对起点附近的附件卡片，只按一次已确认的下载按钮。不会保存聊天内容或发送消息。可随时在中转站关闭。"
        alert.addButton(withTitle: "启用")
        alert.addButton(withTitle: "取消")
        alert.window.level = .modalPanel
        if alert.runModal() == .alertFirstButtonReturn { assist.setEnabled(true) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if shelf.receivingCount > 0 {
                    ProgressView().controlSize(.small)
                    Text("正在接收 \(shelf.receivingCount) 项").monospacedDigit()
                        .foregroundStyle(Color.accentColor)
                } else {
                    Label(assist.enabled && !assist.trusted ? "代点待授权" : browsing ? "微信附件拖到空白处可暂存" : "拖入自动暂存",
                          systemImage: "tray.and.arrow.down")
                        .lineLimit(1).minimumScaleFactor(0.85).foregroundStyle(.secondary)
                }
                Spacer(minLength: 2)
                if assist.enabled && !assist.trusted {
                    Button("去授权") { assist.requestPermission() }
                        .help("在系统设置的「隐私与安全性 → 辅助功能」中允许新艾利都值班室")
                }
                Toggle("微信代点下载", isOn: Binding(get: { assist.enabled }, set: enable))
                    .toggleStyle(.switch).fixedSize()
                    .help("仅在拖入单个微信附件且能确认对应下载按钮时按一次")
            }
            if !assist.note.isEmpty && (shelf.receivingCount > 0 || shelf.deniedWeChatFile != nil
                || (browsing && (shelf.folderPage.deniedWeChatFile != nil || shelf.folderFloat.deniedWeChatFile != nil))) {
                Text(assist.note).lineLimit(2).fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
            }
        }.controlSize(.small).font(.caption)
    }
}
