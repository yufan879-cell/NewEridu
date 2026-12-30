import SwiftUI
import UniformTypeIdentifiers

private typealias NotebookState<T> = SwiftUI.State<T>

private struct StudyBox<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    var title: String
    var symbol: String
    @ViewBuilder var content: () -> Content
    init(_ title: String, _ symbol: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.symbol = symbol
        self.content = content
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Label(title, systemImage: symbol).font(.headline)
            content()
        }
        .padding(17).frame(maxWidth: .infinity, alignment: .leading)
        .background(
            scheme == .dark ? Color.white.opacity(0.055) : Color.white,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.07)))
    }
}

struct StudyPostcard: View {
    let card: StudyStamp
    let reverse: Bool
    var sealsVisible = Int.max
    private var people: [String] { reverse ? (card.hiddenSeal ? ["蕾米埃尔"] : []) : card.names }
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.105, green: 0.12, blue: 0.15), Color(red: 0.05, green: 0.06, blue: 0.065)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(Color(red: 0.82, green: 0.98, blue: 0.22).opacity(0.12)).frame(width: 300).offset(
                x: 140, y: 52)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("值班纪念  /  \(card.date.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits)))").font(
                        .caption.bold())
                    Spacer()
                    Image(systemName: reverse ? "moon.stars" : "rosette")
                }.foregroundStyle(Color(red: 0.84, green: 0.98, blue: 0.26))
                HStack {
                    Text(card.goal.isEmpty ? "今日专注" : card.goal).font(.title3.bold()).lineLimit(6).minimumScaleFactor(
                        0.62
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: -8) {
                        ForEach(people, id: \.self) { name in
                            if let portrait = studyPortrait(name) {
                                Image(nsImage: portrait).resizable().scaledToFit().frame(maxWidth: 84, maxHeight: 124)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    if people.isEmpty { Image(systemName: "bookmark").foregroundStyle(.white.opacity(0.45)) }
                    ForEach(Array(people.enumerated()), id: \.offset) { index, name in
                        Text(name).font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(
                            Color(red: 0.97, green: 0.53, blue: 0.37)
                        )
                        .padding(.horizontal, 8).padding(.vertical, 4).overlay(
                            RoundedRectangle(cornerRadius: 3).stroke(
                                Color(red: 0.97, green: 0.53, blue: 0.37), lineWidth: 1.2)
                        ).rotationEffect(.degrees(index == 1 ? 3 : -5))
                        .scaleEffect(index < sealsVisible ? 1 : 1.55)
                        .opacity(index < sealsVisible ? 1 : 0)
                    }
                    Spacer()
                    Text("新艾利都值班室").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.58))
                }
            }.padding(20)
        }
        .foregroundStyle(.white).frame(width: 420, height: 224).clipped()
    }
}

private struct StudyCardViewer: View {
    let card: StudyStamp
    @Environment(\.dismiss) private var dismiss
    @NotebookState private var reverse = false
    @NotebookState private var sealsVisible = 0
    @Environment(\.accessibilityReduceMotion) private var reduced
    @NotebookState private var message = ""
    var body: some View {
        VStack(spacing: 16) {
            StudyPostcard(card: card, reverse: reverse, sealsVisible: sealsVisible)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .id(reverse).transition(.opacity)
                .animation(.easeInOut(duration: 0.23), value: reverse)
                .task(id: reverse) {
                    sealsVisible = 0
                    let count = reverse ? (card.hiddenSeal ? 1 : 0) : card.names.count
                    if reduced {
                        sealsVisible = count
                        return
                    }
                    for _ in 0..<count {
                        try? await Task.sleep(nanoseconds: 240_000_000)
                        guard !Task.isCancelled else { return }
                        withAnimation(.spring(duration: 0.23, bounce: 0.42)) { sealsVisible += 1 }
                    }
                }
            if card.goal.count > 70 { Text(card.goal).font(.caption).textSelection(.enabled) }
            if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.secondary) }
            HStack {
                Button(reverse ? "查看正面" : "翻到背面") { withAnimation { reverse.toggle() } }
                Button("导出此面 PNG…") { export() }
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.frame(width: 420).padding(22)
    }
    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "值班纪念-\(Study.shared.key(card.date))-\(reverse ? "背面" : "正面").png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let renderer = ImageRenderer(content: StudyPostcard(card: card, reverse: reverse))
        renderer.scale = 3
        guard let image = renderer.cgImage,
            let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else {
            message = "纪念卡渲染失败。"
            return
        }
        do {
            try data.write(to: url, options: .withoutOverwriting)
            message = "已保存至 \(url.path)"
        } catch { message = "无法写入，请确认文件名未被占用。\(error.localizedDescription)" }
    }
}

struct StudyPage: View {
    let section: Int
    @ObservedObject private var study = Study.shared
    @NotebookState private var goal = ""
    @NotebookState private var countMinutes = 10
    @NotebookState private var countSeconds = 0
    @NotebookState private var card: StudyStamp?
    @NotebookState private var text = ""
    @NotebookState private var kind = StudyMemo.Kind.diary
    @NotebookState private var date = Date().addingTimeInterval(3600)
    @NotebookState private var revealTomorrow = false
    @NotebookState private var editing: StudyMemo?
    @NotebookState private var editText = ""
    @NotebookState private var editDate = Date()
    @NotebookState private var remove: StudyMemo?
    @NotebookState private var query = ""
    @NotebookState private var statusFilter = "全部"
    private var book: StudyNotebook { study.notebook }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                if !study.message.isEmpty && (section == 0 || section == 3 || study.message.contains("失败")) {
                    HStack {
                        Text(study.message).foregroundStyle(.secondary).textSelection(.enabled)
                        Spacer()
                        Button {
                            study.message = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }.buttonStyle(.plain).accessibilityLabel("关闭消息")
                    }.font(.callout)
                }
                if !book.lastReminder.isEmpty {
                    HStack {
                        Label(book.lastReminder, systemImage: "bell.badge.fill")
                        Spacer()
                        Button("知道了") { study.notebook.lastReminder = "" }.controlSize(.small)
                    }.padding(12).background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                }
                switch section {
                case 1: statistics
                case 2: games
                case 3: notes
                default: focus
                }
            }.frame(maxWidth: .infinity, alignment: .topLeading).padding(.bottom, 16).padding(.horizontal, 1)
        }
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .onAppear { goal = book.goal }
        .onChange(of: book.goal) { _, value in if value != goal { goal = value } }
        .sheet(item: $card) { StudyCardViewer(card: $0) }
        .sheet(item: $editing) { memo in
            VStack(alignment: .leading, spacing: 14) {
                Text("编辑\(memo.kind.rawValue)").font(.headline)
                TextEditor(text: $editText).frame(width: 380, height: 126).font(.body)
                if memo.deadline != nil {
                    DatePicker("提醒时间", selection: $editDate, displayedComponents: [.date, .hourAndMinute])
                }
                HStack {
                    Button("取消") { editing = nil }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("保存") {
                        study.modifyMemo(memo.id) {
                            $0.title = String(editText.prefix(8192))
                            if $0.deadline != nil && $0.deadline != editDate {
                                $0.deadline = editDate
                                $0.done = false
                                $0.notified = false
                            }
                        }
                        editing = nil
                    }.keyboardShortcut(.defaultAction).disabled(
                        editText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.padding(20)
        }
        .alert(
            "移除这条记录？", isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }),
            presenting: remove
        ) { item in
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) { study.removeMemo(item.id) }
        } message: { item in
            Text(item.title)
        }
    }

    private var dial: some View {
        let run = book.run
        return ZStack {
            Circle().stroke(Color.secondary.opacity(0.16), lineWidth: 9)
            Circle().trim(from: 0, to: run == nil ? 1 : study.fraction)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90)).animation(.linear(duration: 0.35), value: study.fraction)
            VStack(spacing: 5) {
                Text(run?.paused == true ? "已暂停" : run?.phase.rawValue ?? "准备专注").font(.callout.weight(.semibold))
                Text(run == nil ? Study.display(Double(min(1440, max(1, book.minutes))) * 60) : study.remaining)
                    .font(.system(size: 32, weight: .semibold, design: .rounded)).monospacedDigit().minimumScaleFactor(
                        0.6
                    ).lineLimit(1)
                Text("今日 \(study.todayMinutes) 分钟").font(.caption2).foregroundStyle(.secondary)
            }.padding(.horizontal, 12)
        }.frame(width: 152, height: 152)
    }

    private var focus: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 28) {
                dial
                VStack(alignment: .leading, spacing: 12) {
                    if let run = book.run {
                        Label(run.relay ? "挽昼接力" : study.pet, systemImage: run.relay ? "person.3.fill" : "person.fill")
                            .font(.headline)
                        Text(run.goal.isEmpty ? (run.phase == .rest ? "放松一下肩膀吧。" : "保持自己的节奏。") : run.goal).lineLimit(3)
                            .textSelection(.enabled)
                        HStack {
                            Button(run.paused ? "继续" : "暂停") { study.togglePause() }.buttonStyle(.borderedProminent)
                            Button("结束本轮") { study.stop() }
                        }
                        Text(run.phase == .focus ? "提前结束会保留已专注的时长。" : "本轮不会累计专注时长。").font(.caption).foregroundStyle(
                            .secondary)
                    } else {
                        HStack {
                            Text("这一次，想完成什么？").font(.headline)
                            Spacer()
                            let todos = book.memos.filter { $0.kind == .todo && !$0.done && $0.visible <= Date() }
                            if !todos.isEmpty {
                                Menu("从待办选择") {
                                    ForEach(todos) { entry in
                                        Button(String(entry.title.prefix(44))) {
                                            goal = String(entry.title.prefix(240))
                                            study.draft(goal, commit: true)
                                        }
                                    }
                                }.fixedSize().controlSize(.small)
                            }
                        }
                        TextField("写下目标，或直接开始", text: $goal).textFieldStyle(.roundedBorder)
                            .onSubmit { study.draft(goal, commit: true) }
                            .onChange(of: goal) { _, value in
                                if value.count > 240 { goal = String(value.prefix(240)) } else { study.draft(value) }
                            }
                        HStack {
                            Button("25 分钟") { study.notebook.minutes = 25 }
                            Button("50 分钟") { study.notebook.minutes = 50 }
                            TextField("", value: $study.notebook.minutes, format: .number).frame(width: 60)
                            Text("分")
                        }
                        Button("开始专注") {
                            study.draft(goal, commit: true)
                            study.start(minutes: book.minutes, relay: book.relay)
                        }
                        .buttonStyle(.borderedProminent).controlSize(.large).disabled(
                            !(1...1440).contains(book.minutes))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(22).frame(maxWidth: .infinity).background(
                Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
            if let phase = book.lastPhase {
                StudyBox("\(phase.rawValue)已结束", "checkmark.seal.fill") {
                    HStack {
                        if phase != .countdown {
                            Button("休息 \(book.breakMinutes) 分钟") {
                                study.begin(
                                    .rest, seconds: max(1, min(180, book.breakMinutes)) * 60, relay: book.pendingRelay)
                            }
                            Button("再来 10 分钟") {
                                study.draft(goal, commit: true)
                                study.start(minutes: 10, relay: book.pendingRelay)
                            }
                            Button("开始下一轮") {
                                study.draft(goal, commit: true)
                                study.start(minutes: book.minutes, relay: book.pendingRelay)
                            }
                            Button("今天收工") {
                                let last = book.cards.first
                                study.clockOut()
                                if let last { card = last }
                            }.buttonStyle(.borderedProminent)
                        } else {
                            Button("完成") { study.notebook.lastPhase = nil }
                        }
                    }
                }
            }
            StudyBox("陪伴方式", "person.2.fill") {
                if Set(Study.trioNames).isSubset(of: room.prefs.order) {
                    Toggle("挽昼三人接力", isOn: $study.notebook.relay).disabled(book.run != nil)
                }
                if book.relay { Text("大挽昼确认目标，小挽昼守时，中挽昼提醒休息。收工时一起盖章。").font(.caption).foregroundStyle(.secondary) }
                HStack {
                    Toggle("自动进入休息和下一轮", isOn: $study.notebook.auto)
                    Spacer()
                    Stepper("休息 \(book.breakMinutes) 分钟", value: $study.notebook.breakMinutes, in: 1...180)
                }
                Text("关闭窗口或隐藏桌宠后继续计时。电脑休眠期间仍按钟表计时，超时唤醒后不会补开多轮。").font(.caption).foregroundStyle(.secondary)
            }
            StudyBox("单次倒计时", "timer") {
                HStack {
                    TextField("", value: $countMinutes, format: .number).frame(width: 58)
                    Text("分钟")
                    TextField("", value: $countSeconds, format: .number).frame(width: 42)
                    Text("秒")
                    Spacer()
                    Button("开始倒计时") { study.begin(.countdown, seconds: countMinutes * 60 + countSeconds, relay: false) }
                        .disabled(
                            book.run != nil || !(0...1439).contains(countMinutes) || !(0...59).contains(countSeconds)
                                || (countMinutes == 0 && countSeconds == 0))
                }
            }
            StudyBox("生活提醒", "bell.fill") {
                ForEach(book.bells) { item in
                    HStack {
                        Toggle(
                            item.label,
                            isOn: Binding(
                                get: { item.enabled },
                                set: { enabled in
                                    var changed = item
                                    changed.enabled = enabled
                                    study.configure(changed)
                                }))
                        Spacer()
                        Stepper(
                            bellDetail(item),
                            value: Binding(
                                get: { item.value },
                                set: { v in
                                    var changed = item
                                    changed.value = v
                                    study.configure(changed)
                                }), in: item.isInterval ? 1...360 : item.id == "power" ? 5...95 : 18...23)
                    }
                }
                Text("提醒只在应用运行时显示，不读取其他程序的任务。电量与深夜提醒每天最多一次。").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private func bellDetail(_ bell: StudyBell) -> String {
        if bell.isInterval { return "每 \(bell.value) 分钟" }
        return bell.id == "power" ? "电池供电且不高于 \(bell.value)%" : "每天 \(bell.value) 点"
    }

    private var statistics: some View {
        let week = study.week
        let amounts = week.map { study.seconds(on: $0) }
        let maximum = max(60, amounts.max() ?? 0)
        return VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 12) {
                figure("今日专注", study.todayMinutes)
                figure("本周专注", Int(amounts.reduce(0, +) / 60))
                figure("累计专注", study.totalMinutes)
            }
            StudyBox("本周记录", "chart.bar.fill") {
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(week.indices, id: \.self) { i in
                        VStack(spacing: 6) {
                            Text("\(Int(amounts[i] / 60)) 分").font(.caption2.monospacedDigit())
                            RoundedRectangle(cornerRadius: 5)
                                .fill(
                                    Calendar.current.isDateInToday(week[i])
                                        ? Color.accentColor : Color.secondary.opacity(0.42)
                                )
                                .frame(maxWidth: 54).frame(height: max(2, 94 * amounts[i] / maximum))
                            Text(week[i].formatted(.dateTime.month(.twoDigits).day(.twoDigits))).font(.caption)
                                .foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity)
                    }
                }.frame(height: 140, alignment: .bottom)
            }
            StudyBox("纪念卡 · \(book.cards.count)", "rectangle.stack.fill") {
                if book.cards.isEmpty { Text("完成一次专注后，这里就会收到一张纪念卡。").foregroundStyle(.secondary) }
                LazyVStack(spacing: 9) {
                    ForEach(book.cards) { item in
                        Button {
                            card = item
                        } label: {
                            HStack {
                                Text(
                                    item.date.formatted(
                                        .dateTime.month().day().hour().minute().locale(Locale(identifier: "zh_CN")))
                                ).foregroundStyle(.secondary).frame(minWidth: 145, alignment: .leading)
                                Text(item.goal.isEmpty ? item.names.joined(separator: " · ") : item.goal).lineLimit(1)
                                Spacer()
                                Text("\(item.minutes) 分钟").monospacedDigit()
                                Image(systemName: "chevron.right").font(.caption2)
                            }.padding(.vertical, 6).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
    private func figure(_ label: String, _ minutes: Int) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(label).foregroundStyle(.secondary)
            Text("\(minutes) 分钟").font(.title2.bold()).monospacedDigit()
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(
            Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
    }

    private var games: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(study.focusing ? "专注期间暂停游戏" : "每轮 20 秒，按 Esc 退出", systemImage: "gamecontroller.fill").font(
                    .headline)
                Spacer()
                if let title = study.gameTitle { Button("结束「\(title)」") { study.stopGame() } }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 232), spacing: 12)], spacing: 12) {
                ForEach(StudyGameMode.allCases) { mode in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: mode.icon).font(.title2).foregroundStyle(Color.accentColor).frame(
                                width: 34, height: 34
                            )
                            .background(Color.accentColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 10))
                            Text(mode.rawValue).font(.headline)
                            Spacer()
                            Text("最高 \(book.scores[mode.rawValue, default: 0]) 分").font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Text(mode.hint).foregroundStyle(.secondary).font(.callout)
                            Spacer()
                            Button("开始") { study.showGame(mode) }.buttonStyle(.borderedProminent).disabled(
                                study.focusing)
                        }
                    }.padding(15).background(Color.secondary.opacity(0.075), in: RoundedRectangle(cornerRadius: 15))
                }
            }
        }
    }
    private var notes: some View {
        VStack(alignment: .leading, spacing: 15) {
            StudyBox("给自己留句话", "book.closed.fill") {
                Picker("记录类型", selection: $kind) {
                    ForEach(StudyMemo.Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
                TextField(kind == .date ? "重要日期或预约事项" : "填写要保留的内容", text: $text, axis: .vertical)
                    .lineLimit(2...6).textFieldStyle(.roundedBorder)
                HStack {
                    if kind == .date {
                        DatePicker("提醒时间", selection: $date, displayedComponents: [.date, .hourAndMinute])
                    } else {
                        Button(kind == .todo ? "明天继续" : "明天再看") { add(tomorrow: true) }.disabled(!memoIsValid)
                    }
                    Spacer()
                    Button(kind == .date ? "添加提醒" : "今天保留") { add(tomorrow: false) }.buttonStyle(.borderedProminent)
                        .disabled(!memoIsValid)
                }
            }
            HStack {
                TextField("查找记录", text: $query).textFieldStyle(.roundedBorder)
                Picker("状态", selection: $statusFilter) {
                    ForEach(["全部", "待完成", "已完成"] + StudyMemo.Kind.allCases.map(\.rawValue), id: \.self) { Text($0) }
                }.labelsHidden().frame(width: 112)
                Toggle("显示明天的内容", isOn: $revealTomorrow)
            }
            TimelineView(.periodic(from: .now, by: 60)) { tick in
                let list = book.memos.filter { note in
                    (revealTomorrow || note.visible <= tick.date)
                        && (query.isEmpty || note.title.localizedCaseInsensitiveContains(query))
                        && (statusFilter == "全部" || statusFilter == note.kind.rawValue
                            || (statusFilter == "已完成" && note.done)
                            || (statusFilter == "待完成" && !note.done && (note.kind == .todo || note.kind == .date)))
                }
                if list.isEmpty {
                    ContentUnavailableView(
                        "暂无可见记录", systemImage: "bookmark", description: Text("选择「明天再看」后，内容会在次日自动出现。"))
                } else {
                    LazyVStack(spacing: 9) {
                        ForEach(list) { item in memoRow(item) }
                    }
                }
            }
        }
    }
    private var memoIsValid: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= 8192
            && (kind != .date || date > Date())
    }
    private func add(tomorrow: Bool) {
        guard memoIsValid else { return }
        study.addMemo(text, kind: kind, tomorrow: tomorrow, deadline: kind == .date ? date : nil)
        text = ""
        study.message = tomorrow ? "已收好，明天再见。" : "记录已保存在本机。"
    }
    private func memoRow(_ item: StudyMemo) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if item.kind == .todo || item.kind == .date {
                Button {
                    study.modifyMemo(item.id) { $0.done.toggle() }
                } label: {
                    Image(systemName: item.done ? "checkmark.circle.fill" : "circle").font(.title3)
                }.buttonStyle(.borderless)
            } else {
                Image(systemName: item.kind == .diary ? "book" : "note.text").foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(item.kind.rawValue)
                    if let due = item.deadline {
                        Text(
                            due.formatted(
                                .dateTime.year().month().day().hour().minute().locale(Locale(identifier: "zh_CN"))))
                        if item.notified { Text("已提醒") }
                    } else {
                        Text(item.visible.formatted(.dateTime.year().month().day().locale(Locale(identifier: "zh_CN"))))
                    }
                }.font(.caption).foregroundStyle(.secondary)
                Text(item.title).strikethrough(item.done).textSelection(.enabled)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                Button("编辑内容") {
                    editText = item.title
                    editDate = item.deadline ?? Date()
                    editing = item
                }
                Button("设为学习目标") {
                    goal = String(item.title.prefix(240))
                    study.draft(goal, commit: true)
                    study.message = "已设为下一次专注目标。"
                }
                if item.kind != .date {
                    Button("明天继续") {
                        study.modifyMemo(item.id) {
                            let today = Calendar.current.startOfDay(for: Date())
                            $0.visible = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
                            $0.done = false
                        }
                    }
                }
                Button("移除…", role: .destructive) { remove = item }
            } label: {
                Image(systemName: "ellipsis.circle")
            }.fixedSize()
        }.padding(13).background(Color.secondary.opacity(0.065), in: RoundedRectangle(cornerRadius: 12))
    }
}
