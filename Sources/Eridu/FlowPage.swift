import SwiftUI
import UniformTypeIdentifiers

private typealias FlowState<T> = SwiftUI.State<T>

private struct FlowCard<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(15)
            .background(Color.primary.opacity(0.038), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.primary.opacity(0.08)))
    }
}
private let flowColors: [Color] = [.green, .blue, .orange, .teal, .pink, .purple]
private let flowActions = ["开心", "害羞", "惊讶", "得意", "挥手", "跳跃", "专注", "文件", "睡觉", "成功", "失败"]
private let flowVoices = ["休息", "工作", "文件接收", "学习完成", "随机", "点击", "开心", "讨厌"]

private struct FlowParams: View {
    @Binding var n: FlowNode
    @ObservedObject var hub = FlowHub.shared
    private var op: FlowOp { n.op }
    private var formats: [String] {
        if n.id == hub.quick.id && op == .office
            && hub.inputs.contains(where: { ["ppt", "pptx", "odp", "xls", "xlsx", "ods", "csv"].contains($0.flowExt) })
        {
            return ["pdf"]
        }
        return op.formats
    }
    private var labels: [String] { op == .action ? flowActions : flowVoices }
    private func number(_ label: String, _ value: Binding<Int>) -> some View {
        HStack(spacing: 5) {
            Text(label).foregroundStyle(.secondary)
            TextField("0", value: value, format: .number.grouping(.never)).frame(width: 70).monospacedDigit()
        }
    }
    private var common: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !op.formats.isEmpty {
                HStack {
                    Picker(op == .sort ? "排序方式" : op == .pages ? "范围" : "输出格式", selection: $n.format) {
                        ForEach(formats, id: \.self) { format in Text(format.uppercased()).tag(format) }
                    }.frame(maxWidth: 230)
                    if [.image, .correct, .raster, .compress, .stitch].contains(op) {
                        number("最长边 px", $n.width)
                    }
                }
            }
            if [.pdf, .archive, .rename, .folder, .copy, .notice, .preview, .confirm, .prompt].contains(op) {
                TextField([.notice, .preview, .confirm, .prompt].contains(op) ? "提示文字" : "输出名称，不含扩展名", text: $n.text)
                HStack {
                    Menu("插入变量") {
                        ForEach(
                            [
                                "原文件名", "扩展名", "当前日期", "当前时间", "序号", "文件数量", "文件类型", "输出目录", "自定义名称", "当前角色", "任务名称",
                                "年", "月", "日",
                            ], id: \.self
                        ) { value in
                            Button("{\(value)}") { n.text += "{\(value)}" }
                        }
                    }.fixedSize()
                    if op == .rename { Toggle("按处理日期建目录", isOn: $n.byDate) }
                    if [.pdf, .archive, .rename, .folder, .copy].contains(op) {
                        Text("重名自动编号").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if op == .office { Text("幻灯片与表格只支持 PDF。字体、公式和分页可能变化，请在提交前预览核对。").foregroundStyle(.orange).font(.callout) }
            if op == .action || op == .voice {
                Picker(op.rawValue, selection: $n.text) { ForEach(labels, id: \.self) { Text($0).tag($0) } }.frame(
                    maxWidth: 260)
            }
        }
    }
    private var imageParams: some View {
        VStack(alignment: .leading, spacing: 8) {
            if [.image, .correct, .stitch, .compress, .raster].contains(op) {
                if ["jpg", "heic", "avif", "webp"].contains(n.format) || op == .compress {
                    HStack {
                        Text("质量")
                        Slider(value: $n.quality, in: 1...100, step: 1).frame(maxWidth: 280)
                        Text("\(Int(max(0,min(n.quality,100))))%").monospacedDigit()
                    }
                }
                if op == .compress {
                    number("页面最长边 px", $n.width)
                    Text("压缩会栅格化页面，文字将无法直接选择，批注可能丢失。").foregroundStyle(.orange).font(.callout)
                } else {
                    Text("尺寸填 0 保留原尺寸，超长图片上限 12000 px。多帧图片只用第一帧。").font(.caption).foregroundStyle(.secondary)
                }
            }
            if [.image, .correct, .pages].contains(op) {
                HStack {
                    Picker("顺时针旋转", selection: $n.rotation) {
                        ForEach([0, 90, 180, 270], id: \.self) { Text("\($0)°").tag($0) }
                    }.frame(maxWidth: 175)
                    Stepper("四边各裁 \(n.crop)%", value: $n.crop, in: 0...40)
                }
                if op != .pages {
                    HStack {
                        Toggle("仅裁纯白边", isOn: $n.trim)
                        Toggle("增强文字", isOn: $n.enhance)
                        Toggle("纸张纠偏", isOn: $n.rectify)
                    }
                    if n.rectify || n.crop > 0 {
                        Text("自动判断可能偏移。请对照原图检查题号与手写边缘。").font(.callout).foregroundStyle(.orange)
                    }
                }
            }
            if op == .pdf {
                HStack {
                    Toggle("适配竖向 A4", isOn: $n.a4)
                    Toggle("页脚显示文件名与页码", isOn: $n.footer)
                }
                Text("混合输入图片和 PDF，按列表顺序合并。表单、书签和批注可能丢失。").font(.caption).foregroundStyle(.secondary)
            }
            if [.pages, .extract, .split, .raster, .ocr].contains(op) {
                TextField("PDF 页码，如 3,1-2,5，留空处理全部", text: $n.pageList)
                if op == .ocr { Text("本地识别简体中文与英文。手写字和公式请逐项检查。").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
    private var mediaParams: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("起点（秒）")
                TextField("0", value: $n.start, format: .number).frame(width: 72)
                if op != .frame {
                    Text("时长（秒）")
                    TextField("0", value: $n.seconds, format: .number).frame(width: 72)
                    Text("0 到结尾").font(.caption).foregroundStyle(.secondary)
                }
            }
            if op == .video {
                Picker("高度", selection: $n.width) {
                    Text("原尺寸").tag(0)
                    Text("720p").tag(720)
                    Text("1080p").tag(1080)
                    Text("2160p").tag(2160)
                }.pickerStyle(.segmented)
                HStack {
                    number("目标 MB", $n.targetMB)
                    number("码率 kb/s", $n.kbps)
                    number("帧率", $n.fps)
                }
                if let first = hub.inputs.first, let meta = hub.media[first], n.targetMB > 0 {
                    Text("首项建议视频码率约 \(meta.suggested(n)) kb/s，含音轨预留。实际大小会随画面变化。").foregroundStyle(.secondary).font(
                        .caption)
                }
                Text("目标体积优先于码率。填 0 自动选择。较小视频不放大。").foregroundStyle(.secondary).font(.caption)
            } else if op == .gif {
                HStack {
                    number("宽度 px", $n.width)
                    number("帧率", $n.fps)
                }
            } else if op == .audio {
                HStack {
                    if !["wav", "flac"].contains(n.format) { number("码率 kb/s", $n.kbps) }
                    number("采样率 Hz", $n.audioRate)
                    number("音量 %", $n.volume)
                }
                Text("码率和采样率填 0 使用编码器默认值。OGG 使用 Opus。").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            common
            if [.audio, .gif, .frame, .video].contains(op) { mediaParams }
            if [.image, .correct, .stitch, .pdf, .pages, .compress, .raster, .extract, .split, .ocr].contains(op) {
                imageParams
            }
        }.textFieldStyle(.roundedBorder)
    }
}

private struct FlowCondition: View {
    @Binding var n: FlowNode
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Picker("满足", selection: $n.field) {
                    ForEach(FlowField.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.frame(maxWidth: 170)
                if n.field != .all {
                    Picker("", selection: $n.comparison) {
                        ForEach(FlowCompare.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.labelsHidden().frame(width: 100)
                    if n.field == .kind || n.field == .direction {
                        Picker("", selection: $n.value) {
                            Text("请选择").tag("")
                            ForEach(
                                n.field == .kind ? FlowKind.allCases.map(\.rawValue) : ["横向", "纵向", "方形"], id: \.self
                            ) { Text($0).tag($0) }
                        }.labelsHidden().frame(width: 110)
                    } else {
                        TextField("比较值", text: $n.value).textFieldStyle(.roundedBorder)
                    }
                }
            }
            Text(n.op == .filter ? "仅匹配项进入下一步。" : "匹配项执行本步骤，其余文件直接进入下一步。").font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct FlowRecipeEditor: View {
    @ObservedObject var hub = FlowHub.shared
    @Binding var recipe: FlowRecipe
    @FlowState var expanded: UUID?
    @FlowState var options = false
    @FlowState var palette = false
    let icons = [
        "doc.text.viewfinder", "person.and.background.dotted", "atom", "film", "photo.stack", "rectangle.dashed",
        "shippingbox", "books.vertical", "square.stack.3d.up", "wand.and.stars", "folder", "star", "calendar", "pencil",
    ]
    private func insert(_ op: FlowOp, at i: Int) {
        guard recipe.nodes.count < 200 else {
            hub.message = "每套工作流最多 200 个步骤"
            return
        }
        let n = FlowNode(op)
        recipe.nodes.insert(n, at: max(0, min(recipe.nodes.count, i)))
        expanded = n.id
    }
    private func drop(_ items: [String], at index: Int) -> Bool {
        guard let value = items.first else { return false }
        if value.hasPrefix("新增步骤/"), let op = FlowOp(rawValue: String(value.dropFirst(5))), op.missing == nil {
            insert(op, at: index)
            return true
        }
        if let id = UUID(uuidString: value), let old = recipe.nodes.firstIndex(where: { $0.id == id }) {
            recipe.nodes.move(fromOffsets: [old], toOffset: min(recipe.nodes.count, max(0, index)))
            return true
        }
        return false
    }
    private var automation: some View {
        let rule = hub.trigger(recipe.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker(
                    "快捷键",
                    selection: Binding(
                        get: { rule.slot },
                        set: {
                            var t = rule
                            t.slot = $0
                            hub.update(t)
                        })
                ) {
                    Text("关闭").tag(0)
                    ForEach(1...9, id: \.self) { slot in Text("⌃⌥⇧\(slot)").tag(slot) }
                }.frame(maxWidth: 170)
                Button("选择监控目录") { hub.pickFolder(recipe.id) }
                if rule.folder != nil {
                    Button("关闭监控") {
                        var t = rule
                        t.folder = nil
                        hub.update(t)
                    }
                }
            }
            if let folder = rule.folder {
                Text(folder.path).font(.caption).lineLimit(1).truncationMode(.middle)
                Picker(
                    "自动运行",
                    selection: Binding(
                        get: { rule.interval },
                        set: {
                            var t = rule
                            t.interval = $0
                            hub.update(t)
                        })
                ) {
                    Text("新增或修改文件").tag(0)
                    ForEach([15, 30, 60, 180, 720, 1440], id: \.self) { n in Text("每 \(n) 分钟处理全部").tag(n) }
                }
                Text("每 30 秒查看第一层普通文件，仅在运行时生效。请使用专用目录。").font(.caption).foregroundStyle(.orange)
            }
        }
    }
    private var metadata: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                TextField("名称", text: $recipe.name)
                TextField("分类", text: $recipe.category).frame(width: 105)
                Picker("", selection: $recipe.icon) {
                    ForEach(icons, id: \.self) { icon in Image(systemName: icon).tag(icon) }
                }.labelsHidden().frame(width: 60)
            }
            TextField("简短说明", text: $recipe.note)
            HStack {
                ForEach(flowColors.indices, id: \.self) { i in
                    Button {
                        recipe.color = i
                    } label: {
                        Circle().fill(flowColors[i]).frame(width: 18, height: 18)
                            .overlay {
                                if recipe.color == i {
                                    Image(systemName: "checkmark").foregroundStyle(.white).font(.caption.bold())
                                }
                            }
                    }.buttonStyle(.plain)
                }
                Spacer()
                Toggle("收藏", isOn: $recipe.favorite)
                Toggle("固定到菜单", isOn: $recipe.pinned)
            }
            Divider()
            automation
        }.textFieldStyle(.roundedBorder)
    }
    private var choices: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 142), spacing: 7)], alignment: .leading, spacing: 7) {
            ForEach(FlowOp.allCases.filter { $0.missing == nil }) { op in
                Button {
                    insert(op, at: recipe.nodes.count)
                } label: {
                    Label(op.rawValue, systemImage: op.symbol).font(.callout).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(6)
                        .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
                }.buttonStyle(.plain).draggable("新增步骤/" + op.rawValue)
            }
        }
    }
    /// The same recipe can be open in the control center and detached editor.
    /// Look up IDs on every read and write so an old TextField cannot edit a new row.
    private func binding(_ snapshot: FlowNode) -> Binding<FlowNode> {
        Binding(
            get: { recipe.nodes.first { $0.id == snapshot.id } ?? snapshot },
            set: { updated in
                guard let i = recipe.nodes.firstIndex(where: { $0.id == snapshot.id }) else { return }
                do {
                    try updated.validateBounds()
                    recipe.nodes[i] = updated
                } catch { hub.message = error.localizedDescription }
            })
    }
    private func shift(_ id: UUID, _ delta: Int) {
        guard let i = recipe.nodes.firstIndex(where: { $0.id == id }), recipe.nodes.indices.contains(i + delta) else {
            return
        }
        recipe.nodes.swapAt(i, i + delta)
    }
    private func row(_ node: Binding<FlowNode>, _ i: Int) -> some View {
        let current = node.wrappedValue
        let id = current.id
        let isOpen = expanded == id
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Image(systemName: "line.3.horizontal").foregroundStyle(.secondary).draggable(id.uuidString)
                Text(String(format: "%02d", i + 1)).font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(
                    .secondary)
                Toggle("", isOn: node.enabled).labelsHidden().toggleStyle(.checkbox)
                Button {
                    expanded = isOpen ? nil : id
                } label: {
                    HStack {
                        Image(systemName: current.op.symbol)
                        Text(current.op.rawValue).fontWeight(.medium).lineLimit(1)
                        if !current.format.isEmpty {
                            Text(current.format.uppercased()).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if current.field != .all {
                            Image(systemName: "arrow.triangle.branch").help(
                                current.field.rawValue + current.comparison.rawValue + current.value)
                        }
                        Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.caption)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                Button {
                    shift(id, -1)
                } label: {
                    Image(systemName: "arrow.up")
                }.disabled(i == 0)
                Button {
                    shift(id, 1)
                } label: {
                    Image(systemName: "arrow.down")
                }.disabled(i + 1 >= recipe.nodes.count)
                Button {
                    recipe.nodes.removeAll { $0.id == id }
                } label: {
                    Image(systemName: "xmark")
                }.help("移除步骤")
            }.buttonStyle(.borderless)
            if let missing = current.op.missing { Text(missing).foregroundStyle(.orange) }
            if isOpen {
                Divider()
                if current.op != .load { FlowCondition(n: node) }
                FlowParams(n: node)
                Button("用输入文件测试这一步") {
                    var test = current
                    test.enabled = true
                    hub.enqueue(FlowRecipe("单步测试 · " + current.op.rawValue, "", "", [test]), test: true)
                }.disabled(hub.inputs.isEmpty || current.op.missing != nil)
            }
        }
        .padding(10)
        .background(Color.primary.opacity(isOpen ? 0.065 : 0.035), in: RoundedRectangle(cornerRadius: 8))
        .opacity(current.enabled || isOpen ? 1 : 0.6)
        .dropDestination(for: String.self) { values, _ in drop(values, at: i) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: recipe.icon).font(.title2).foregroundStyle(
                    flowColors.indices.contains(recipe.color) ? flowColors[recipe.color] : .accentColor)
                Text(recipe.name).font(.title3.bold())
                Spacer()
                Button(options ? "收起设置" : "名称与触发") { options.toggle() }
                Button("另存为") { hub.saveRecipe(recipe) }
                Menu {
                    Button("导出 JSON") { hub.export(recipe) }
                    Button("删除工作流", role: .destructive) { hub.remove(recipe) }
                } label: {
                    Image(systemName: "ellipsis")
                }.fixedSize()
            }
            if options { metadata } else { Text(recipe.note).foregroundStyle(.secondary).font(.callout) }
            HStack {
                Text("步骤 · \(recipe.nodes.filter(\.enabled).count) 项启用").font(.headline)
                Spacer()
                Button(palette ? "关闭节点库" : "展开节点库") { palette.toggle() }
                Menu("添加步骤") {
                    ForEach(["整理", "图像", "文档", "媒体与压缩", "交互"], id: \.self) { family in
                        Menu(family) {
                            ForEach(FlowOp.allCases.filter { $0.family == family && $0.missing == nil }) { op in
                                Button(op.rawValue) { insert(op, at: recipe.nodes.count) }
                            }
                        }
                    }
                }.fixedSize()
            }
            if palette { choices }
            ForEach(Array(recipe.nodes.enumerated()), id: \.element.id) { i, node in
                row(binding(node), i)
            }
            Text("拖动左侧手柄调整顺序，或将节点拖到这里追加。点步骤名称展开条件和参数。")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6).contentShape(Rectangle())
                .dropDestination(for: String.self) { items, _ in drop(items, at: recipe.nodes.count) }
            HStack {
                TextField("自定义名称变量", text: $hub.custom).textFieldStyle(.roundedBorder)
                Button("试运行") { hub.enqueue(recipe, test: true) }.help("输出保存到独立试运行目录，跳过对话与分享")
                Button(hub.isBusy ? "加入队列" : "运行工作流") { hub.enqueue(recipe) }.buttonStyle(.borderedProminent)
            }.disabled(hub.inputs.isEmpty || !recipe.nodes.contains(where: \.enabled))
            Text("编辑自动保存。试运行生成真实文件，跳过确认、分享与清理。").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct FlowPage: View {
    var section: Int
    @ObservedObject private var hub = FlowHub.shared
    @FlowState private var targeted = false
    @FlowState private var seeHistory = false
    @FlowState private var listAll = false
    @FlowState private var showDetails = false
    private var available: [FlowRecipe] {
        hub.settings.recipes.sorted { $0.favorite && !$1.favorite }
    }
    private func iconButton(_ symbol: String, _ hint: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 16) }.help(hint).buttonStyle(.borderless)
    }
    private var input: some View {
        FlowCard {
            HStack {
                Label("输入 · \(hub.inputs.count)", systemImage: "tray.and.arrow.down").font(.headline)
                Spacer()
                Button("粘贴图片或文件") { hub.paste() }
                Button("添加文件") { hub.choose() }
                if !hub.inputs.isEmpty { Button("清空") { hub.inputs = [] } }
            }
            if hub.inputs.isEmpty {
                HStack(spacing: 13) {
                    Image(systemName: "doc.on.doc").font(.title2)
                    Text("拖动文件到这里，或在随身文件站中转入。")
                }.foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 15)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5]))
                            .foregroundStyle(.tertiary))
            } else {
                ForEach(Array(hub.inputs.prefix(listAll ? hub.inputs.count : 4).enumerated()), id: \.offset) {
                    index, url in
                    HStack {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.secondary).draggable("输入/\(index)")
                        Text("\(index+1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 22)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle).help(url.path)
                            if let media = hub.media[url] {
                                Text(media.summary).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Text(url.hasDirectoryPath ? "文件夹" : flowBytes(url.flowSize)).font(.caption).foregroundStyle(
                            .secondary)
                        if url.flowKind == .image { iconButton("pencil.tip", "标注图片副本") { hub.markup(url) } }
                        iconButton("eye", "预览") { hub.preview(url) }
                        iconButton("arrow.up", "上移") {
                            if index > 0, hub.inputs.indices.contains(index), hub.inputs[index] == url {
                                hub.inputs.swapAt(index, index - 1)
                            }
                        }.disabled(index == 0)
                        iconButton("arrow.down", "下移") {
                            if index + 1 < hub.inputs.count, hub.inputs[index] == url {
                                hub.inputs.swapAt(index, index + 1)
                            }
                        }.disabled(index + 1 >= hub.inputs.count)
                        iconButton("xmark", "移除此项") {
                            if hub.inputs.indices.contains(index), hub.inputs[index] == url {
                                hub.inputs.remove(at: index)
                            }
                        }
                    }.contentShape(Rectangle())
                        .dropDestination(for: String.self) { items, point in
                            guard let text = items.first, text.hasPrefix("输入/"), let i = Int(text.dropFirst(3)),
                                hub.inputs.indices.contains(i), hub.inputs.indices.contains(index),
                                hub.inputs[index] == url
                            else { return false }
                            hub.inputs.move(fromOffsets: [i], toOffset: index + (i < index ? 1 : 0))
                            return true
                        }
                }
                if hub.inputs.count > 4 { Button(listAll ? "收起" : "显示全部 \(hub.inputs.count) 项") { listAll.toggle() } }
            }
            Divider()
            HStack {
                Text("输出").foregroundStyle(.secondary)
                Text(hub.destination.path).lineLimit(1).truncationMode(.middle).font(.caption).help(
                    hub.destination.path)
                Spacer()
                iconButton("folder", "打开目录") { hub.revealDestination() }
                Button("选择目录") { hub.chooseDestination() }
                if hub.settings.destination != nil { Button("默认") { hub.settings.destination = nil } }
            }
        }.overlay {
            if targeted {
                RoundedRectangle(cornerRadius: 13).strokeBorder(Color.accentColor, lineWidth: 2).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { files, _ in
            hub.add(files)
            return true
        } isTargeted: {
            targeted = $0
        }
    }
    private var conversion: some View {
        FlowCard {
            HStack {
                Label("转换工具", systemImage: "arrow.triangle.2.circlepath").font(.headline)
                Spacer()
                Picker("", selection: Binding(get: { hub.quick.op }, set: { hub.quick = FlowNode($0) })) {
                    ForEach(FlowOp.choices(hub.inputs)) { op in Text(op.rawValue).tag(op) }
                }.labelsHidden().frame(width: 210)
            }
            FlowParams(n: $hub.quick)
            HStack {
                if !hub.inputs.isEmpty {
                    Text("建议 · " + FlowOp.suggest(hub.inputs).rawValue).foregroundStyle(.secondary).font(.callout)
                }
                Spacer()
                Button(hub.isBusy ? "加入队列" : "开始处理") {
                    let op = hub.quick
                    hub.enqueue(FlowRecipe(op.op.rawValue, op.op.symbol, "", [op]))
                }.buttonStyle(.borderedProminent).disabled(hub.inputs.isEmpty)
            }
        }
    }
    private var workflows: some View {
        FlowCard {
            HStack {
                Picker("工作流", selection: $hub.selected) {
                    if hub.settings.recipes.isEmpty { Text("暂无工作流").tag(nil as UUID?) }
                    ForEach(available) { item in
                        Text((item.favorite ? "★ " : "") + item.category + " · " + item.name).tag(Optional(item.id))
                    }
                }
                Button("新建") { hub.saveRecipe(FlowRecipe("新的工作流")) }
                Button("导入") { hub.importRecipe() }
                Menu {
                    ForEach(FlowRecipe.presets()) { recipe in
                        Button(recipe.name) { hub.saveRecipe(recipe) }
                    }
                } label: {
                    Image(systemName: "square.and.arrow.down.on.square")
                }.help("从出厂模板另存为").fixedSize()
            }
            Divider()
            if let item = hub.activeRecipe {
                FlowRecipeEditor(
                    recipe: Binding(
                        get: {
                            hub.settings.recipes.first(where: { $0.id == item.id }) ?? item
                        },
                        set: { new in
                            guard let i = hub.settings.recipes.firstIndex(where: { $0.id == item.id }) else { return }
                            guard new.name.count < 512, new.category.count <= 512, new.note.count <= 8192 else {
                                hub.message = "名称、分类或说明过长"
                                return
                            }
                            hub.settings.recipes[i] = new
                        })
                ).id(item.id)
            }
        }
    }
    private var queue: some View {
        FlowCard {
            HStack {
                Label("任务与结果", systemImage: "list.bullet.rectangle").font(.headline)
                Spacer()
                Toggle("允许两项并行", isOn: Binding(get: { hub.parallel }, set: { hub.setParallel($0) }))
                    .toggleStyle(.checkbox)
                    .help("按顺序启动。最多一项高负载转换，目录、清理和移动任务单独执行。低电量模式或系统过热时暂停新增并行任务。")
                if hub.active.isEmpty && hub.last != nil { Button("重新运行") { hub.retry() } }
            }
            ForEach(hub.active) { job in
                HStack {
                    ProgressView().controlSize(.small)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(job.request.recipe.name).lineLimit(1)
                        Text((job.paused ? "已请求在检查点暂停 · " : "") + job.status)
                            .font(.caption).lineLimit(2).textSelection(.enabled)
                    }
                    Spacer()
                    Button(job.paused ? "恢复" : "暂停") { hub.pause(job.id) }.disabled(job.gate.cancelled)
                    Button("取消") { hub.cancel(job.id) }.disabled(job.gate.cancelled)
                }
            }
            if hub.active.isEmpty {
                Text(hub.last == nil && !hub.inputs.isEmpty ? "已就绪 · 任务将在后台处理" : hub.status)
                    .font(.callout).textSelection(.enabled)
            }
            ForEach(hub.queue) { item in
                HStack {
                    Text("排队 · \(item.recipe.name) · \(item.files.count) 项").foregroundStyle(.secondary)
                    Spacer()
                    Button("移除") {
                        hub.queue.removeAll { $0.id == item.id }
                        hub.startPending()
                    }
                }
            }
            if !hub.output.isEmpty {
                ForEach(Array(hub.output.prefix(10).enumerated()), id: \.offset) { _, file in
                    HStack {
                        Image(systemName: "doc").foregroundStyle(.secondary)
                        Text(file.lastPathComponent).lineLimit(1).truncationMode(.middle).help(file.path)
                        Spacer()
                        Text(flowBytes(file.flowSize)).font(.caption).foregroundStyle(.secondary)
                        iconButton("eye", "预览") { hub.preview(file) }
                        iconButton("folder", "在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                        iconButton("arrow.up.right.square", "打开") { NSWorkspace.shared.open(file) }
                    }.onDrag { NSItemProvider(object: file as NSURL) }
                }
                if hub.output.count > 10 { Text("其余 \(hub.output.count-10) 项可在输出目录中查看。").font(.caption) }
                HStack {
                    Button("作为下一次输入") { hub.inputs = hub.output }
                    Button("复制全部") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.writeObjects(hub.output as [NSURL])
                    }
                    Button("分享") { hub.onShare(hub.output) }
                    Spacer()
                    Button("另存副本") {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.canCreateDirectories = true
                        guard panel.runModal() == .OK, let dir = panel.url else { return }
                        let r = FlowRecipe("另存副本", "doc.on.doc", "", [FlowNode(.copy)])
                        hub.queue.append(
                            FlowRequest(
                                recipe: r, files: hub.output, destination: dir, actor: hub.actorName, custom: ""))
                        hub.startPending()
                    }
                }
            }
            if !hub.report.isEmpty {
                DisclosureGroup("当前日志", isExpanded: $showDetails) {
                    Text(hub.report.joined(separator: "\n")).font(.caption.monospaced()).textSelection(.enabled).frame(
                        maxWidth: .infinity, alignment: .leading)
                }
            }
            if !hub.records.isEmpty {
                DisclosureGroup("执行历史 · \(hub.records.count)", isExpanded: $seeHistory) {
                    ForEach(hub.records) { record in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(record.date.formatted()) · \(record.title)")
                                Text(record.status).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                            }
                            Spacer()
                            if hub.canRetry(record.id) { Button("重试") { hub.retry(record.id) } }
                            Button("查看") {
                                hub.report = record.details
                                hub.status = record.status
                                hub.output = record.results
                                showDetails = true
                            }.disabled(hub.isBusy)
                        }.padding(.vertical, 5)
                    }
                }
            }
        }
    }
    private var engines: some View {
        VStack(alignment: .leading, spacing: 12) {
            FlowCard {
                HStack {
                    Label("系统组件", systemImage: "apple.logo").font(.headline)
                    Spacer()
                    Text(ProcessInfo.processInfo.operatingSystemVersionString).foregroundStyle(.secondary)
                }
                Text("PDFKit、Core Graphics、ImageIO、Core Image 与 Vision 随系统更新。")
                Text("图像输出 · " + FlowTools.imageFormats.filter { $0 != "webp" }.joined(separator: " / ").uppercased())
                    .foregroundStyle(.secondary)
            }
            ForEach(hub.components) { item in
                FlowCard {
                    HStack {
                        Image(systemName: item.path.isEmpty ? "circle.dashed" : "checkmark.circle.fill")
                            .foregroundStyle(item.path.isEmpty ? Color.secondary : Color.green)
                        Text(item.id).font(.headline)
                        Spacer()
                        Text(item.space).font(.caption).foregroundStyle(.secondary)
                        if !item.link.isEmpty, let link = URL(string: item.link) { Link("安装与更新 ↗", destination: link) }
                    }
                    Text(item.version).font(.callout.monospaced()).textSelection(.enabled)
                    Text(item.formats).font(.callout).foregroundStyle(.secondary)
                    if !item.path.isEmpty {
                        Text(item.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
            }
            Text("体积按工具可执行文件计算，LibreOffice 计入整个应用包。其他工具的共享库另计。").font(.caption).foregroundStyle(.secondary)
        }.onAppear { if hub.components.isEmpty { hub.scan() } }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(
                    section == 0 ? "本机处理 · 每次都生成新文件" : section == 1 ? "按顺序执行 · 点击步骤编辑参数与条件" : "检测系统组件与本地命令行工具",
                    systemImage: section == 1 ? "point.3.connected.trianglepath.dotted" : "internaldrive"
                ).foregroundStyle(.secondary)
                Spacer()
                if section == 1 { Button("独立编辑窗口") { hub.openEditor() } }
                if section == 2 { Button(hub.scanning ? "检测中…" : "重新检测") { hub.scan() }.disabled(hub.scanning) }
            }
            if !hub.message.isEmpty {
                HStack {
                    Text(hub.message).font(.callout).textSelection(.enabled)
                    Spacer()
                    iconButton("xmark", "收起") { hub.message = "" }
                }
                .padding(9).background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if section == 2 {
                        engines
                    } else {
                        if hub.isBusy || hub.last != nil { queue }
                        input
                        if section == 0 { conversion } else { workflows }
                        if !hub.isBusy && hub.last == nil { queue }
                    }
                }.padding(.trailing, 4).padding(.bottom, 20)
            }
        }
    }
}
