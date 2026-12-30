import AppKit
import Combine
import ServiceManagement
import SwiftUI

let lime = Color(ink: "C6F847")
let night = Color(ink: "17191D")
let paper = Color(ink: "F4F5F6")
let styleLabels = ["原图", "Q 版", "表情包"]
let sectionNames = [0: "值班", 1: "伙伴", 9: "工具", 12: "日常", 16: "系统"]
struct Board<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) var scheme
    var body: some View {
        VStack(alignment: .leading, spacing: 14, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18).background(
                scheme == .dark ? Color.white.opacity(0.055) : Color.white, in: RoundedRectangle(cornerRadius: 16)
            )
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.07)))
    }
}
struct Press: ButtonStyle {
    var fill = lime
    var text = night
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .bold)).padding(.horizontal, 16).frame(height: 36)
            .foregroundStyle(text).background(fill, in: Capsule()).opacity(configuration.isPressed ? 0.67 : 1)
    }
}
struct Switcher: View {
    @ObservedObject var r = room
    var body: some View {
        Picker("当前角色", selection: $r.edit) {
            ForEach(r.prefs.order, id: \.self) { Text(r.display($0)).tag($0) }
        }.labelsHidden().frame(width: 132)
    }
}
struct Portrait: View {
    let name: String
    var style = "原图"
    var body: some View {
        if let im = loadArt(name, style, limit: 850) {
            Image(nsImage: im).resizable().interpolation(.high).scaledToFit()
        } else {
            Label("立绘缺失", systemImage: "exclamationmark.triangle")
        }
    }
}
struct Stripes: View {
    var body: some View {
        Canvas { ctx, s in
            for col in 0...Int(s.width / 12) {
                for row in 0...Int(s.height / 12) {
                    let r = Double((col * 3 + row * 7) % 7) * 0.13 + 0.63
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: Double(col) * 12, y: Double(row) * 12, width: r * 2, height: r * 2)),
                        with: .color(.white.opacity(0.15)))
                }
            }
        }
    }
}
struct ControlCenter: View {
    @ObservedObject var r = room
    @ObservedObject var voice = Voice.shared
    @Environment(\.colorScheme) var scheme
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) {
                    Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(width: 42, height: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("新艾利都").font(.system(size: 18, weight: .black))
                        Text("DUTY ROOM").font(.system(size: 10, weight: .bold, design: .monospaced)).tracking(1.6)
                            .foregroundStyle(.secondary)
                    }
                }.padding(.leading, 17).padding(.vertical, 16)
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(Page.allCases.enumerated()), id: \.element.id) { i, page in
                            if let group = sectionNames[i], i != 0 {
                                Text(group).font(.caption.bold()).foregroundStyle(.secondary).padding(.leading, 14)
                                    .padding(.top, 12).padding(.bottom, 4)
                            }
                            nav(page)
                        }
                    }.padding(.horizontal, 11).padding(.bottom, 15)
                }
                Divider()
                Button(action: ProjectSupport.open) {
                    HStack(spacing: 9) {
                        Image(systemName: "heart.fill").foregroundStyle(.pink)
                        Text("打赏作者").font(.callout.weight(.medium))
                        Spacer()
                        Text("爱发电").font(.caption).foregroundStyle(.secondary)
                        Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
                    }.padding(.horizontal, 17).padding(.vertical, 12).contentShape(Rectangle())
                }.buttonStyle(.plain).help("用浏览器打开爱发电。打赏自愿，所有功能免费。")
                Divider()
                HStack {
                    Circle().fill(r.invisible ? .gray : Color.green).frame(width: 7, height: 7)
                    Text(r.invisible ? "已隐藏" : r.prefs.paused ? "已暂停" : "正在值班").font(.caption)
                    Spacer()
                    Button {
                        r.controller?.recall()
                    } label: {
                        Label("召回", systemImage: "scope")
                    }.buttonStyle(.borderless).help("找回桌宠并关闭穿透")
                }.padding(17)
            }.frame(width: 186).background(.thinMaterial)
            Divider()
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Text(r.page.rawValue).font(.system(size: 22, weight: .bold))
                    if [.sound, .looks, .motion, .gallery].contains(r.page) { Switcher() }
                    Spacer()
                    if r.page == .home || r.page == .people {
                        CastButton()
                        VoiceButton()
                    }
                    Picker("值班模式", selection: Binding(get: { r.prefs.mode }, set: { mode in
                        guard mode != r.prefs.mode else { return }
                        r.prefs.mode = mode
                        r.controller?.rebuild()
                    })) { ForEach(displayModes, id: \.self) { Text($0 + "模式") } }
                        .labelsHidden().frame(width: 112)
                        .help("活泼模式会轮流表演动作，并从当前角色的收藏馆随机选取对白。")
                    headerButton(
                        voice.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", voice.muted ? "恢复声音" : "静音", 1)
                    headerButton(r.prefs.hidden ? "eye.slash" : "eye", r.prefs.hidden ? "恢复显示" : "隐藏", 0)
                    headerButton(r.prefs.pass ? "cursorarrow.rays" : "cursorarrow.click", "鼠标穿透", 2)
                }.padding(.horizontal, 26).padding(.top, 15).padding(.bottom, 18)
                if !r.warning.isEmpty {
                    HStack {
                        Text(r.warning).foregroundStyle(.orange).lineLimit(2)
                        Button("知道了") { r.warning = "" }
                    }.padding(.bottom, 8)
                }
                CastStatus()
                content.id(r.page).id(r.libraryRevision).padding(.horizontal, 25).padding(.bottom, 18).frame(
                    maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }.background(scheme == .dark ? Color(ink: "1C1D20") : paper)
        }.background(scheme == .dark ? night : Color.white)
    }
    func headerButton(_ icon: String, _ title: String, _ index: Int) -> some View {
        Button {
            r.controller?.command(index)
        } label: {
            Image(systemName: icon).font(.system(size: 15, weight: .medium)).frame(width: 26, height: 28)
        }.buttonStyle(.plain).help(title)
    }
    func nav(_ p: Page) -> some View {
        let on = r.page == p
        return Button {
            r.open(p)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: p.icon).frame(width: 19)
                Text(p.rawValue).lineLimit(1).fixedSize().font(.system(size: 13, weight: on ? .bold : .medium))
                Spacer()
                if [.workshop, .files].contains(p) { Image(systemName: "arrow.up.right").font(.caption2) }
            }.padding(.horizontal, 10).frame(height: 35).foregroundStyle(on ? night : Color.primary)
                .background(on ? r.pigment : .clear, in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    @ViewBuilder var content: some View {
        switch r.page {
        case .home: Dashboard()
        case .ai, .localAI:
            if hasBundledAI {
                if r.page == .ai { AIConversationView() } else { AISettingsView() }
            } else {
                Board {
                    Label("本地 AI 是可选开发模块", systemImage: "cpu").font(.headline)
                    Text("社区版没有内置推理引擎、模型、角色资料和参考录音。你可以在角色工坊配置自己的互动，也可以直接开始专注。")
                    HStack {
                        Button("打开角色工坊") { r.open(.workshop) }
                        Button("专注与学习") { r.open(.focus) }
                    }
                }
            }
        case .people: People()
        case .workshop: Workshop()
        case .sound:
            VoicePage(name: r.edit, selectActor: { actor in
                if r.prefs.order.contains(actor) { r.edit = actor }
            }).id(r.edit)
        case .files, .storage: StationPage(storage: r.page == .storage)
        case .flows, .convert, .engines: FlowPage(section: r.page == .flows ? 1 : r.page == .convert ? 0 : 2)
        case .focus, .memo, .games, .stats:
            StudyPage(section: r.page == .focus ? 0 : r.page == .memo ? 3 : r.page == .stats ? 1 : 2)
        case .backup: MaintenancePage()
        case .perf: Performance()
        default: ScrollView { VStack(alignment: .leading, spacing: 16) { SettingsContent() }.padding(1) }
        }
    }
}
struct Dashboard: View {
    @ObservedObject var r = room
    @ObservedObject var v = Voice.shared
    @ObservedObject var study = Study.shared
    @ObservedObject var station = Station.shared
    @ObservedObject var flow = FlowHub.shared
    var n: String { r.primary }
    var profile: Profile { Profile.get(n) }
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 19) {
                banner
                HStack(spacing: 14) {
                    statistic(
                        "今日陪伴", "clock.fill", "\(r.prefs.minutes[FlowNaming.date("yyyy-MM-dd"),default:0]/60)", "分钟",
                        .gallery)
                    statistic("今日专注", "timer", "\(study.todayMinutes)", "分钟", .focus)
                    statistic("临时文件", "tray.full.fill", "\(station.temporaryCount)", "份", .files)
                    statistic(
                        "处理队列", "point.3.connected.trianglepath.dotted",
                        "\(flow.queue.count+flow.activeCount)", "项", .flows)
                }
                if flow.isBusy || study.focusing {
                    HStack {
                        if flow.isBusy {
                            ProgressView().controlSize(.small)
                            Text(flow.status).lineLimit(1)
                        }
                        Spacer()
                        if study.focusing { Label(study.remaining, systemImage: "timer").monospacedDigit() }
                    }
                }
                HStack {
                    Text("快速开始").font(.system(size: 18, weight: .bold))
                    Spacer()
                    Button("全部工作流  ›") { r.open(.flows) }.buttonStyle(.plain).foregroundStyle(.secondary)
                }.padding(.top, 2)
                HStack(spacing: 14) {
                    tile("专注一轮", study.focusing ? "查看剩余时间" : "25 分钟", "timer", Color(ink: "D9FA81")) {
                        if study.notebook.run == nil { study.start(minutes: 25, relay: false) }
                        r.open(.focus)
                    }
                    tile("随身文件站", "已保管 \(station.count) 份", "folder.fill", Color(ink: "AECFFF")) { r.open(.files) }
                    tile("角色工坊", "从立绘添加伙伴", "wand.and.stars", Color(ink: "FFD0D9")) {
                        r.edit = n
                        r.open(.workshop)
                    }
                }
                HStack(spacing: 12) {
                    ForEach(Array(flow.settings.recipes.sorted { $0.pinned && !$1.pinned }.prefix(3)), id: \.id) {
                        rec in
                        Button {
                            flow.selected = rec.id
                            r.open(.flows)
                        } label: {
                            HStack {
                                Image(systemName: rec.icon)
                                Text(rec.name).lineLimit(1)
                                Spacer()
                                Image(systemName: "arrow.up.right").foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 13).frame(height: 41).background(
                                .primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 11))
                        }.buttonStyle(.plain)
                    }
                }
            }.padding(1)
        }
    }
    var banner: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                LinearGradient(
                    colors: [Color(ink: "15171C"), Color(ink: "272932"), profile.color.opacity(0.78)],
                    startPoint: .leading, endPoint: .trailing)
                Stripes()
                Circle().stroke(Color.white.opacity(0.26), lineWidth: 1).frame(width: 394, height: 394).position(
                    x: g.size.width * 0.76, y: 141)
                Circle().fill(profile.color.opacity(0.75)).frame(width: 335, height: 335).position(
                    x: g.size.width * 0.76, y: 145)
                Text(String(format: "%02d", (r.prefs.order.firstIndex(of:n) ?? 0)+1)).font(.system(size: 230, weight: .black, design: .rounded))
                    .italic().foregroundStyle(.white.opacity(0.15)).position(x: g.size.width * 0.75, y: 137)
                let style = r.opt(n).styles[r.style(n)] ?? r.style(n)
                let face = Rig(
                    n,
                    style == "原图"
                        ? Wardrobe.rig(n) : style == "Q 版" || style == "表情包" ? "chibi" : style == "夏日" ? "alt" : "main"
                ).face
                let art = loadArt(n, style, limit: 850)
                let ratio = (art?.size.width ?? 1) / max(1, art?.size.height ?? 1)
                let width = n == samplePet ? CGFloat(256) : min(g.size.width * 0.65, 360 + max(0, ratio - 0.48) * 700)
                Portrait(name: n, style: style).frame(width: width, height: width / ratio)
                    .position(x: g.size.width * 0.747 + (0.5 - face.x) * width, y: n == samplePet ? 127 : 102 + (0.5 - face.y) * width / ratio)
                VStack(alignment: .leading, spacing: 13) {
                    HStack(spacing: 7) {
                        Circle().fill(r.pigment).frame(width: 7, height: 7)
                        Text(r.invisible ? "休息中" : r.prefs.paused ? "已暂停" : "正在值班")
                        Text(" /  " + profile.title).opacity(0.68)
                    }.font(.system(size: 12, weight: .semibold))
                    Text(r.display(n)).font(.system(size: 45, weight: .black)).lineLimit(1)
                    Text(r.opt(n).salutation + "，" + profile.hello).font(.system(size: 14, weight: .medium)).lineLimit(
                        2
                    ).frame(maxWidth: g.size.width * 0.45, alignment: .leading)
                    Text(
                        n == samplePet ? "社区版   /   " + r.prefs.mode + "模式" :
                        (r.style(n) == "原图" ? Wardrobe.choice(n).title : labelForStyle(n, r.style(n))) + "   /   "
                            + (v.language == "zh" ? "中配" : "日配") + "   /   "
                            + r.prefs.mode + "模式"
                    ).foregroundStyle(.white.opacity(0.67)).font(.caption)
                    Spacer(minLength: 3)
                    HStack(spacing: 9) {
                        Button {
                            r.open(.people)
                        } label: {
                            Label("换班", systemImage: "arrow.left.arrow.right")
                        }.buttonStyle(Press(fill: r.pigment))
                        ForEach(["原图", "Q 版"], id: \.self) { key in
                            let selected = r.style(n) == key
                            Button(labelForStyle(n, key)) { r.chooseStyle(n, key) }.buttonStyle(
                                Press(fill: selected ? .white : .white.opacity(0.15), text: selected ? night : .white))
                        }
                        SkinMenu(name: n).menuStyle(.borderlessButton).padding(.horizontal, 8).frame(height: 34)
                            .background(.white.opacity(0.16), in: Capsule())
                    }
                }.foregroundStyle(.white).padding(27)
            }.frame(width: g.size.width, height: g.size.height).clipShape(RoundedRectangle(cornerRadius: 21))
        }.frame(height: 254)
    }
    func statistic(_ name: String, _ icon: String, _ number: String, _ unit: String, _ page: Page) -> some View {
        Button {
            r.open(page)
        } label: {
            Board {
                Label(name, systemImage: icon).foregroundStyle(.secondary)
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    Text(number).font(.system(size: 26, weight: .bold, design: .rounded))
                    Text(unit).font(.caption).foregroundStyle(.secondary)
                }
            }
        }.buttonStyle(.plain)
    }
    func tile(_ title: String, _ detail: String, _ icon: String, _ color: Color, _ action: @escaping () -> Void)
        -> some View
    {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 18, weight: .bold)).foregroundStyle(night).frame(
                    width: 41, height: 41
                ).background(color, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }.padding(14).frame(maxWidth: .infinity).background(.background, in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain)
    }
}
struct People: View {
    @ObservedObject var r = room
    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 15) {
                ForEach(r.prefs.order, id: \.self) { n in
                    let o = r.opt(n)
                    let active = r.prefs.active.contains(n)
                    let profile = Profile.get(n)
                    VStack(alignment: .leading, spacing: 9) {
                        ZStack {
                            LinearGradient(
                                colors: [profile.color.opacity(0.15), profile.color.opacity(0.54)],
                                startPoint: .topLeading, endPoint: .bottomTrailing)
                            Stripes()
                            Portrait(name: n, style: o.styles[r.style(n)] ?? r.style(n)).padding(7)
                        }.frame(height: 198).overlay(alignment: .topTrailing) {
                            Button {
                                o.starred ? (r.prefs.options[n]?.starred = false) : (r.prefs.options[n]?.starred = true)
                            } label: {
                                Image(systemName: o.starred ? "star.fill" : "star").foregroundStyle(.white).frame(
                                    width: 25, height: 25
                                ).background(night.opacity(0.7), in: Circle())
                            }.buttonStyle(.plain).padding(9)
                        }.clipped().onTapGesture { r.activate([n]) }
                        HStack {
                            Text(r.display(n)).font(.headline).lineLimit(1).minimumScaleFactor(0.78)
                            Spacer()
                            SkinMenu(name: n).controlSize(.mini)
                            Button(active ? "值班中" : "换班") { r.activate([n]) }.buttonStyle(.bordered).controlSize(.small)
                        }.padding(.horizontal, 11)
                        HStack {
                            ForEach(["原图", "Q 版"], id: \.self) { style in
                                Button {
                                    r.chooseStyle(n, style)
                                } label: {
                                    Text(labelForStyle(n, style)).font(.caption.bold()).frame(maxWidth: .infinity)
                                        .padding(.vertical, 5).foregroundStyle(
                                            r.style(n) == style ? night : Color.primary
                                        ).background(
                                            r.style(n) == style ? profile.color : Color.primary.opacity(0.06),
                                            in: Capsule())
                                }.buttonStyle(.plain)
                            }
                        }.padding(.horizontal, 11).padding(.bottom, 12)
                    }.background(.background).clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16).strokeBorder(
                                active ? profile.color : .primary.opacity(0.08), lineWidth: active ? 2 : 1)
                        )
                        .contextMenu {
                            Button("在工坊编辑") {
                                r.edit = n
                                r.open(.workshop)
                            }
                            Button("加入当前队伍") { r.activate(r.prefs.active + [n], "多人") }
                        }
                }
            }
        }
    }
}
