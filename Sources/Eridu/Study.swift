import AppKit
import Combine
import Foundation
import IOKit.ps
import SwiftUI

func studyPortrait(_ name: String) -> NSImage? {
    #if STATION_VERIFY
        return petPortrait(name)
    #else
        return loadArt(name, room.opt(name).styles[room.style(name)] ?? room.style(name), limit: 440)
            ?? petPortrait(name)
    #endif
}

private enum StudyPower {
    /// Local IOKit snapshot. Poll only while a battery reminder is enabled.
    static func batteryPercent() -> Int? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in sources {
            guard let raw = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                raw[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue,
                let current = raw[kIOPSCurrentCapacityKey] as? Int, let max = raw[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            return current * 100 / max
        }
        return nil
    }
}

struct StudyRun: Codable, Equatable {
    enum Phase: String, Codable {
        case focus = "专注"
        case rest = "休息"
        case countdown = "倒计时"
    }
    var id = UUID()
    var phase: Phase
    var goal: String
    var relay: Bool
    var total: TimeInterval
    var left: TimeInterval
    var since: Date?
    var paused: Bool { since == nil }
    func elapsed(_ now: Date) -> TimeInterval { min(left, max(0, since.map { now.timeIntervalSince($0) } ?? 0)) }
    func remaining(_ now: Date) -> TimeInterval { max(0, left - elapsed(now)) }
}

struct StudyStamp: Codable, Identifiable {
    var id = UUID()
    var date: Date
    var goal: String
    var names: [String]
    var hiddenSeal: Bool
    var minutes: Int
}

struct StudyMemo: Identifiable, Codable {
    enum Kind: String, CaseIterable, Codable {
        case todo = "待办"
        case note = "便签"
        case diary = "日记"
        case date = "重要日期"
    }
    var id = UUID()
    var title: String
    var kind: Kind
    var created = Date()
    var visible: Date
    var deadline: Date?
    var done = false
    var notified = false
}

struct StudyBell: Codable, Identifiable {
    var id: String
    var label: String
    var prompt: String
    var value: Int
    var enabled = false
    var due: Date?
    var sentToday: String?
    var isInterval: Bool { id != "late" && id != "power" }
}

struct StudyNotebook: Codable {
    var goal = ""
    var minutes = 25
    var breakMinutes = 5
    var auto = false
    var relay = false
    var run: StudyRun?
    var lastPhase: StudyRun.Phase?
    var pendingRelay = false
    var days = [String: Double]()
    var cards = [StudyStamp]()
    var memos = [StudyMemo]()
    var lastReminder = ""
    var bells = [
        StudyBell(id: "water", label: "喝水", prompt: "手边有水吗？记得喝几口。", value: 50),
        StudyBell(id: "eyes", label: "休息", prompt: "抬头看看远处，休息一下吧。", value: 25),
        StudyBell(id: "stand", label: "久坐", prompt: "起来走两步，活动一下肩膀吧。", value: 60),
        StudyBell(id: "power", label: "电量", prompt: "电量有点低，记得接上电源。", value: 20),
        StudyBell(id: "late", label: "深夜", prompt: "已经很晚了，收好今天的工作吧。", value: 23),
    ]
    var scores = [String: Int]()
}

/// A wall-clock deadline survives sleep, hiding, character switches and an
/// app restart. Only elapsed focus time is credited. Breaks never count.
final class Study: ObservableObject {
    static let shared = Study()
    static let trioNames = ["大挽昼", "中挽昼", "小挽昼"]
    var onRelay: ([String]) -> Void = { _ in }
    var onEvent: (String) -> Void = { _ in }
    var petFrame: () -> NSRect? = { nil }
    @Published var pet = samplePet
    @Published var trio = false
    var onFocusStarted: () -> Void = {}
    @Published var notebook = StudyNotebook() {
        didSet {
            if focusing && !(oldValue.run?.phase == .focus && oldValue.run?.paused == false) { onFocusStarted() }
            persist()
        }
    }
    @Published var now = Date()
    @Published var message = ""
    @Published var gameTitle: String?
    private var clock: Timer?
    private var reminders: Timer?
    private var boot: Timer?
    private let store = appHome.appendingPathComponent("study-v1.json")
    private var calendar: Calendar { Calendar.autoupdatingCurrent }
    private var ready = false
    private var game: NSPanel?
    private var drafted: DispatchWorkItem?
    var focusing: Bool { notebook.run?.phase == .focus && notebook.run?.paused == false }
    var relayActive: Bool { notebook.run?.relay ?? notebook.pendingRelay }
    var remaining: String { Self.display(notebook.run?.remaining(now) ?? 0) }
    var todayMinutes: Int { Int(seconds(on: Date()) / 60) }
    var fraction: Double {
        guard let run = notebook.run, run.total > 0 else { return 0 }
        return min(1, max(0, 1 - run.remaining(now) / run.total))
    }
    var week: [Date] {
        let date = Date()
        let first = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
    }
    var totalMinutes: Int { Int((notebook.days.values.reduce(0, +) + activeElapsed) / 60) }
    var activeElapsed: TimeInterval {
        guard let run = notebook.run, run.phase == .focus else { return 0 }
        return run.elapsed(now)
    }

    init() { reload() }

    func reload() {
        drafted?.cancel()
        ready = false
        boot?.invalidate()
        stopGame()
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: appHome, withIntermediateDirectories: true)
            if fm.fileExists(atPath: store.path) {
                var incoming = try JSONDecoder().decode(StudyNotebook.self, from: Data(contentsOf: store))
                incoming.minutes = min(1440, max(1, incoming.minutes))
                incoming.breakMinutes = min(180, max(1, incoming.breakMinutes))
                incoming.days = incoming.days.filter { $0.value >= 0 && $0.value < 864000 }
                if let run = incoming.run, run.total <= 0 || run.total > 86400 || run.left < 0 || run.left > run.total {
                    incoming.run = nil
                }
                notebook = incoming
            } else {
                notebook = StudyNotebook()
            }
        } catch {
            try? fm.copyItem(at: store, to: appHome.appendingPathComponent("study-\(UUID().uuidString).json"))
            message = "学习记录读取失败，已尝试保留旧记录。\(error.localizedDescription)"
        }
        now = Date()
        ready = true
        rescheduleClock()
        rescheduleReminders()
    }
    deinit {
        clock?.invalidate()
        reminders?.invalidate()
        boot?.invalidate()
    }

    /// Export a paused copy without interrupting the actual running session.
    func snapshot(at date: Date = Date()) -> StudyNotebook {
        var copy = notebook
        if var run = copy.run {
            credit(run, until: date, in: &copy)
            run.left = run.remaining(date)
            run.since = nil
            copy.run = run.left > 0 ? run : nil
        }
        return copy
    }
    private func persist() {
        guard ready else { return }
        do { try JSONEncoder().encode(notebook).write(to: store, options: .atomic) } catch {
            message = "学习记录未保存。\(error.localizedDescription)"
        }
    }
    private func rescheduleClock() {
        clock?.invalidate()
        clock = nil
        guard notebook.run?.since != nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 0.12
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }
    private func rescheduleReminders() {
        reminders?.invalidate()
        reminders = nil
        guard
            notebook.bells.contains(where: \.enabled)
                || notebook.memos.contains(where: { !$0.done && !$0.notified && $0.deadline != nil })
        else { return }
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.checkReminders() }
        timer.tolerance = 3
        RunLoop.main.add(timer, forMode: .common)
        reminders = timer
    }
    static func display(_ seconds: Double) -> String {
        let t = Int(ceil(min(86_400_000, max(0, seconds))))
        return String(format: "%02d:%02d", t / 60, t % 60)
    }
    func key(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    func seconds(on day: Date) -> TimeInterval {
        var value = notebook.days[key(day)] ?? 0
        if let run = notebook.run, run.phase == .focus, let since = run.since,
            let bounds = calendar.dateInterval(of: .day, for: day)
        {
            let end = since.addingTimeInterval(run.elapsed(now))
            value += max(0, min(bounds.end, end).timeIntervalSince(max(bounds.start, since)))
        }
        return value
    }
    private func credit(_ run: StudyRun, until end: Date, in book: inout StudyNotebook) {
        guard run.phase == .focus, var cursor = run.since else { return }
        let stop = cursor.addingTimeInterval(run.elapsed(end))
        while cursor < stop, let interval = calendar.dateInterval(of: .day, for: cursor) {
            let next = min(interval.end, stop)
            guard next > cursor else { break }
            book.days[key(cursor), default: 0] += next.timeIntervalSince(cursor)
            cursor = next
        }
    }
    func draft(_ goal: String, commit: Bool = false) {
        drafted?.cancel()
        guard goal != notebook.goal else { return }
        let task = DispatchWorkItem { [weak self] in self?.notebook.goal = String(goal.prefix(240)) }
        if commit {
            task.perform()
        } else {
            drafted = task
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.32, execute: task)
        }
    }
    func start(minutes: Int, relay: Bool) {
        begin(.focus, seconds: min(1440, max(1, minutes)) * 60, relay: relay)
    }
    func begin(_ phase: StudyRun.Phase, seconds: Int, relay: Bool, at date: Date = Date()) {
        guard notebook.run == nil else {
            message = "请先完成或结束当前计时。"
            return
        }
        if phase == .focus { stopGame() }
        let duration = Double(max(1, min(86400, seconds)))
        let run = StudyRun(
            phase: phase, goal: notebook.goal, relay: relay, total: duration, left: duration, since: date)
        var book = notebook
        book.run = run
        book.lastPhase = nil
        book.pendingRelay = false
        notebook = book
        now = date
        message = ""
        rescheduleClock()
        switch phase {
        case .focus:
            if relay {
                onRelay(["大挽昼"])
                onEvent(run.goal.isEmpty ? "本轮目标确认，我们开始吧。" : "本轮目标 · \(run.goal)")
                boot?.invalidate()
                boot = Timer.scheduledTimer(withTimeInterval: 2.8, repeats: false) { [weak self] _ in
                    guard let self, self.focusing, self.notebook.run?.id == run.id else { return }
                    self.onRelay(["小挽昼"])
                    self.onEvent("计时器就交给我。")
                }
            } else {
                onEvent("开始专注，我在这里陪你。")
            }
        case .rest: onEvent("休息 \(seconds / 60) 分钟吧。")
        case .countdown: onEvent("倒计时开始。")
        }
    }
    func togglePause(at date: Date = Date()) {
        guard var run = notebook.run else { return }
        if run.remaining(date) <= 0 {
            tick(date)
            return
        }
        var book = notebook
        now = date
        if run.paused {
            run.since = date
            if run.phase == .focus { stopGame() }
        } else {
            credit(run, until: date, in: &book)
            run.left = run.remaining(date)
            run.since = nil
        }
        book.run = run
        notebook = book
        rescheduleClock()
        if !run.paused, run.relay && run.phase == .focus { onRelay(["小挽昼"]) }
    }

    func stop(at date: Date = Date()) {
        guard let run = notebook.run else { return }
        if run.remaining(date) <= 0 {
            tick(date)
            return
        }
        var book = notebook
        credit(run, until: date, in: &book)
        book.run = nil
        book.pendingRelay = false
        book.lastPhase = nil
        notebook = book
        now = date
        rescheduleClock()
        message = run.phase == .focus ? "已记录本轮实际专注时间。" : "已结束计时。"
    }
    func tick(_ date: Date = Date()) {
        now = date
        guard let run = notebook.run, !run.paused, run.remaining(date) <= 0, let since = run.since else { return }
        var book = notebook
        credit(run, until: date, in: &book)
        let finish = since.addingTimeInterval(run.left)
        book.run = nil
        book.lastPhase = run.phase
        book.pendingRelay = run.relay
        if run.phase == .focus {
            let characters = run.relay ? Self.trioNames : [pet]
            book.cards.insert(
                StudyStamp(
                    date: finish, goal: run.goal, names: characters,
                    hiddenSeal: run.relay && Int.random(in: 0..<8) == 0, minutes: Int(run.total / 60)), at: 0)
        }
        notebook = book
        rescheduleClock()
        // Never generate unattended rounds after waking from a long sleep.
        let chain = book.auto && date.timeIntervalSince(finish) < 60
        switch run.phase {
        case .focus:
            if run.relay { onRelay(["中挽昼"]) }
            onEvent("专注结束，起来走走吧！")
            if chain { begin(.rest, seconds: min(180, max(1, book.breakMinutes)) * 60, relay: run.relay, at: date) }
        case .rest:
            onEvent("休息结束，准备好下一轮了吗？")
            if chain { begin(.focus, seconds: min(1440, max(1, book.minutes)) * 60, relay: run.relay, at: date) }
        case .countdown: onEvent("时间到！")
        }
    }
    func clockOut() {
        guard notebook.run == nil else { return }
        if notebook.pendingRelay { onRelay(Self.trioNames) }
        var book = notebook
        book.pendingRelay = false
        book.lastPhase = nil
        notebook = book
        onEvent("今天辛苦了。纪念卡已经盖好章！")
    }
    func configure(_ bell: StudyBell, now: Date = Date()) {
        guard let i = notebook.bells.firstIndex(where: { $0.id == bell.id }) else { return }
        var value = bell
        value.due = value.enabled && value.isInterval ? now.addingTimeInterval(Double(value.value) * 60) : nil
        value.sentToday = nil
        notebook.bells[i] = value
        rescheduleReminders()
    }
    func checkReminders(at date: Date = Date()) {
        var book = notebook
        var lines = [String]()
        let day = key(date)
        for i in book.bells.indices where book.bells[i].enabled {
            let bell = book.bells[i]
            if bell.isInterval {
                guard (bell.due ?? .distantPast) <= date else { continue }
                book.bells[i].due = date.addingTimeInterval(Double(max(1, bell.value)) * 60)
            } else if bell.id == "late" {
                guard bell.sentToday != day && calendar.component(.hour, from: date) >= bell.value else { continue }
                book.bells[i].sentToday = day
            } else {
                guard let charge = StudyPower.batteryPercent(), charge <= bell.value, bell.sentToday != day else {
                    continue
                }
                book.bells[i].sentToday = day
            }
            lines.append(bell.prompt)
        }
        for i in book.memos.indices {
            let entry = book.memos[i]
            guard !entry.notified && !entry.done, let deadline = entry.deadline, deadline <= date else { continue }
            book.memos[i].notified = true
            lines.append("提醒 · \(entry.title)")
        }
        guard !lines.isEmpty else { return }
        book.lastReminder = lines.joined(separator: "  ")
        notebook = book
        onEvent(book.lastReminder)
        rescheduleReminders()
    }
    func addMemo(_ raw: String, kind: StudyMemo.Kind, tomorrow: Bool, deadline: Date? = nil) {
        let content = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        let date = Date()
        let start = calendar.startOfDay(for: date)
        let visible = tomorrow ? (calendar.date(byAdding: .day, value: 1, to: start) ?? start) : start
        let reminder = kind == .date ? deadline : nil
        notebook.memos.insert(StudyMemo(title: content, kind: kind, visible: visible, deadline: reminder), at: 0)
        rescheduleReminders()
    }
    func modifyMemo(_ id: UUID, _ change: (inout StudyMemo) -> Void) {
        guard let i = notebook.memos.firstIndex(where: { $0.id == id }) else { return }
        change(&notebook.memos[i])
        rescheduleReminders()
    }
    func removeMemo(_ id: UUID) {
        notebook.memos.removeAll { $0.id == id }
        rescheduleReminders()
    }

    func stopGame() {
        game?.orderOut(nil)
        game?.close()
        game = nil
        gameTitle = nil
    }
    func showGame(_ mode: StudyGameMode) {
        guard !focusing else { return }
        stopGame()
        gameTitle = mode.rawValue
        let panel = StudyGamePanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 324), styleMask: [.titled, .closable, .utilityWindow],
            backing: .buffered, defer: false)
        panel.title = mode.rawValue + " · " + (trio ? "挽昼三人" : pet)
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.appearance = NSApp.keyWindow?.effectiveAppearance
        panel.isMovableByWindowBackground = true
        let dark = panel.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let tint = dark ? Color(red: 0.79, green: 0.96, blue: 0.30) : Color(red: 0.29, green: 0.45, blue: 0.075)
        panel.contentView = NSHostingView(
            rootView: StudyGameBoard(mode: mode, study: self).tint(tint).accentColor(tint))
        if let frame = petFrame(),
            let bounds = NSScreen.screens.first(where: { $0.frame.intersects(frame) })?.visibleFrame
        {
            let w = panel.frame.width
            let h = panel.frame.height
            let proposed = frame.maxX + 12 + w <= bounds.maxX ? frame.maxX + 12 : frame.minX - w - 12
            panel.setFrameOrigin(
                NSPoint(
                    x: min(max(bounds.minX, proposed), bounds.maxX - w),
                    y: min(max(bounds.minY, frame.midY - h / 2), bounds.maxY - h)))
        } else {
            panel.center()
        }
        game = panel
        panel.onClose = { [weak self] in
            self?.game = nil
            self?.gameTitle = nil
        }
        panel.makeKeyAndOrderFront(nil)
    }
}
