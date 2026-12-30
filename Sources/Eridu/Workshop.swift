import SwiftUI
import UniformTypeIdentifiers

struct KitError: LocalizedError {
    var text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}
enum Kits {
    static func local(_ name: String) -> URL { appHome.appendingPathComponent("Packs").appendingPathComponent(name) }
    static func ensure(_ name: String) throws -> URL {
        guard validLeaf(name) else { throw KitError("无效的角色名。") }
        let url = local(name)
        if !fm.fileExists(atPath: url.path) {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: packURL(name), to: url)
        }
        return url
    }
    static func register(_ name: String, _ body: (URL) throws -> PetOptions) throws {
        let dest = local(name)
        guard validLeaf(name), name != samplePet, !roster.contains(name), !room.prefs.order.contains(name),
            !fm.fileExists(atPath: dest.path)
        else { throw KitError("请用新的角色名，避开值班猫与预留角色名。已移除的角色可从列表恢复。") }
        let stage = appHome.appendingPathComponent("stage-\(UUID())")
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        var option = try body(stage)
        guard let profile: Profile = loadJSON(stage.appendingPathComponent("character.json")), profile.schema == 1,
            validLeaf(profile.portrait), NSImage(contentsOf: stage.appendingPathComponent(profile.portrait)) != nil
        else { throw KitError("缺少有效的角色清单或立绘。") }
        var copy = profile
        copy.name = name
        try writeJSON(copy, stage.appendingPathComponent("character.json"))
        option.lastPosition = []
        option.first = Date()
        option.seconds = 0
        option.touches = 0
        option.unlocked = []
        try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: stage, to: dest)
        room.prefs.options[name] = option
        room.prefs.order.append(name)
        room.prefs.normalize()
        room.edit = name
        room.save()
        Voice.shared.clearIndex(name)
    }
    static func image(_ source: URL, under dir: URL) throws -> String {
        guard (try source.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink != true,
            ["png", "jpg", "jpeg", "webp", "heic", "tiff", "gif"].contains(source.pathExtension.lowercased()),
            let src = CGImageSourceCreateWithURL(source as CFURL, nil),
            let meta = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
            let width = meta[kCGImagePropertyPixelWidth] as? Int,
            let height = meta[kCGImagePropertyPixelHeight] as? Int, (2...14000).contains(width),
            (2...14000).contains(height)
        else { throw KitError("图片无法解码或尺寸过大。") }
        let file = UUID().uuidString + "." + source.pathExtension
        try fm.copyItem(at: source, to: dir.appendingPathComponent(file))
        return file
    }
    static func create(_ name: String, image file: URL) throws {
        try register(name) { dir in
            let leaf = try image(file, under: dir)
            try writeJSON(Profile(name: name, portrait: leaf), dir.appendingPathComponent("character.json"))
            let json = try JSONSerialization.data(
                withJSONObject: ["version": 1, "speaker": name, "items": []] as [String: Any])
            try json.write(to: dir.appendingPathComponent("voices.json"))
            return .defaults(name)
        }
    }
    static func read(_ src: URL, as name: String) throws {
        try register(name) { stage in
            let root = src.standardizedFileURL.resolvingSymlinksInPath()
            guard !stage.path.hasPrefix(root.path + "/"),
                let files = fm.enumerator(
                    at: root,
                    includingPropertiesForKeys: [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey, .fileSizeKey],
                    options: [.skipsHiddenFiles])
            else { throw KitError("无法访问角色包。") }
            var total = 0
            for case let f as URL in files {
                let info = try f.resourceValues(forKeys: [
                    .isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey, .fileSizeKey,
                ])
                guard info.isSymbolicLink != true else { throw KitError("请先移除包内的符号链接。") }
                if info.isDirectory == true { continue }
                let full = f.resolvingSymlinksInPath().standardizedFileURL.pathComponents
                let prefix = root.resolvingSymlinksInPath().standardizedFileURL.pathComponents
                guard full.starts(with: prefix) else { throw KitError("文件越出包目录。") }
                let relative = full.dropFirst(prefix.count).joined(separator: "/")
                guard info.isRegularFile == true, relative.components(separatedBy: "/").allSatisfy(validLeaf),
                    !relative.contains("/") || relative.hasPrefix("VoiceLibrary/")
                else { throw KitError("不支持的资源路径。") }
                let ext = f.pathExtension.lowercased()
                let json = Wardrobe.rigFiles.contains(relative)
                    || ["voices.json", "character.json", "rig.json", "interaction.json"].contains(relative)
                guard
                    json || ["png", "webp", "jpeg", "jpg", "heic", "gif", "tiff"].contains(ext)
                        || Voice.audioExtensions.contains(ext)
                else { throw KitError("不支持的文件 \(relative)") }
                total += info.fileSize ?? 0
                guard total < 2_000_000_000, !json || (info.fileSize ?? 0) < 25_000_000 else { throw KitError("包过大。") }
                if relative == "voices.json" { try Voice.validateIndex(Data(contentsOf: f)) }
                if relative == "interaction.json" { continue }
                let target = stage.appendingPathComponent(relative)
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: f, to: target)
            }
            var o: PetOptions = loadJSON(src.appendingPathComponent("interaction.json")) ?? .defaults(name)
            o.opacity = min(1, max(0.25, o.opacity))
            o.duration = min(8, max(1, o.duration))
            o.foot = min(25, max(-25, o.foot))
            o.zones = o.zones.filter {
                $0.value.w > 0 && $0.value.w <= 1 && $0.value.h > 0 && $0.value.h <= 1 && abs($0.value.x) < 2
                    && abs($0.value.y) < 2
            }
            return o
        }
    }
    static func export(_ name: String, under url: URL) throws -> URL {
        guard validLeaf(name) else { throw KitError("无效的角色名。") }
        let dest = url.appendingPathComponent(name + "-" + String(UUID().uuidString.prefix(6)))
        let source = packURL(name)
        guard !dest.resolvingSymlinksInPath().path.hasPrefix(source.resolvingSymlinksInPath().path + "/") else {
            throw KitError("请在角色包外选择目录。")
        }
        try fm.copyItem(at: source, to: dest)
        try Voice.shared.exportPack(name, to: dest)
        try writeJSON(room.opt(name), dest.appendingPathComponent("interaction.json"))
        return dest
    }
}
struct Workshop: View {
    @ObservedObject var r = room
    @LocalRoomState var stage = 0
    @LocalRoomState var proposed = ""
    @LocalRoomState var style = ""
    @LocalRoomState var note = ""
    @LocalRoomState var zone = "脸部"
    @LocalRoomState var expression = "开心"
    @LocalRoomState var confirm = false
    @LocalRoomState var action = "挥手"
    var n: String { r.edit }
    var o: PetOptions { r.opt(n) }
    var areas: [String] { ["脸部", "头部", "耳朵", "饰品", "道具", "身体"] }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("角色工坊").font(.title.bold())
                Switcher()
                Spacer()
                Button("保存配置") {
                    r.save()
                    note = "已保存到本机。"
                }
                Button("导出角色包") {
                    pick(folder: true, create: true) { url in
                        let out = try Kits.export(n, under: url)
                        NSWorkspace.shared.activateFileViewerSelecting([out])
                    }
                }
            }
            Picker("制作环节", selection: $stage) {
                ForEach(Array(["素材管理", "分层与帧", "外观与动作", "点击区域", "事件绑定", "预览与维护"].enumerated()), id: \.offset) { i, t in
                    Text(t).tag(i)
                }
            }.pickerStyle(.segmented).labelsHidden()
            HStack(alignment: .top, spacing: 20) {
                VStack {
                    GeometryReader { g in
                        ZStack {
                            LinearGradient(
                                colors: [night, Profile.get(n).color.opacity(0.48)], startPoint: .topLeading,
                                endPoint: .bottomTrailing)
                            Stripes()
                            zoneCanvas(g.size)
                        }.clipShape(RoundedRectangle(cornerRadius: 18))
                    }
                    HStack {
                        Button("← 前移") { shift(-1) }
                        Button("后移 →") { shift(1) }
                        Spacer()
                        Button("上桌试演") {
                            r.activate([n])
                            r.controller?.pets[n]?.actWithVoice(action, face: !gestures.contains(action))
                        }.buttonStyle(Press())
                    }
                }.frame(width: 311)
                ScrollView {
                    VStack(alignment: .leading, spacing: 13) {
                        switch stage {
                        case 0: assets
                        case 1: FramePanel(name: n).id(n)
                        case 2: Appearance(name: n)
                        case 3: regions
                        case 4: events
                        default: tests
                        }
                    }.padding(1)
                }
            }
            Text(note.isEmpty ? "修改即时保存。独立角色包保留外观、区域和事件配置，内置原声按目录引用。" : note).font(.callout).lineLimit(2)
                .foregroundStyle(.secondary)
        }.padding(21)
            .alert("从角色列表移除 \(n)？", isPresented: $confirm) {
                Button("取消", role: .cancel) {}
                Button("移除", role: .destructive) {
                    let target = n
                    r.prefs.order.removeAll { $0 == target }
                    if let first = r.prefs.order.first { r.activate([first]) }
                }
            } message: {
                Text("所有素材都将保留，之后可在工坊恢复。")
            }
    }
    func shift(_ d: Int) {
        if let i = r.prefs.order.firstIndex(of: n), r.prefs.order.indices.contains(i + d) {
            r.prefs.order.swapAt(i, i + d)
        }
    }
    func pick(folder: Bool = false, create: Bool = false, work: (URL) throws -> Void) {
        let p = NSOpenPanel()
        p.canChooseDirectories = folder
        p.canChooseFiles = !folder
        p.canCreateDirectories = create
        if !folder { p.allowedContentTypes = [.image] }
        guard p.runModal() == .OK, let url = p.url else { return }
        do {
            try work(url)
            note = "操作完成。"
            portraitCache.removeAllObjects()
            r.controller?.rebuild()
        } catch { note = error.localizedDescription }
    }
    @ViewBuilder var assets: some View {
        Board {
            Text("角色资料").font(.headline)
            TextField("昵称", text: r.bind(n, \.nickname), prompt: Text(n))
            TextField("对你的称呼", text: r.bind(n, \.salutation))
            HStack {
                Button("设为默认并切换") {
                    r.prefs.main = n
                    r.prefs.fixedDefault = true
                    r.activate([n])
                }
                Button("移除角色", role: .destructive) { confirm = true }.disabled(r.prefs.order.count < 2)
                Menu("恢复角色") {
                    ForEach(r.prefs.options.keys.filter {
                        !r.prefs.order.contains($0) && (!roster.contains($0) || LocalLibrary.active?.names.contains($0) == true)
                    }.sorted(), id: \.self) { x in
                        Button(x) {
                            r.prefs.order.append(x)
                            r.edit = x
                        }
                    }
                }
            }
        }
        Board {
            Text("添加伙伴").font(.headline)
            TextField("新角色名称", text: $proposed)
            HStack {
                Button("从立绘添加") { pick { try Kits.create(proposed, image: $0) } }
                Button("导入角色包") { pick(folder: true) { try Kits.read($0, as: proposed) } }
                Button("复制当前配置") {
                    do {
                        var duplicate = o
                        try Kits.read(packURL(n), as: proposed)
                        duplicate.seconds = 0
                        duplicate.unlocked = []
                        duplicate.touches = 0
                        duplicate.lastPosition = []
                        r.prefs.options[proposed] = duplicate
                        note = "配置已复制。"
                    } catch { note = error.localizedDescription }
                }
            }.disabled(proposed.isEmpty)
        }
        Board {
            Text("外观与表情素材").font(.headline)
            HStack {
                TextField("画风或服装名称", text: $style)
                Button("导入图片") {
                    pick { file in
                        let leaf = try Kits.image(file, under: Kits.ensure(n))
                        r.prefs.options[n]?.styles[style] = leaf
                        r.prefs.options[n]?.style = style
                    }
                }.disabled(style.isEmpty || (styleLabels + ["跟随全局", "夏日"]).contains(style))
            }
            HStack {
                Picker("表情", selection: $expression) { ForEach(expressions, id: \.self) { Text($0) } }
                Button("绑定表情图") {
                    pick { file in
                        let leaf = try Kits.image(file, under: Kits.ensure(n))
                        r.prefs.options[n]?.customReactions[expression] = leaf
                    }
                }
            }
            Button("导入原声、配对与编辑字幕") { r.open(.sound) }
        }
    }
    @ViewBuilder func zoneCanvas(_ size: CGSize) -> some View {
        let key = stage == 3 ? "原图" : o.styles[r.style(n)] ?? r.style(n)
        let img = loadArt(n, key, limit: 850)
        let q = (img?.size.width ?? 1) / max(1, img?.size.height ?? 1)
        let w = min(size.width - 18, (size.height - 20) * q)
        let h = w / max(q, 0.05)
        ZStack(alignment: .topLeading) {
            Portrait(name: n, style: key).frame(width: w, height: h)
            if stage == 3, let z = o.zones[zone] {
                Rectangle().fill(lime.opacity(0.22)).overlay(Rectangle().stroke(lime, lineWidth: 2))
                    .frame(width: w * z.w, height: h * z.h).offset(x: w * z.x, y: h * z.y)
            }
        }.frame(width: w, height: h).contentShape(Rectangle()).gesture(
            DragGesture(minimumDistance: 0).onChanged { drag in
                guard stage == 3, var z = o.zones[zone] else { return }
                z.x = max(0, min(1 - z.w, drag.location.x / w - z.w / 2))
                z.y = max(0, min(1 - z.h, drag.location.y / h - z.h / 2))
                r.prefs.options[n]?.zones[zone] = z
            })
    }
    var regions: some View {
        Board {
            HStack {
                Text("圈定交互区域").font(.headline)
                Spacer()
                SkinMenu(name: n)
            }
            if Wardrobe.collection[n] != nil {
                Text("当前皮肤 · " + Wardrobe.choice(n).title + "    热区按服装单独保存。").font(.caption)
            }
            Picker("热区", selection: $zone) { ForEach(areas, id: \.self) { Text($0) } }
            Text("在左侧拖动绿色框，按立绘比例记录。独立道具和文件徽标优先。重叠区域按上方列表顺序识别。").foregroundStyle(.secondary)
            ForEach(["宽度", "高度"], id: \.self) { label in
                HStack {
                    Text(label)
                    Slider(
                        value: Binding(
                            get: { label == "宽度" ? o.zones[zone]?.w ?? 0.1 : o.zones[zone]?.h ?? 0.1 },
                            set: { v in
                                guard var z = o.zones[zone] else { return }
                                if label == "宽度" {
                                    z.w = v
                                    z.x = min(z.x, 1 - v)
                                } else {
                                    z.h = v
                                    z.y = min(z.y, 1 - v)
                                }
                                r.prefs.options[n]?.zones[zone] = z
                            }), in: 0.02...1)
                }
            }
            Button("恢复默认热区") {
                let zones = Wardrobe.defaultZones(n, Wardrobe.choice(n))
                r.prefs.options[n]?.zones = zones
            }
            HStack {
                Text("脚底偏移")
                Slider(value: r.bind(n, \.foot), in: -22...22)
            }
        }
    }
    @ViewBuilder var events: some View {
        Board {
            HStack {
                Text("区域互动").font(.headline)
                Spacer()
                SkinMenu(name: n)
            }
            if Wardrobe.collection[n] != nil {
                Text("当前皮肤 · " + Wardrobe.choice(n).title + "    动作与语音事件在本套服装生效。").font(.caption)
            }
            Picker("部位", selection: $zone) { ForEach(areas, id: \.self) { Text($0) } }
            Picker(
                "动作",
                selection: Binding(
                    get: { o.bindings[zone] ?? "按性格" },
                    set: { v in r.prefs.options[n]?.bindings[zone] = v == "按性格" ? nil : v })
            ) {
                ForEach(["按性格"] + gestures, id: \.self) { Text($0) }
            }
            Picker(
                "语音事件",
                selection: Binding(
                    get: { o.voices[zone] ?? "默认" },
                    set: { v in r.prefs.options[n]?.voices[zone] = v == "默认" ? nil : v })
            ) {
                ForEach(["默认", "点击", "摸头", "工作", "休息", "随机", "连续点击", "文件接收", "学习完成"], id: \.self) { Text($0) }
            }
            Button("为事件指定原声") { r.open(.sound) }
            HStack {
                Text("抚摸冷却 \(o.cooldown,specifier:"%.1f") 秒")
                Slider(value: r.bind(n, \.cooldown), in: 0.2...5)
            }
        }
        Board {
            Text(Profile.get(n).egg).font(.headline)
            Stepper("轻点 \(o.clicks) 次", value: r.bind(n, \.clicks), in: 2...9)
            HStack {
                Text("\(o.interval,specifier:"%.1f") 秒内")
                Slider(value: r.bind(n, \.interval), in: 0.5...4, step: 0.1)
            }
            Picker("连击反应", selection: r.bind(n, \.reaction)) {
                ForEach(Array(Set(gestures + expressions)).sorted(), id: \.self) { Text($0) }
            }
            Text("换部位、拖动、切换角色或配音会清空计数。千夏的谱纸单独记拍。").foregroundStyle(.secondary)
        }
    }
    func testing(_ block: (Companion) -> Void) {
        if !r.prefs.active.contains(n) { r.activate([n]) }
        if let p = r.controller?.pets[n] {
            block(p)
            note = "已发往桌面 · " + n
        }
    }
    @ViewBuilder var tests: some View {
        Board {
            Text("桌面实时测试").font(.headline)
            Picker("动作", selection: $action) { ForEach(gestures, id: \.self) { Text($0) } }
            HStack {
                Button("单击") { testing { $0.tap(zone) } }
                Button("连击") {
                    testing { p in
                        p.resetInput()
                        for _ in 0..<o.clicks { p.tap("身体") }
                    }
                }
                Button("彩蛋") { testing { $0.egg() } }
                Button("接文件") { testing { $0.fileEvent(1, "收到") } }
            }
            Text("测试会更新互动记录，接文件仅试演动作。").foregroundStyle(.secondary)
            Button("检查素材与配音") { r.open(.backup) }
            Button("打开角色包目录") { NSWorkspace.shared.open(packURL(n)) }
        }
        Actions(name: n)
    }
}
