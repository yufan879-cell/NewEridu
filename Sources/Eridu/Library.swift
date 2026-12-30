import AppKit
import Combine
import SwiftUI

typealias LocalRoomState<Value> = SwiftUI.State<Value>
// Keep special costume and AI identifiers separate from the distributable sample.
let samplePet = "值班猫"
let roster = ["星见雅", "仪玄", "叶瞬光", "大挽昼", "中挽昼", "小挽昼", "千夏", "蕾米埃尔"]
let trio = ["大挽昼", "小挽昼", "中挽昼"]
let expressions = [
    "开心", "大笑", "微笑", "害羞", "脸红", "傲娇", "生气", "气鼓鼓", "委屈", "流泪", "无语", "黑线", "豆豆眼", "星星眼", "问号脸", "震惊", "石化", "灵魂出窍",
    "疲惫", "困倦", "打瞌睡", "得意", "坏笑", "晕乎乎", "装死", "偷看", "兴奋",
]
let gestures = [
    "挥手", "跳跃", "开心", "害羞", "惊讶", "专注", "睡觉", "得意", "文件", "成功", "失败", "生气", "气鼓鼓", "晕乎乎", "坐下", "练习", "伸懒腰", "奔跑",
]
let fm = FileManager.default
let isAudit = CommandLine.arguments.contains("--audit")
let projectURL: URL = {
    if Bundle.main.bundleURL.pathExtension == "app" { return Bundle.main.bundleURL.deletingLastPathComponent() }
    return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
}()
let appHome: URL = {
    if isAudit, CommandLine.arguments.contains("--system-check"),
        let token = ProcessInfo.processInfo.environment["ERIDU_TEST_SESSION"],
        let id = UUID(uuidString: token)
    {
        let dir = fm.temporaryDirectory.appendingPathComponent("Eridu-QA-" + id.uuidString)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }
        if (try? dir.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false { return dir }
    }
    let url =
        isAudit
        ? fm.temporaryDirectory.appendingPathComponent("Eridu-QA-\(UUID().uuidString)")
        : fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("NewEriduCommunity")
    try? fm.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}()
let bundledResources: URL = {
    if let root = Bundle.main.resourceURL, fm.fileExists(atPath: root.appendingPathComponent("Packs").path) {
        return root
    }
    return projectURL.appendingPathComponent("Resources")
}()
var resources: URL { LocalLibrary.active?.root ?? bundledResources }
var assetsRoot: URL {
    let configured = (try? String(contentsOf: appHome.appendingPathComponent("assets.path"), encoding: .utf8)) ?? ""
    if !configured.isEmpty { return URL(fileURLWithPath: configured) }
    return appHome.appendingPathComponent("LocalAssets")
}
func validLeaf(_ s: String) -> Bool {
    !s.isEmpty && !s.hasPrefix(".") && !s.contains("/") && !s.contains(":") && !s.contains("\0") && s.utf8.count < 200
}
func ordinaryAsset(_ file: URL, upTo bytes: Int) -> Bool {
    guard file.isFileURL,
        let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
        info.isRegularFile == true, info.isSymbolicLink != true, let count = info.fileSize
    else { return false }
    return count > 0 && count <= bytes
}

private func packDirectory(_ root: URL, _ name: String) -> URL? {
    // Resolve the container itself first, including /var ↔ /private/var aliases.
    let base = root.standardizedFileURL.resolvingSymlinksInPath()
    let folder = base.appendingPathComponent("Packs").appendingPathComponent(name)
    guard folder.resolvingSymlinksInPath().path == folder.path else { return nil }
    return folder
}

func packURL(_ name: String) -> URL {
    let unavailable = appHome.appendingPathComponent("Missing")
    guard validLeaf(name) else { return unavailable }
    let local = appHome.appendingPathComponent("Packs").appendingPathComponent(name)
    if fm.fileExists(atPath: local.appendingPathComponent("character.json").path),
        let dir = packDirectory(appHome, name),
        ordinaryAsset(dir.appendingPathComponent("character.json"), upTo: 1_048_576)
    {
        return dir
    }
    // Pack metadata and images still have independent validation at their read sites.
    return packDirectory(name == samplePet ? bundledResources : resources, name) ?? unavailable
}
// A pack copied by the 0.9 workshop may predate the built-in wardrobe.
// Resolve only known additions from the bundle. Never overwrite a user's files.
func bundledLook(_ name: String, _ file: String) -> URL? {
    guard let looks = Wardrobe.collection[name], validLeaf(name), validLeaf(file),
        file == "rig.json" || looks.contains(where: { $0.file == file || $0.rigFile == file })
    else { return nil }
    return packDirectory(resources, name)?.appendingPathComponent(file)
}
func lookAsset(_ name: String, _ file: String) -> URL {
    let target = packURL(name).appendingPathComponent(file)
    if fm.fileExists(atPath: target.path) { return target }
    return bundledLook(name, file) ?? target
}
func loadJSON<T: Decodable>(_ url: URL) -> T? {
    guard ordinaryAsset(url, upTo: 64 * 1024 * 1024), let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(T.self, from: data)
}
func writeJSON<T: Encodable>(_ value: T, _ url: URL) throws {
    let e = JSONEncoder()
    e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    try e.encode(value).write(to: url, options: .atomic)
}
func journal(_ message: String) {
    let url = appHome.appendingPathComponent("events.log")
    let tail = (try? String(contentsOf: url, encoding: .utf8))?.suffix(60000) ?? ""
    try? (tail + "\(Date().ISO8601Format())  \(message)\n").write(to: url, atomically: true, encoding: .utf8)
}
extension Color {
    init(ink: String) {
        let n = Int(ink, radix: 16) ?? 0xc3f752
        self.init(red: Double((n >> 16) & 255) / 255, green: Double((n >> 8) & 255) / 255, blue: Double(n & 255) / 255)
    }
}
struct Profile: Codable, Identifiable {
    var name: String
    var schema = 1, title = "新加入的伙伴", tint = "AFE559", egg = "见面礼", hello = "今天一起值班吧。", files = "我收好啦。",
        focus = "一起加油。", prop = "信笺", energy = 0.5, portrait = "portrait.png"
    var id: String { name }
    var color: Color { Color(ink: tint) }
    static func get(_ name: String) -> Profile {
        let p: Profile? = loadJSON(packURL(name).appendingPathComponent("character.json"))
        guard var profile = p, profile.schema == 1, validLeaf(profile.portrait), profile.name == name else {
            return Profile(name: name)
        }
        profile.energy = max(0, min(1, profile.energy))
        return profile
    }
}
struct Rig {
    var v: [Double]
    init(_ name: String, _ key: String = "main", historical: Bool = false) {
        if !historical, name == "蕾米埃尔", let item = Wardrobe.collection[name]?.first(where: { $0.rig == key }),
           let spec = PlumeRig.bundled(name, item) {
            v = spec.rigValues
            return
        }
        let db: [String: [Double]]? = loadJSON(packURL(name).appendingPathComponent("rig.json"))
        var row = db?[key]
        if row == nil, let url = bundledLook(name, "rig.json") {
            let definitions: [String: [Double]]? = loadJSON(url)
            row = definitions?[key]
        }
        if let spec = row, spec.count == 11, spec.allSatisfy({ abs($0) <= 5000 }), spec[0] > 10, spec[5] > 0,
            spec[6] > 0
        {
            v = spec
        } else {
            v = [600, 182, 90, 218, 90, 1, 1, 110, 230, 324, 205]
        }
    }
    var face: CGPoint { CGPoint(x: (v[1] + v[3]) / 800, y: (v[2] + v[4]) / 2 / v[0]) }
}
let portraitCache: NSCache<NSString, NSImage> = {
    let c = NSCache<NSString, NSImage>()
    c.totalCostLimit = 54 * 1024 * 1024
    return c
}()
func loadArt(_ name: String, _ key: String = "精致二维", limit: Int = 1080) -> NSImage? {
    guard validLeaf(name), validLeaf(key), (1...4096).contains(limit) else { return nil }
    if key == OfficialPrint.style { return OfficialPrint.choice(name)?.image(limit:limit) }
    let outfit = Wardrobe.optional(name, key)
    if let outfit, name == "蕾米埃尔" {
        if PlumeRig.usingSheet(name, outfit), let front = PlumeRig.suppliedFront { return front }
        if let layers = PlumeRig.forLook(name, outfit)?.layers() { return layers.display }
    }
    let id = "\(name)/\(outfit?.file ?? key)/\(limit)" as NSString
    if let cached = portraitCache.object(forKey: id) { return cached }
    let base = packURL(name)
    let file: String
    if let outfit {
        file = outfit.file
    } else {
        switch key {
        case "原图":
            file =
                fm.fileExists(atPath: base.appendingPathComponent("原始立绘.png").path)
                ? "原始立绘.png" : Profile.get(name).portrait
        case "精致二维": file = Profile.get(name).portrait
        case "Q 版", "表情包": file = "chibi.png"
        case "夏日": file = "第二套.webp"
        default: file = key
        }
    }
    guard validLeaf(file) else { return nil }
    let target = outfit != nil ? lookAsset(name, file) : base.appendingPathComponent(file)
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: limit,
        kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
    ]
    if ordinaryAsset(target, upTo: 160_000_000),
        let src = CGImageSourceCreateWithURL(target as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
        CGImageSourceGetCount(src) > 0,
        let metadata = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
        let w = metadata[kCGImagePropertyPixelWidth] as? Int, let h = metadata[kCGImagePropertyPixelHeight] as? Int,
        (2...14000).contains(w), (2...14000).contains(h), w * h <= 60_000_000,
        let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary)
    {
        let sprite: CGImage
        if let outfit {
            guard let masked = Wardrobe.display(name, outfit, cg) else { return loadArt(name, limit: limit) }
            sprite = masked
        } else {
            sprite = cg
        }
        let out = NSImage(cgImage: sprite, size: NSSize(width: sprite.width, height: sprite.height))
        portraitCache.setObject(out, forKey: id, cost: cg.width * cg.height * 4)
        return out
    }
    return key == "精致二维" ? nil : loadArt(name, limit: limit)
}
func petPortrait(_ name: String) -> NSImage? { loadArt(name, "原图", limit: 640) }

struct PaneZone: Codable, Equatable {
    var x: Double, y: Double, w: Double, h: Double
    var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}
// Older exported character packs and snapshots lack the four animation controls.
// Default missing keys without discarding the other user-defined interactions.
// The JSON representation stays a simple number or Boolean, including on export.
protocol PetAnimationDefault {
    associatedtype Value: Codable
    static var value: Value { get }
}
enum StandardMotion: PetAnimationDefault { static let value = 1.0 }
enum EnabledMotion: PetAnimationDefault { static let value = true }
enum OptionalBadge: PetAnimationDefault { static let value = false }

@propertyWrapper struct PetAnimationValue<Default: PetAnimationDefault>: Codable {
    var wrappedValue: Default.Value
    init(wrappedValue: Default.Value = Default.value) { self.wrappedValue = wrappedValue }
    init(from decoder: Decoder) throws {
        wrappedValue = try decoder.singleValueContainer().decode(Default.Value.self)
    }
    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(wrappedValue)
    }
}
extension KeyedDecodingContainer {
    func decode<D>(_ type: PetAnimationValue<D>.Type, forKey key: Key) throws -> PetAnimationValue<D> {
        try decodeIfPresent(type, forKey: key) ?? PetAnimationValue<D>()
    }
}

struct PetOptions: Codable {
    var sheetFront: Bool?
    var officialPrint: String?
    var costume: String?
    var wardrobe: [String: OutfitPreferences]?
    @PetAnimationValue<StandardMotion> var motionScale = 1.0
    @PetAnimationValue<EnabledMotion> var eyeTracking = true
    @PetAnimationValue<EnabledMotion> var livingPoses = true
    @PetAnimationValue<EnabledMotion> var showDrawings = true
    @PetAnimationValue<EnabledMotion> var gameIdles = true
    @PetAnimationValue<EnabledMotion> var lipSync = true
    @PetAnimationValue<OptionalBadge> var reactionBadges = false
    var nickname = "", salutation = "绳匠", style = "跟随全局", effect = "Q 版", reaction = "气鼓鼓", size = PetSize.standard, opacity = 1.0,
        foot = 0.0
    var animate = true, locked = false, starred = false, pool = true, mix = false, clicks = 3, interval = 1.2,
        duration = 3.0, chance = 1.0
    var lastPosition: [Double] = [], levels = [0.5, 0.25, 0.25, 0.45, 0.72, 0.4, 0.6, 0.24, 0.3]
    var zones = [String: PaneZone](), bindings = [String: String](), voices = [String: String]()
    var styles = [String: String](), customReactions = [String: String](), idle = "随机", cooldown = 0.55
    var sequences = [String: [String]](), referenceViews = [String: String]()
    var first = Date(), touches = 0, seconds = 0, unlocked = [String](), face = "开心"
    static func defaults(_ name: String) -> Self {
        var o = Self()
        o.salutation = name == samplePet ? "搭档" : "绳匠"
        o.reaction =
            ["星见雅": "练习", "仪玄": "睡觉", "叶瞬光": "害羞", "大挽昼": "专注", "中挽昼": "跳跃", "小挽昼": "得意", "蕾米埃尔": "坏笑"][name] ?? "气鼓鼓"
        let e = Profile.get(name).energy
        o.levels = [e, 0.08 + e * 0.2, e * 0.33, e, 0.45 + e * 0.5, e, 0.6, 0.18, 0.3]
        let c = Rig(name, originalKey(name)).face
        o.zones = [
            "脸部": .init(x: c.x - 0.12, y: c.y - 0.025, w: 0.24, h: 0.083),
            "头部": .init(x: c.x - 0.19, y: max(0, c.y - 0.083), w: 0.38, h: 0.065),
            "耳朵": .init(x: c.x - 0.21, y: 0, w: 0.42, h: max(0.03, c.y - 0.08)),
            "饰品": .init(x: 0.34, y: 0.28, w: 0.32, h: 0.115),
            "道具": .init(x: 0.72, y: 0.41, w: 0.25, h: 0.21),
            "身体": .init(x: 0, y: 0, w: 1, h: 1),
        ]
        if name == "千夏" { o.zones["道具"] = .init(x: 0, y: 0.034, w: 0.36, h: 0.16) }
        return o
    }
}
struct RoomSettings: Codable {
    var reactive: Bool { mode == "正常" || mode == "活泼" }
    var lastLibraryNames: [String]?
    var schema = 1, order = [samplePet], active = [samplePet], main = samplePet, options = [String: PetOptions]()
    var hidden = false, paused = false, pass = false, above = true, desktop = false, spaces = true, snap = true,
        avoidFull = true
    var mode = "正常", appearance = "跟随系统", theme = "荧光绿", hex = "C6F847", style = "原图", quality = "均衡", fps = 32,
        lowPower = true
    var modeList = "单人", rotate = 20, avoidApps = "", gravity = false, birthday = "", address = "搭档", greeting = true
    var hotLetters = ["H", "M", "P", "R", "F", "S"], hotModifiers = [Int](repeating: 6144, count: 6)
    var minutes = [String: Int](), feather = false, melody = [Double](), lastVisit = Date()
    var buttons = true, fixedDefault = false, firstLaunch = true
    mutating func normalize() {
        var seen = Set<String>()
        order = order.filter { validLeaf($0) && seen.insert($0).inserted }
        if order.isEmpty { order = [samplePet] }
        seen.removeAll()
        active = active.filter { order.contains($0) && seen.insert($0).inserted }
        fps = min(60, max(8, fps))
        rotate = min(240, max(1, rotate))
        minutes = minutes.mapValues { min(1_000_000_000, max(0, $0)) }
        if active.isEmpty { active = [order[0]] }
        if hotLetters.count != 6 || hotModifiers.count != 6 {
            hotLetters = Self().hotLetters
            hotModifiers = Self().hotModifiers
        }
        options = options.filter { validLeaf($0.key) }
        for n in Set(order + Array(options.keys)) {
            var o = options[n] ?? .defaults(n)
            if let looks = Wardrobe.collection[n] {
                if n == "蕾米埃尔" { Wardrobe.upgrade(&o, looks) }
                if o.style == "夏日" && n == "千夏" || o.style == "精致二维" && ["星见雅", "仪玄", "叶瞬光"].contains(n) {
                    // Preserve the original asset as new costumes are appended.
                    let legacyFile = n == "千夏" ? "第二套.webp" : "portrait.webp"
                    o.costume = looks.first { $0.file == legacyFile }?.file
                    o.style = "原图"
                }
                if o.costume == nil || !looks.contains(where: { $0.file == o.costume }) {
                    o.costume = looks.first?.file
                }
                if let outfit = looks.first(where: { $0.file == o.costume }), o.wardrobe == nil {
                    if options[n] == nil || o.zones == PetOptions.defaults(n).zones {
                        o.zones = Wardrobe.defaultZones(n, outfit)
                    }
                    o.wardrobe = [:]
                }
            }
            if o.levels.count != 9 { o.levels = PetOptions.defaults(n).levels }
            o.size = PetSize.clamp(o.size)
            o.motionScale = min(1.35, max(0.25, o.motionScale))
            o.interval = min(5, max(0.4, o.interval))
            o.clicks = min(9, max(2, o.clicks))
            o.levels = o.levels.map { max(0, min(1, $0)) }
            o.chance = max(0, min(1, o.chance))
            o.duration = max(1, min(6, o.duration))
            o.cooldown = max(0.2, min(5, o.cooldown))
            o.foot = max(-22, min(22, o.foot))
            o.opacity = max(0.2, min(1, o.opacity))
            o.seconds = max(0, min(100_000_000_000, o.seconds))
            o.touches = max(0, min(100_000_000_000, o.touches))
            if !o.lastPosition.allSatisfy({ abs($0) < 100000 }) { o.lastPosition = [] }
            o.zones = o.zones.filter { z in
                [z.value.x, z.value.y, z.value.w, z.value.h].allSatisfy { (0...1).contains($0) }
            }
            if o.zones.count < 6 { o.zones.merge(PetOptions.defaults(n).zones) { old, _ in old } }
            o.styles = o.styles.filter { validLeaf($0.value) }
            o.customReactions = o.customReactions.filter { validLeaf($0.value) }
            o.sequences = o.sequences.mapValues { Array($0.filter(validLeaf).prefix(360)) }
            o.referenceViews = o.referenceViews.filter { validLeaf($0.value) }
            options[n] = o
        }
    }
}
struct TapSequence {
    var taps = [Double](), zone = "", language = ""
    mutating func reset() {
        taps.removeAll()
        zone = ""
    }
    mutating func add(_ area: String, _ now: Double, _ lang: String, _ limit: Double) -> Int {
        if area != zone || lang != language { reset() }
        zone = area
        language = lang
        taps.removeAll { now - $0 > limit }
        taps.append(now)
        return taps.count
    }
}
enum Page: String, CaseIterable, Identifiable {
    case home = "值班首页"
    case people = "角色选择"
    case ai = "AI 陪伴"
    case workshop = "角色工坊"
    case looks = "外观与画风"
    case motion = "动作与互动"
    case sound = "语音收藏馆"
    case gallery = "彩蛋图鉴"
    case team = "多人联动"
    case files = "随身文件站"
    case convert = "格式转换"
    case flows = "工作流中心"
    case focus = "专注与学习"
    case memo = "日记与提醒"
    case games = "休息一下"
    case stats = "数据统计"
    case keys = "快捷键"
    case perf = "性能管理"
    case storage = "存储空间"
    case engines = "转换引擎"
    case backup = "备份与自检"
    case localAI = "本地 AI"
    case settings = "系统设置"
    var id: String { rawValue }
    var icon: String {
        [
            "house.fill", "person.2.fill", "bubble.left.and.bubble.right.fill", "wand.and.stars", "paintpalette.fill", "hand.tap.fill", "waveform",
            "sparkles", "person.3.fill", "tray.full.fill", "arrow.triangle.2.circlepath",
            "point.3.connected.trianglepath.dotted", "timer", "book.closed.fill", "gamecontroller.fill",
            "chart.bar.fill", "keyboard", "speedometer", "internaldrive", "shippingbox.fill",
            "externaldrive.badge.checkmark", "cpu.fill", "gearshape.fill",
        ][Self.allCases.firstIndex(of: self) ?? 0]
    }
}
// Merge known defaults before decoding a same-major-version older file.
// Unknown future schema versions are retained separately instead of overwritten.
enum Migration {
    static func dictionary<T: Encodable>(_ value: T) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any] ?? [:]
    }
    static func read(_ url: URL) -> RoomSettings? {
        do {
            guard ordinaryAsset(url, upTo: 64 * 1024 * 1024),
                var source = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any],
                (source["schema"] as? Int ?? 1) == 1
            else { return nil }
            var base = try dictionary(RoomSettings())
            var settings = source["options"] as? [String: [String: Any]] ?? [:]
            for (name, option) in settings where validLeaf(name) {
                var d = try dictionary(PetOptions.defaults(name))
                d.merge(option) { _, new in new }
                settings[name] = d
            }
            source["options"] = settings
            base.merge(source) { _, new in new }
            return try JSONDecoder().decode(RoomSettings.self, from: JSONSerialization.data(withJSONObject: base))
        } catch { return nil }
    }
}
let roomFile = appHome.appendingPathComponent("room.json")
final class Room: ObservableObject {
    static let shared = Room()
    @Published var prefs: RoomSettings {
        didSet {
            if prefs.mode != oldValue.mode || (prefs.paused && !oldValue.paused) || (prefs.hidden && !oldValue.hidden) {
                Voice.shared.stop()
            }
            // Also cover replacement by backup import and role removal, bypassing activate().
            if prefs.active != oldValue.active {
                Voice.shared.stop()
                if !isAudit, controller != nil {
                    AIHub.shared.stop()
                    if prefs.active.count == 1 { AIHub.shared.choose(primary,warm:false) }
                }
            }
            schedule()
        }
    }
    @Published var libraryRevision: UInt64 = 0
    @Published var page = Page.home
    @Published var edit = samplePet
    @Published var warning = ""
    @Published var autoHidden = false
    @Published var taskText = ""
    @Published var conflicts = [Int]()
    var lastWrite: DispatchWorkItem?
    var controller: Desk?
    var primary: String { prefs.active.first ?? samplePet }
    var invisible: Bool { prefs.hidden || autoHidden || ["会议", "游戏"].contains(prefs.mode) }
    var pigment: Color {
        switch prefs.theme {
        case "角色主题": return Profile.get(primary).color
        case "自定义": return Color(ink: prefs.hex)
        default: return Color(ink: "C6F847")
        }
    }
    var scheme: ColorScheme? { prefs.appearance == "深色" ? .dark : prefs.appearance == "浅色" ? .light : nil }
    init() {
        // Cold restoration is not a live room change. In particular, invoking the
        // setter here can start Voice → AIHub → room while Room.shared is initializing.
        let saved = Migration.read(roomFile)
        var initial = saved ?? RoomSettings()
        LocalLibrary.restore(&initial)
        initial.normalize()
        _prefs = Published(wrappedValue: initial)
        edit = initial.active.first ?? samplePet
        if saved == nil && fm.fileExists(atPath: roomFile.path) {
            try? fm.copyItem(at: roomFile, to: appHome.appendingPathComponent("room-incompatible-\(UUID()).json"))
            warning = "原设置无法读取，已保留副本。"
        }
    }
    func opt(_ n: String) -> PetOptions { prefs.options[n] ?? .defaults(n) }
    func display(_ n: String) -> String {
        let s = opt(n).nickname
        return s.isEmpty ? n : s
    }
    func style(_ n: String) -> String {
        let s = opt(n).style
        return s == "跟随全局" ? prefs.style : s
    }
    func bind<T>(_ n: String, _ key: WritableKeyPath<PetOptions, T>) -> Binding<T> {
        Binding(
            get: { self.opt(n)[keyPath: key] },
            set: { v in
                var p = self.opt(n)
                p[keyPath: key] = v
                self.prefs.options[n] = p
                self.controller?.refresh()
            })
    }
    func schedule() {
        lastWrite?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.save() }
        lastWrite = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: w)
    }
    func save() { do { try writeJSON(prefs, roomFile) } catch { warning = error.localizedDescription } }
    func chooseStyle(_ name: String, _ style: String) {
        let p = controller?.pets[name]
        p?.clear()
        prefs.options[name]?.style = style
        prefs.options[name]?.mix = false
        controller?.refresh()
    }
    func activate(_ names: [String], _ mode: String = "单人") {
        var seen = Set<String>()
        let selection = names.filter { prefs.order.contains($0) && seen.insert($0).inserted }
        guard !selection.isEmpty else { return }
        if prefs.active == selection { Voice.shared.stop() }
        prefs.modeList = mode
        prefs.active = selection
        edit = primary
        controller?.rebuild()
    }
    func open(_ page: Page) { controller?.open(page) }
}

func originalKey(_ name: String) -> String {
    fm.fileExists(atPath: packURL(name).appendingPathComponent("原始立绘.png").path) ? "original" : "main"
}
func labelForStyle(_ name: String, _ key: String) -> String {
    if key == "精致二维" { return name == "蕾米埃尔" ? "补绘" : "另一套立绘" }

    return key
}
// Keep the supplied reference untouched. Mask only the blue viewer background
// in memory for the original, spread-wing model pose.
func referenceMask(_ source: CGImage) -> CGImage? {
    let w = source.width
    let h = source.height
    guard
        let context = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
        let bytes = context.data?.assumingMemoryBound(to: UInt8.self)
    else { return nil }
    context.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
    for y in 0..<h {
        for x in 0..<w {
            let pixel = bytes.advanced(by: (y * w + x) * 4)
            let r = Int(pixel[0])
            let g = Int(pixel[1])
            let b = Int(pixel[2])
            let blue = b - max(r, g)
            if (blue > 32 && abs(r - g) < 24 && r < 150 && g < 158) || y > h * 991 / 1000 {
                pixel[0] = 0
                pixel[1] = 0
                pixel[2] = 0
                pixel[3] = 0
            }
        }
    }
    return context.makeImage()
}
let room = Room.shared
