import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// A sequence is a loop of 2–180 local files. It plays at ten frames per
/// second. Only the current and next image are requested from the shared cache.
enum FrameAssets {
    static let rate = 10.0
    static let directions = ["正面", "侧面", "背面"]
    private static let queue = DispatchQueue(label: "eridu.frame.prefetch", qos: .utility)
    private static var lastFrame = [String: String]()
    private static var waiting = Set<String>()
    private static var revision: UInt64 = 0

    static func clearPrefetch() {
        revision &+= 1
        lastFrame.removeAll()
        waiting.removeAll()
    }

    private static let supported = Set(["png", "webp", "jpg", "jpeg", "gif", "heic", "tiff"])

    static func frame(_ name: String, _ options: PetOptions, _ action: String, elapsed: Double) -> String? {
        guard let files = options.sequences[action.isEmpty ? "待机" : action],
            (2...180).contains(files.count), elapsed.isFinite
        else { return nil }
        let phase = max(0, elapsed).truncatingRemainder(dividingBy: Double(files.count) / rate)
        let index = Int(phase * rate + 0.000001) % files.count
        let leaf = files[index]
        if lastFrame[name] != leaf {
            guard let current = localURL(name, leaf) else { return nil }
            lastFrame[name] = leaf
            let next = files[(index + 1) % files.count]
            guard validLeaf(next), supported.contains((next as NSString).pathExtension.lowercased()) else {
                return leaf
            }
            let key = "\(name)/\(next)/1350"
            if portraitCache.object(forKey: key as NSString) == nil && waiting.count < 10
                && waiting.insert(key).inserted
            {
                let url = current.deletingLastPathComponent().appendingPathComponent(next)
                let requestedRevision = revision
                queue.async {
                    let image = preview(url, limit: 900)
                    DispatchQueue.main.async {
                        guard requestedRevision == revision else { return }
                        waiting.remove(key)
                        guard let image else { return }
                        let sprite = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                        portraitCache.setObject(sprite, forKey: key as NSString, cost: image.width * image.height * 4)
                    }
                }
            }
        }
        return leaf
    }

    static func localURL(_ name: String, _ leaf: String) -> URL? {
        guard validLeaf(name), validLeaf(leaf), supported.contains((leaf as NSString).pathExtension.lowercased()) else {
            return nil
        }
        let url = packURL(name).appendingPathComponent(leaf)
        return isFile(url) ? url : nil
    }

    // Paths are the explicitly inventoried source names. No recursive search.
    static func supplied(_ name: String, side: String) -> URL? {
        guard directions.contains(side) else { return nil }
        let pair: (String, String)
        switch name {
        case "星见雅", "千夏", "叶瞬光": pair = (name, name)
        case "仪玄": pair = (name, "仪玄-Trails of Ink")
        case "大挽昼": pair = ("艾尔妲·挽星", "艾尔妲")
        case "中挽昼": pair = ("林赛恩·挽星", "林赛恩")
        case "小挽昼": pair = ("德蕾琪娜·挽星", "德蕾琪娜")
        case "蕾米埃尔": pair = ("蕾米埃尔·丹", "蕾米埃尔·丹")
        default: return nil
        }
        let file = assetsRoot.appendingPathComponent(pair.0).appendingPathComponent(pair.1 + "-模型" + side + "参考.png")
        return isFile(file) ? file : nil
    }

    private static func isFile(_ file: URL) -> Bool {
        guard file.isFileURL,
            let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        else { return false }
        return info.isRegularFile == true && info.isSymbolicLink != true && (info.fileSize ?? 0) < 160_000_000
    }

    private static func source(_ file: URL) throws -> CGImageSource {
        guard isFile(file), supported.contains(file.pathExtension.lowercased()),
            let src = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
            CGImageSourceGetCount(src) > 0
        else { throw KitError("无法读取图片或文件过大。\(file.lastPathComponent)") }
        return src
    }

    private static func image(_ src: CGImageSource, at i: Int = 0, limit: Int, layer: Bool = false) throws -> CGImage {
        guard let meta = CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [CFString: Any],
            let width = meta[kCGImagePropertyPixelWidth] as? Int,
            let height = meta[kCGImagePropertyPixelHeight] as? Int,
            (2...14000).contains(width), (2...14000).contains(height), width * height <= 60_000_000
        else { throw KitError("图像尺寸异常，单张不能超过 6000 万像素。") }
        if layer && (width > 4096 || height > 4096 || CGImageSourceGetType(src) as String? != UTType.png.identifier) {
            throw KitError("图层需要使用长边不超过 4096 像素的透明 PNG。")
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: limit,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(src, i, options as CFDictionary) else {
            throw KitError("第 \(i + 1) 帧解码失败。")
        }
        if layer && ![CGImageAlphaInfo.first, .last, .premultipliedFirst, .premultipliedLast].contains(image.alphaInfo)
        {
            throw KitError("图层缺少透明通道，请检查第 \(i + 1) 帧的 PNG。")
        }
        return image
    }

    static func preview(_ file: URL, limit: Int = 224) -> CGImage? {
        try? image(source(file), limit: limit)
    }

    private static func write(_ cg: CGImage, to directory: URL) throws -> String {
        let data = NSMutableData()
        guard
            let dst = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil)
        else { throw KitError("无法初始化 PNG 写入。") }
        CGImageDestinationAddImage(dst, cg, nil)
        guard CGImageDestinationFinalize(dst) else { throw KitError("无法完成 PNG 写入。") }
        let leaf = UUID().uuidString + ".png"
        try (data as Data).write(to: directory.appendingPathComponent(leaf), options: .withoutOverwriting)
        return leaf
    }

    /// Create each partial sequence in an isolated directory, commit only after
    /// decoding every frame, and never modify the source images.
    static func sequence(_ selected: [URL], in directory: URL) throws -> [String] {
        guard !selected.isEmpty, selected.count <= 180 else { throw KitError("一次最多导入 180 帧。") }
        let staging = directory.appendingPathComponent(".frames-" + UUID().uuidString)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }
        var entries = [String]()
        var size: CGSize?
        for file in selected.sorted(by: {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }) {
            let frames = try source(file)
            let count = CGImageSourceGetCount(frames)
            guard count <= 180 - entries.count else { throw KitError("序列总帧数不能超过 180。") }
            for index in 0..<count {
                try autoreleasepool {
                    let photo = try image(frames, at: index, limit: 900)
                    let shape = CGSize(width: photo.width, height: photo.height)
                    if let size, size != shape { throw KitError("帧画布尺寸不同，请先统一分辨率。\(file.lastPathComponent)") }
                    size = shape
                    entries.append(try write(photo, to: staging))
                }
            }
        }
        guard entries.count >= 2 else { throw KitError("请选择至少两张图，或一份多帧 GIF / APNG。") }
        var moved = [URL]()
        do {
            for leaf in entries {
                let out = directory.appendingPathComponent(leaf)
                try fm.moveItem(at: staging.appendingPathComponent(leaf), to: out)
                moved.append(out)
            }
        } catch {
            for url in moved { try? fm.removeItem(at: url) }
            throw error
        }
        return entries
    }

    static func composite(_ files: [URL], in directory: URL) throws -> String {
        guard (2...32).contains(files.count) else { throw KitError("请按从底到顶的顺序选择 2 至 32 张 PNG 图层。") }
        var canvas: CGContext?
        for file in files {
            try autoreleasepool {
                let pic = try image(source(file), limit: 4096, layer: true)
                if canvas == nil {
                    canvas = CGContext(
                        data: nil, width: pic.width, height: pic.height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                }
                guard let canvas, canvas.width == pic.width, canvas.height == pic.height else {
                    throw KitError("图层需要使用同一画布大小。\(file.lastPathComponent)")
                }
                canvas.draw(pic, in: CGRect(x: 0, y: 0, width: pic.width, height: pic.height))
            }
        }
        guard let flattened = canvas?.makeImage() else { throw KitError("无法生成合成图。") }
        return try write(flattened, to: directory)
    }
}

private typealias FrameState<T> = SwiftUI.State<T>

struct FramePanel: View {
    let name: String
    @ObservedObject private var model = room
    @FrameState private var tab = 0
    @FrameState private var action = "待机"
    @FrameState private var playing = false
    @FrameState private var layers = [URL]()
    @FrameState private var title = ""
    @FrameState private var status = ""
    @FrameState private var busy = false
    @FrameState private var focus: URL?
    private var option: PetOptions { model.opt(name) }
    private var sequence: [String] { option.sequences[action] ?? [] }
    private var actions: [String] {
        let list =
            ["待机"] + gestures + ["行走", "拎起", "打瞌睡", "打哈欠", "左右观察", "落地", "敲笔", "出场"] + option.sequences.keys.sorted()
        return list.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
    private var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var allowed: Bool {
        validLeaf(cleanTitle) && !(styleLabels + ["跟随全局", "夏日", "原图"]).contains(cleanTitle)
            && option.styles[cleanTitle] == nil
    }
    var body: some View {
        Board {
            HStack {
                Text("动画与参考素材").font(.headline)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
            }
            Picker("资源类型", selection: $tab) {
                Text("动作序列").tag(0)
                Text("图层合成").tag(1)
                Text("三视图").tag(2)
            }.labelsHidden().pickerStyle(.segmented)
            Group {
                if tab == 0 { frames } else if tab == 1 { layerControls } else { references }
            }.disabled(busy)
            if !status.isEmpty { Text(status).font(.callout).textSelection(.enabled) }
        }
        .onChange(of: tab) { _, _ in
            playing = false
            if !busy { status = "" }
        }
        .sheet(item: Binding<FrameSelection?>(get: { focus.map { FrameSelection(url: $0) } }, set: { focus = $0?.url }))
        { item in
            VStack(alignment: .leading, spacing: 12) {
                thumbnail(item.url, limit: 1500).frame(width: 600, height: 440)
                HStack {
                    Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                    Spacer()
                    Button("关闭") { focus = nil }.keyboardShortcut(.cancelAction)
                }
            }.padding(18)
        }
    }
    private struct FrameSelection: Identifiable {
        let url: URL
        var id: URL { url }
    }
    @ViewBuilder private func thumbnail(_ file: URL, limit: Int = 224) -> some View {
        if let image = FrameAssets.preview(file, limit: limit) {
            Image(decorative: image, scale: 1).resizable().scaledToFit()
        } else {
            Label("图像失效", systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
        }
    }
    private var frames: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Picker("动作", selection: $action) { ForEach(actions, id: \.self) { Text($0) } }.frame(maxWidth: 180)
                    .onChange(of: action) { _, _ in
                        playing = false
                        status = ""
                    }
                Spacer()
                Button(sequence.isEmpty ? "导入序列…" : "替换序列…") { importFrames() }
            }
            Text("按文件名自然排序。可选 2–180 张同尺寸图片或多帧 GIF / APNG。循环每秒 10 帧，长边上限 900 像素。").font(.caption).foregroundStyle(
                .secondary)
            if !sequence.isEmpty {
                HStack {
                    Text("\(sequence.count) 帧").font(.caption.monospacedDigit())
                    Button(playing ? "停止预览" : "循环预览") { playing.toggle() }
                    Button("上桌播放") {
                        model.activate([name])
                        model.controller?.pets[name]?.react(
                            action == "待机" ? "" : action, Double(sequence.count) / FrameAssets.rate + 1, 6)
                    }
                    Spacer()
                    Button("解除绑定") {
                        playing = false
                        bind([])
                    }
                }
                if playing {
                    ClipPreview(name: name, files: sequence).frame(maxWidth: .infinity)
                }
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 9) {
                        ForEach(Array(sequence.enumerated()), id: \.offset) { index, leaf in
                            VStack(spacing: 6) {
                                if let url = FrameAssets.localURL(name, leaf) {
                                    Button {
                                        focus = url
                                    } label: {
                                        thumbnail(url, limit: 144).frame(width: 64, height: 60)
                                    }.buttonStyle(.plain)
                                } else {
                                    Text("缺失").frame(width: 64, height: 60)
                                }
                                HStack(spacing: 4) {
                                    Button {
                                        shift(index, -1)
                                    } label: {
                                        Image(systemName: "chevron.left")
                                    }.disabled(index == 0).accessibilityLabel("向前移一帧")
                                    Text("\(index + 1)").font(.caption2.monospacedDigit())
                                    Button {
                                        shift(index, 1)
                                    } label: {
                                        Image(systemName: "chevron.right")
                                    }.disabled(index == sequence.count - 1).accessibilityLabel("向后移一帧")
                                }.buttonStyle(.plain)
                            }.padding(5).background(
                                Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }.frame(height: 110)
            }
        }
    }
    private func bind(_ files: [String]) {
        model.prefs.options[name]?.sequences[action] = files.isEmpty ? nil : files
        model.save()
        model.controller?.pets[name]?.reload()
        status = files.isEmpty ? "已解除绑定，素材副本仍留在角色包内。" : "已保存 \(files.count) 帧。"
    }
    private func shift(_ index: Int, _ offset: Int) {
        var files = sequence
        guard files.indices.contains(index), files.indices.contains(index + offset) else { return }
        files.swapAt(index, index + offset)
        bind(files)
    }
    private func importFrames() {
        let picked = select(types: [.png, .gif, .jpeg, .webP, .heic, .tiff])
        guard !picked.isEmpty else { return }
        let target = name
        let event = action
        process("正在逐帧解码…", work: { try FrameAssets.sequence(picked, in: Kits.ensure(target)) }) { leaves in
            model.prefs.options[target]?.sequences[event] = leaves
            model.controller?.pets[target]?.reload()
            status = "已绑定「\(event)」的 \(leaves.count) 帧。原素材保留。"
        }
    }
    private var layerControls: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("请选同一画布上的透明 PNG，长边不超过 4096 像素。第一张在最底层，最后一张在最上层。保存的是静态外观。").font(.caption).foregroundStyle(.secondary)
            Button("添加 PNG 图层…") {
                let picked = select(types: [.png])
                guard layers.count + picked.count <= 32 else {
                    status = "每次最多合成 32 层。"
                    return
                }
                layers += picked.sorted {
                    $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
                }
            }
            if !layers.isEmpty {
                ForEach(Array(layers.enumerated()), id: \.offset) { i, file in
                    HStack {
                        Text("\(i + 1)").font(.caption.monospacedDigit())
                        Button {
                            focus = file
                        } label: {
                            thumbnail(file, limit: 92).frame(width: 40, height: 38)
                        }.buttonStyle(.plain)
                        Text(file.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button {
                            layers.swapAt(i, i - 1)
                        } label: {
                            Image(systemName: "arrow.up")
                        }.disabled(i == 0).accessibilityLabel("移向底层")
                        Button {
                            layers.swapAt(i, i + 1)
                        } label: {
                            Image(systemName: "arrow.down")
                        }.disabled(i == layers.count - 1).accessibilityLabel("移向顶层")
                        Button {
                            layers.remove(at: i)
                        } label: {
                            Image(systemName: "minus.circle")
                        }.accessibilityLabel("移出图层")
                    }
                }
                HStack {
                    TextField("新的外观名称", text: $title)
                    Button("合成并使用") {
                        let files = layers
                        let target = name
                        let key = cleanTitle
                        process("正在合成静态外观…", work: { try FrameAssets.composite(files, in: Kits.ensure(target)) }) {
                            leaf in
                            model.prefs.options[target]?.styles[key] = leaf
                            model.prefs.options[target]?.style = key
                            model.controller?.rebuild()
                            status = "已将「\(key)」保存为静态外观。"
                            title = ""
                        }
                    }.disabled(!allowed || layers.count < 2)
                }
                Text("请使用未占用的名称。草稿只保留到离开本页，原图层不会被覆盖。").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private var references: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("点击缩略图查看参考。三视图不会自动生成动作、分层或骨骼绑定。").font(.caption).foregroundStyle(.secondary)
            let available = FrameAssets.directions.compactMap { direction -> (String, URL)? in
                guard option.referenceViews[direction] == nil, let file = FrameAssets.supplied(name, side: direction)
                else { return nil }
                return (direction, file)
            }
            if !available.isEmpty {
                HStack {
                    Text("素材目录原图只读，导出前可复制到角色包。").font(.caption)
                    Spacer()
                    Button("收进角色包") {
                        let target = name
                        process(
                            "正在复制参考图…",
                            work: {
                                let dir = try Kits.ensure(target)
                                return try available.map { ($0.0, try Kits.image($0.1, under: dir)) }
                            }
                        ) { copied in
                            for (side, leaf) in copied { model.prefs.options[target]?.referenceViews[side] = leaf }
                            status = "已复制 \(copied.count) 张参考图。"
                        }
                    }
                }
            }
            HStack(alignment: .top, spacing: 9) {
                ForEach(FrameAssets.directions, id: \.self) { side in
                    VStack(spacing: 8) {
                        Text(side).fontWeight(.medium)
                        let ref = option.referenceViews[side].flatMap { FrameAssets.localURL(name, $0) }
                        if let url = ref ?? available.first(where: { $0.0 == side })?.1 {
                            Button {
                                focus = url
                            } label: {
                                thumbnail(url).frame(maxWidth: .infinity).frame(height: 88)
                            }.buttonStyle(.plain)
                        } else {
                            Text(option.referenceViews[side] == nil ? "未导入" : "文件缺失").foregroundStyle(.secondary).frame(
                                maxWidth: .infinity
                            ).frame(height: 88)
                        }
                        Button(option.referenceViews[side] == nil ? "导入…" : "替换…") { importReference(side) }
                        if option.referenceViews[side] != nil {
                            Button("移除关联") {
                                model.prefs.options[name]?.referenceViews[side] = nil
                                model.save()
                                status = "参考图文件已保留。"
                            }.buttonStyle(.plain).font(.caption)
                        } else if available.contains(where: { $0.0 == side }) {
                            Text("原图只读").font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(9).frame(maxWidth: .infinity).background(
                        Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
    }
    private func importReference(_ side: String) {
        guard let file = select(types: [.png, .jpeg, .webP, .heic, .tiff], many: false).first else { return }
        let target = name
        process(
            "正在验证图片…",
            work: {
                guard FrameAssets.preview(file) != nil else { throw KitError("无法读取参考图。") }
                return try Kits.image(file, under: Kits.ensure(target))
            }
        ) { leaf in
            model.prefs.options[target]?.referenceViews[side] = leaf
            status = "已保存\(side)参考图。"
        }
    }
    private func select(types: [UTType], many: Bool = true) -> [URL] {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = many
        panel.prompt = "选择素材"
        return panel.runModal() == .OK ? panel.urls : []
    }
    private func process<T>(_ text: String, work: @escaping () throws -> T, then change: @escaping (T) -> Void) {
        guard !busy, validLeaf(name) else { return }
        busy = true
        playing = false
        status = text
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try work() }
            DispatchQueue.main.async {
                busy = false
                switch result {
                case .success(let value):
                    change(value)
                    model.save()
                case .failure(let error):
                    status = error.localizedDescription
                }
            }
        }
    }
}

private struct ClipPreview: View {
    let name: String
    let files: [String]
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1 / FrameAssets.rate)) { tick in
            let index = Int(tick.date.timeIntervalSinceReferenceDate * FrameAssets.rate) % max(1, files.count)
            if files.indices.contains(index), let source = FrameAssets.localURL(name, files[index]),
                let img = FrameAssets.preview(source, limit: 290)
            {
                Image(decorative: img, scale: 1).resizable().scaledToFit().frame(height: 130)
            } else {
                Text("第 \(index + 1) 帧不可用")
            }
        }
    }
}
