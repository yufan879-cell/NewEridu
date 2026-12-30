import Darwin
import ServiceManagement
import SwiftUI

struct SettingsContent: View {
    @ObservedObject var r = room
    @LocalRoomState var login = SMAppService.mainApp.status == .enabled
    var n: String { r.edit }
    var body: some View {
        switch r.page {
        case .looks: Appearance(name: n)
        case .motion: Actions(name: n)
        case .gallery: gallery
        case .team: team
        case .keys: hotkeys
        default: general
        }
    }
    var general: some View {
        Group {
            Board {
                HStack {
                    Label("本地 AI",systemImage:"cpu").font(.headline)
                    Spacer()
                    Button("管理模型与记忆") { r.open(.localAI) }
                    Button("AI 陪伴") { r.open(.ai) }
                }
                Divider()
                Text("个人资料").font(.headline)
                TextField("姓名", text: $r.prefs.address)
                TextField("生日 · 月-日", text: $r.prefs.birthday, prompt: Text("例如 05-16"))
                Toggle("启动时用原创气泡问候", isOn: $r.prefs.greeting)
                ForEach(r.prefs.order, id: \.self) { name in
                    HStack {
                        Text(r.display(name)).frame(width: 80, alignment: .leading)
                        TextField("称呼", text: r.bind(name, \.salutation))
                        Menu("常用") {
                            ForEach(Array(Set(["搭档", "朋友", "绳匠", "亲爱的绳匠", r.prefs.address])).sorted(), id: \.self) { v in
                                Button(v) { r.prefs.options[name]?.salutation = v }
                            }
                        }.frame(width: 76)
                    }
                }
            }
            Board {
                Text("桌面与启动").font(.headline)
                Toggle("启动时固定使用 " + r.prefs.main + "，关闭则记住最后的队伍", isOn: $r.prefs.fixedDefault)
                Toggle("登录 Mac 时自动打开", isOn: $login).onChange(of: login) { _, value in
                    guard value != (SMAppService.mainApp.status == .enabled) else { return }
                    do {
                        if value { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    } catch {
                        login = SMAppService.mainApp.status == .enabled
                        r.warning = error.localizedDescription
                    }
                    if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
                }
                Toggle("窗口置顶", isOn: $r.prefs.above).disabled(r.prefs.desktop)
                Toggle("仅在桌面显示", isOn: $r.prefs.desktop)
                Toggle("所有空间均显示", isOn: $r.prefs.spaces)
                Toggle("靠近边缘时吸附", isOn: $r.prefs.snap)
                Toggle("松开后落到桌面底部", isOn: $r.prefs.gravity)
                Toggle("检测到全屏应用时隐藏", isOn: $r.prefs.avoidFull)
                TextField("避让应用", text: $r.prefs.avoidApps, prompt: Text("应用名或 Bundle ID，用逗号分隔"))
                Text("全屏判断仅比较前台窗口尺寸，不截屏。手动隐藏始终优先。").foregroundStyle(.secondary)
                HStack {
                    Button("应用窗口设置") {
                        r.controller?.refresh()
                        r.controller?.avoid()
                    }
                    Button("召回并恢复互动") { r.controller?.recall() }
                    Spacer()
                    Button("退出值班室") { NSApp.terminate(nil) }
                }
            }
        }
    }
    var hotkeys: some View {
        Board {
            Text("全局快捷键").font(.title3.bold())
            Text("只向系统注册下面的按键组合。已被系统或其他程序占用的组合会标红。").foregroundStyle(.secondary)
            ForEach(0..<6, id: \.self) { i in
                HStack {
                    Text(keyTitles[i])
                    Spacer()
                    if r.conflicts.contains(i) { Text("注册冲突").foregroundStyle(.red) }
                    Picker("修饰键", selection: $r.prefs.hotModifiers[i]) {
                        ForEach(modifiers.keys.sorted(), id: \.self) { m in Text(modifiers[m] ?? "").tag(m) }
                    }.labelsHidden().frame(width: 115)
                    Picker("按键", selection: $r.prefs.hotLetters[i]) {
                        ForEach(keyMap.keys.sorted(), id: \.self) { Text($0) }
                    }.labelsHidden().frame(width: 75)
                }.padding(.vertical, 5)
            }
            Button("恢复默认快捷键") {
                r.prefs.hotLetters = RoomSettings().hotLetters
                r.prefs.hotModifiers = RoomSettings().hotModifiers
            }
        }.onChange(of: r.prefs.hotLetters) { _, _ in r.controller?.keys.install() }
            .onChange(of: r.prefs.hotModifiers) { _, _ in r.controller?.keys.install() }
    }
    var gallery: some View {
        let o = r.opt(n)
        let outfit = Wardrobe.choice(n)
        let illustrated = r.style(n) == "原图" && !outfit.staticOnly
        return Group {
            if illustrated {
                DemoBoard(name: n, outfit: outfit, facesOnly: true).id(n + outfit.file)
            }
            Board {
                Label("陪伴记录", systemImage: "clock").font(.headline)
                Text(
                    "初次相遇  \(o.first.formatted(date:.abbreviated,time:.omitted))      陪伴  \(o.seconds/60) 分钟      互动  \(o.touches) 次"
                )
                Divider()
                Text("已发现的彩蛋 · \(o.unlocked.count)").font(.headline)
                if o.unlocked.isEmpty { Text("在同一位置连续轻点 \(o.clicks) 次试试看。").foregroundStyle(.secondary) }
                ForEach(o.unlocked, id: \.self) { item in
                    HStack {
                        Label(item, systemImage: "sparkles")
                        Spacer()
                        Button("重现互动") {
                            if !r.prefs.active.contains(n) { r.activate([n]) }
                            guard let pet = r.controller?.pets[n] else { return }
                            if let look = Wardrobe.collection[n]?.first(where: { item == "衣装 · " + $0.title }) {
                                Wardrobe.wear(n, look.staticOnly ? Wardrobe.collection[n]?.first ?? look : look)
                                pet.wardrobeEvent()
                                return
                            }
                            switch item {
                            case "蜜瓜观察":
                                pet.show(.melon)
                                pet.speak("纹路很整齐。")
                            case "晃动", "绕圈": pet.actWithVoice("晕乎乎", face: true)
                            case "羽毛书签": pet.show(.feather)
                            case "纸上的节奏", "节奏模仿": pet.echo = r.prefs.melody.map { instant + $0 }
                            case "三人交班":
                                r.activate(trio, "三人")
                                r.controller?.link()
                            case "师徒":
                                r.activate(["仪玄", "叶瞬光"], "双人")
                                r.controller?.link()
                            default: pet.egg()
                            }
                        }
                    }
                }
            }
            if r.style(n) == OfficialPrint.style || (r.style(n) == "原图" && outfit.staticOnly) {
                Board {
                    Text("正在展示静态官图。切回二维角色即可预览表情。")
                    Button("切回二维角色") {
                        if let look = outfit.staticOnly ? Wardrobe.collection[n]?.first : outfit {
                            Wardrobe.wear(n, look)
                        }
                    }
                }
            } else if !illustrated {
                Board {
                    Text("表情图鉴").font(.headline)
                    Text("点击表情让角色演示。工坊可以替换单个表情图。").foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 90))]) {
                        ForEach(expressions, id: \.self) { e in
                            Button(e) {
                                if !r.prefs.active.contains(n) { r.activate([n]) }
                                r.prefs.options[n]?.face = e
                                r.controller?.pets[n]?.actWithVoice(e, face: true)
                            }.frame(height: 28)
                        }
                    }
                }
            }
        }
    }
    var team: some View {
        Group {
            Board {
                HStack {
                    Label("值班安排", systemImage: "person.3.fill").font(.headline)
                    Spacer()
                    Text(r.prefs.modeList + " · " + r.prefs.active.joined(separator: "、"))
                }
                HStack {
                    if Set(trio).isSubset(of: r.prefs.order) {
                        Button("挽昼三人") {
                            r.activate(trio, "三人")
                            r.controller?.link()
                        }
                    }
                    if Set(["仪玄", "叶瞬光"]).isSubset(of: r.prefs.order) {
                        Button("仪玄与叶瞬光") {
                            r.activate(["仪玄", "叶瞬光"], "双人")
                            r.controller?.link()
                        }
                    }
                    Button("联动一次") { r.controller?.link() }
                    Button("回到单人") { r.activate([r.primary]) }
                    if Set(trio).isSubset(of: r.prefs.order) {
                        Button("接力学习 50 分钟") {
                            r.open(.focus)
                            Study.shared.start(minutes: 50, relay: true)
                        }.disabled(Study.shared.notebook.run != nil)
                    }
                }
                Stepper("每 \(r.prefs.rotate) 分钟换班", value: $r.prefs.rotate, in: 1...240)
                HStack {
                    Button("按顺序轮换") {
                        r.prefs.modeList = "轮换"
                        r.controller?.lastRotation = instant
                    }
                    Button("随机轮换") {
                        if let next = r.prefs.order.filter({ r.opt($0).pool }).randomElement() {
                            r.activate([next], "随机")
                        }
                    }
                    Text("多人模式中，同一时间只会播放一条语音。").font(.caption).foregroundStyle(.secondary)
                }
            }
            Board {
                ForEach(r.prefs.order, id: \.self) { name in
                    HStack {
                        Portrait(name: name, style: r.style(name)).frame(width: 51, height: 51)
                        Text(name).font(.headline).frame(width: 75, alignment: .leading)
                        PetSizeControl(name: name, compact: true)
                        Spacer()
                        Toggle("加入轮换", isOn: r.bind(name, \.pool))
                        Toggle(
                            "同屏",
                            isOn: Binding(
                                get: { r.prefs.active.contains(name) },
                                set: { on in
                                    let members = on ? r.prefs.active + [name] : r.prefs.active.filter { $0 != name }
                                    r.activate(members, members.count > 2 ? "多人" : members.count == 2 ? "双人" : "单人")
                                })
                        ).disabled(r.prefs.active == [name])
                    }
                }
            }
        }
    }
}
struct Appearance: View {
    @ObservedObject var r = room
    let name: String
    var styles: [String] {
        styleLabels + (name == "蕾米埃尔" ? ["精致二维"] : [])
            + (name == "蕾米埃尔" || OfficialPrint.available(name) == nil ? [] : [OfficialPrint.style])
            + r.opt(name).styles.keys.filter { $0 != OfficialPrint.style }.sorted()
    }
    var body: some View {
        Board { PetSizeControl(name: name) }
        OutfitBoard(name: name)
        Board {
            HStack {
                ForEach(styleLabels, id: \.self) { style in
                    Button {
                        r.chooseStyle(name, style)
                    } label: {
                        VStack {
                            Portrait(name: name, style: style).frame(height: 139)
                            Label(
                                labelForStyle(name, style),
                                systemImage: r.style(name) == style ? "checkmark.circle.fill" : "circle")
                        }.frame(maxWidth: .infinity).padding(12)
                            .background(
                                Profile.get(name).color.opacity(r.style(name) == style ? 0.24 : 0.06),
                                in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain)
                }
            }
            Picker("全局默认", selection: $r.prefs.style) { ForEach(styleLabels, id: \.self) { Text($0) } }.onChange(
                of: r.prefs.style
            ) { _, _ in r.controller?.refresh() }
            Picker(name + " · 常驻", selection: r.bind(name, \.style)) {
                ForEach(["跟随全局"] + styles, id: \.self) { Text(labelForStyle(name, $0)).tag($0) }
            }
            if r.style(name) == OfficialPrint.style {
                Text("官方画集中的相框为静态展示，点击上方皮肤可恢复角色立绘。").foregroundStyle(.secondary)
            } else if Wardrobe.choice(name).staticOnly {
                Text("官网原画仅供静态展示。上方三套二维改绘都有专属动作和表情。").foregroundStyle(.secondary)
            } else {
                HStack {
                    Toggle("原图使用局部动画", isOn: r.bind(name, \.animate))
                    Spacer()
                    Toggle("视线跟随", isOn: r.bind(name, \.eyeTracking))
                    Toggle("说话口型", isOn: r.bind(name, \.lipSync))
                    Toggle("表情角标", isOn: r.bind(name, \.reactionBadges))
                }
                HStack {
                    Text("动作幅度")
                    Slider(value: r.bind(name, \.motionScale), in: 0.25...1.35, step: 0.05)
                    Text("\(Int((r.opt(name).motionScale*100).rounded()))%").monospacedDigit()
                    Button("恢复自然") { r.prefs.options[name]?.motionScale = 1 }
                }.disabled(!r.opt(name).animate)
            }
            HStack {
                Text("不透明度")
                Slider(value: r.bind(name, \.opacity), in: 0.2...1)
                Toggle("锁定位置", isOn: r.bind(name, \.locked))
            }
        }
        Board {
            Toggle("互动时短暂切换画风", isOn: r.bind(name, \.mix))
            Picker("互动时", selection: r.bind(name, \.effect)) {
                ForEach(styles, id: \.self) { Text(labelForStyle(name, $0)).tag($0) }
            }
            HStack {
                Text("持续 \(r.opt(name).duration,specifier:"%.1f") 秒")
                Slider(value: r.bind(name, \.duration), in: 1...6)
            }
            HStack {
                Text("切换概率 \(Int(r.opt(name).chance*100))%")
                Slider(value: r.bind(name, \.chance), in: 0...1)
            }
            Text("切换概率只影响画风，千夏的「讨厌」始终按连击触发。").foregroundStyle(.secondary)
        }
        Board {
            Picker("控制中心", selection: $r.prefs.appearance) { ForEach(["跟随系统", "深色", "浅色"], id: \.self) { Text($0) } }
            Picker("强调色", selection: $r.prefs.theme) { ForEach(["荧光绿", "角色主题", "自定义"], id: \.self) { Text($0) } }
            if r.prefs.theme == "自定义" { TextField("六位十六进制色值", text: $r.prefs.hex) }
        }
    }
}
struct Actions: View {
    let name: String
    @ObservedObject var r = room
    var body: some View {
        let outfit = Wardrobe.choice(name)
        let picture = r.style(name) == OfficialPrint.style
        let illustrated = (r.style(name) == "原图" || picture) && !outfit.staticOnly
        if picture {
            Board {
                HStack {
                    Text("桌面正在展示静态相框。动作可在此预览。")
                    Spacer()
                    Button("恢复立绘") { r.chooseStyle(name, "原图") }
                }
            }
        }
        IdleBoard(name: name, outfit: outfit).id("idle." + name + outfit.file)
        if let stage = outfit.stage {
            ActingBoard(name: name, outfit: outfit, chart: stage).id(name + outfit.file)
            if let gait = WalkStyle.all[outfit.detail], WalkArt.available(outfit.detail) {
                WalkBoard(name: name, outfit: outfit, gait: gait).id("walk." + name + outfit.file)
            }
        }
        if illustrated {
            DemoBoard(name: name, outfit: outfit, facesOnly: false).id("demo." + name + outfit.file)
        }
        if outfit.stage != nil {
            PoseGallery(name: name, outfit: outfit).id(outfit.detail)
        } else if outfit.staticOnly {
            Board {
                Label("官网立绘 · 静态展示", systemImage: "photo").font(.headline)
                Text("以下三张二维改绘都能做动作和表情，选择一套开始试演。").foregroundStyle(.secondary)
                HStack {
                    ForEach((Wardrobe.collection[name] ?? []).filter { !$0.staticOnly }) { item in
                        Button {
                            Wardrobe.wear(name, item)
                        } label: {
                            VStack {
                                Portrait(name: name, style: item.file).frame(height: 168)
                                Text(item.title)
                            }.frame(maxWidth: .infinity).padding(8).background(
                                .primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        if !outfit.staticOnly {
            Board {
                if !illustrated {
                    Text("通用动作").font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 94))]) {
                        ForEach(gestures, id: \.self) { move in
                            Button(move) {
                                if !r.prefs.active.contains(name) { r.activate([name]) }
                                r.controller?.pets[name]?.actWithVoice(move)
                            }.frame(height: 30)
                        }
                    }
                }
                Picker("待机动作", selection: r.bind(name, \.idle)) {
                    ForEach(["随机", "睡觉", "发呆", "左右观察", "练习", "打瞌睡", "伸懒腰", "挥手"], id: \.self) { Text($0) }
                }
                Toggle("显示可点击的谱纸、羽毛和青溟鸟", isOn: $r.prefs.buttons).onChange(of: r.prefs.buttons) { _, _ in
                    r.controller?.refresh()
                }
                Button("编辑命中区域与事件") { r.open(.workshop) }
            }
        }
        Board {
            Text("性格与习惯").font(.headline)
            ForEach(
                Array(["活跃程度", "主动闲聊", "移动频率", "待机动作", "表情幅度", "搞怪程度", "亲近程度", "睡觉频率", "主动互动"].enumerated()),
                id: \.offset
            ) { i, label in
                HStack {
                    Text(label).frame(width: 74, alignment: .leading)
                    Slider(
                        value: Binding(
                            get: { r.opt(name).levels[i] }, set: { v in r.prefs.options[name]?.levels[i] = v }),
                        in: 0...1)
                    Text("\(Int(r.opt(name).levels[i]*100))%").monospacedDigit().frame(width: 50)
                }
            }
        }
    }
}
struct Performance: View {
    @ObservedObject var r = room
    @LocalRoomState var memory = 0.0
    @LocalRoomState var cpu = 0.0
    @LocalRoomState var old = 0.0
    @LocalRoomState var last = instant
    @LocalRoomState var total = 0
    @LocalRoomState var rate = 0.0
    func sample() {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        if result == KERN_SUCCESS { memory = Double(info.resident_size) / 1_048_576 }
        let now = instant
        let clockNow = Double(clock()) / Double(CLOCKS_PER_SEC)
        let frames = (r.controller?.pets.values.map { $0.model.frames }.reduce(0, +)) ?? 0
        if old > 0 && now > last {
            cpu = 100 * (clockNow - old) / (now - last)
            rate = Double(max(0, frames - total)) / (now - last)
        }
        old = clockNow
        last = now
        total = frames
    }
    var body: some View {
        VStack(spacing: 16) {
            Board {
                Text("实测资源用量").font(.headline)
                HStack(spacing: 24) {
                    Text("内存  \(memory,specifier:"%.1f") MB")
                    Text("CPU  \(cpu,specifier:"%.1f")%")
                    Text("提交  \(rate,specifier:"%.1f") 帧/秒")
                }.font(.system(size: 16, weight: .medium, design: .monospaced))
                Text("最近一帧 GPU 用时  \(PuppetGPU.shared.gpuSeconds*1000,specifier:"%.3f") ms")
                Text("每秒采样本进程。CPU 单核为 100%，帧数合计所有角色。GPU 显示 Metal 命令缓冲区执行时间。").foregroundStyle(.secondary)
            }
            Board {
                Picker("渲染档位", selection: $r.prefs.quality) {
                    ForEach(["均衡", "高画质", "省电", "自定义"], id: \.self) { Text($0) }
                }
                if r.prefs.quality == "自定义" { Stepper("活跃帧率上限 \(r.prefs.fps)", value: $r.prefs.fps, in: 10...60) }
                Toggle("电池供电、低电量模式或发热时降帧", isOn: $r.prefs.lowPower)
                HStack {
                    Button("应用") {
                        r.controller?.power()
                        r.controller?.updateClock()
                    }
                    Button("释放立绘缓存") { portraitCache.removeAllObjects(); PlumeRig.cache.removeAllObjects() }
                }
                Text("待机降低绘制频率，隐藏后停止角色绘制。转换队列一次运行一项。").foregroundStyle(.secondary)
            }
            Spacer()
        }.onAppear { sample() }.onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in sample()
        }
    }
}
