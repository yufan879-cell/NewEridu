#if STATION_VERIFY
    import SwiftUI
    import Foundation
    import AppKit

    let appHome = FileManager.default.temporaryDirectory.appendingPathComponent(
        "Eridu-StationQA-\(UUID().uuidString)", isDirectory: true)
    func petPortrait(_ name: String) -> NSImage? {
        NSImage(contentsOfFile: "Resources/Packs/\(name)/chibi.png")
    }

    @main
    struct StationVerify {
        static var checks = 0
        static func expect(_ label: String, _ expression: @autoclosure () -> Bool) {
            guard expression() else { fatalError("✗ " + label) }
            checks += 1
            print("✓", label)
        }
        static let fm = FileManager.default
        @MainActor static func main() throws {
            try fm.createDirectory(at: appHome, withIntermediateDirectories: false)
            // No operations use the system clipboard, user files or real Trash.
            print("Independent test root", appHome.path)
            let station = Station.shared
            let trash = appHome.appendingPathComponent("FakeTrash")
            try fm.createDirectory(at: trash, withIntermediateDirectories: false)
            station.discard = { source in
                try fm.moveItem(at: source, to: trash.appendingPathComponent(UUID().uuidString))
            }
            var events = [String]()
            station.onReceive = { n, state in events.append("\(n) \(state)") }
            let source = appHome.appendingPathComponent("练习·原件.txt")
            let second = appHome.appendingPathComponent("图片.png")
            let result = appHome.appendingPathComponent("结果.txt")
            let original = Data("数据不能改变，A² + B²。".utf8)
            try original.write(to: source)
            try original.write(to: result)
            let image = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 12, pixelsHigh: 18, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            let png = image.representation(using: .png, properties: [:])!
            try png.write(to: second)
            station.add([source], kind: .file)
            expect("单文件作为引用保存", station.count == 1 && station.lastFile == source && station.temporaryCount == 0)
            station.add([source, second], kind: .file)
            expect("多文件去除路径重复项", station.count == 2 && station.selected.count == 2 && events.last == "2 重复")
            station.results([result])
            expect("结果单独分类", station.items.first?.kind == .result && station.temporaryCount == 0)
            station.clean(station.items, automatic: true)
            expect(
                "清理不能触碰引用和结果",
                (try? Data(contentsOf: source)) == original && (try? Data(contentsOf: result)) == original)
            let b = NSPasteboard.withUniqueName()
            defer { b.releaseGlobally() }
            b.writeObjects([source as NSURL, second as NSURL])
            expect("从私有粘贴板接收一批文件", station.receive(b) && station.selected.count == 2)
            b.clearContents()
            b.setData(png, forType: .png)
            station.defaultMinutes = 10
            expect("接收临时截图", station.receive(b) && station.temporaryCount == 1)
            let shot = station.items[0]
            expect("临时截图内容相符", (try? Data(contentsOf: shot.url)) == png && station.canClean(shot))
            station.isBusy = true
            station.sweep(now: Date().addingTimeInterval(720))
            expect("转换进行中禁止清理", fm.fileExists(atPath: shot.url.path))
            station.isBusy = false
            station.preview = shot.url
            expect("Quick Look 预览期间保护", !station.canClean(shot))
            station.preview = nil
            station.update([shot.id]) { $0.favorite = true }
            station.sweep(now: Date().addingTimeInterval(720))
            expect("已收藏的临时副本不会过期", fm.fileExists(atPath: shot.url.path))
            station.update([shot.id]) { $0.favorite = false }
            station.hold([shot.url])
            station.sweep(now: Date().addingTimeInterval(720))
            expect(
                "拖出和状态不明期间保留",
                fm.fileExists(atPath: shot.url.path) && station.items[0].expires == nil && station.pending.isEmpty)
            station.verifyReceipt([shot.url], result: nil)
            expect("分享取消继续保护", station.pending.isEmpty && station.items[0].protected)
            station.verifyReceipt([shot.url, source], result: [shot.url])
            expect("部分分享成功不视为全部送达", station.pending.isEmpty && station.items[0].protected)
            station.verifyReceipt([shot.url], result: [shot.url])
            expect("完整回调仅产生保留询问", station.pending == [shot.url] && fm.fileExists(atPath: shot.url.path))
            station.resolveShare("稍后")
            station.confirmShared([shot.url])
            station.resolveShare("稍后")
            expect("确认分享后选择稍后仍保留", fm.fileExists(atPath: shot.url.path) && station.pending.isEmpty)
            station.setRetention([shot.id], minutes: 10)
            station.sweep(now: Date().addingTimeInterval(720))
            expect(
                "仅过期临时副本移至模拟废纸篓",
                !fm.fileExists(atPath: shot.url.path) && station.temporaryCount == 0 && station.count == 3)
            b.clearContents()
            b.setString("周末记得带实验报告", forType: .string)
            expect("接收粘贴文本", station.receive(b) && station.items[0].suffix == "TXT")
            let text = station.items[0]
            try original.write(to: text.url)
            station.sweep(now: Date().addingTimeInterval(720))
            expect("手动改动过的副本不自动清理", fm.fileExists(atPath: text.url.path) && !station.canClean(text))
            b.clearContents()
            b.setString("https://example.invalid/material", forType: .URL)
            expect("生成离线链接，不访问网址", station.receive(b) && station.items[0].suffix == "WEBLOC")
            let link = station.items[0]
            try fm.moveItem(at: link.url, to: appHome.appendingPathComponent("original.webloc"))
            try fm.createSymbolicLink(at: link.url, withDestinationURL: source)
            station.sweep(now: Date().addingTimeInterval(720))
            expect("替换为符号链接后拒绝清理", !station.canClean(link) && (try? Data(contentsOf: source)) == original)
            var spoof = link
            spoof.url = source
            spoof.inode = nil
            spoof.updateStats()
            expect("目录外数据不能伪装为临时文件", !station.canClean(spoof))
            let reloaded = Station()
            expect(
                "跨重启恢复文件索引",
                reloaded.count == station.count && reloaded.temporaryCount == 2 && reloaded.defaultMinutes == 10)
            station.removeReferences(Set(station.items.map(\.id)))
            expect(
                "批量移出仅移除引用",
                station.count == 2 && (try? Data(contentsOf: source)) == original
                    && (try? Data(contentsOf: result)) == original)
            try station.mergeReferences(reloaded.items + reloaded.items)
            expect("仅合并本地非临时引用，不重复导入", station.count == 5 && station.temporaryCount == 2)
            verifyStudy()
            if CommandLine.arguments.contains("--render") { verifyViews() }
            if CommandLine.arguments.contains("--snapshots") { try snapshots() }
            if CommandLine.arguments.contains("--realtime") {
                let client = Study.shared
                var events = [[String]]()
                client.onRelay = { events.append($0) }
                client.notebook.auto = false
                client.begin(.focus, seconds: 4, relay: true)
                RunLoop.main.run(until: .now.addingTimeInterval(4.8))
                expect(
                    "真实计时器完整接力",
                    events == [["大挽昼"], ["小挽昼"], ["中挽昼"]] && !client.focusing && client.notebook.lastPhase == .focus)
                client.clockOut()
                expect("真实计时收工盖章", events.last == Study.trioNames)
            }
            print("Checks passed", checks)
        }

        static func verifyStudy() {
            let study = Study.shared
            var handover = [[String]]()
            var messages = [String]()
            study.onRelay = { handover.append($0) }
            study.onEvent = { messages.append($0) }
            let now = Date()
            study.notebook.goal = "验证演示数据"
            study.begin(.focus, seconds: 1500, relay: true, at: now)
            expect("挽昼交班开始", study.focusing && study.remaining == "25:00" && handover == [["大挽昼"]])
            study.tick(now.addingTimeInterval(21))
            let backup = study.snapshot(at: now.addingTimeInterval(21))
            expect(
                "计时中备份归档当前段且不打断学习",
                backup.days.values.reduce(0, +) == 21 && backup.run?.paused == true && study.focusing)
            study.pet = "叶瞬光"
            expect("切换角色不会重置倒计时", study.remaining == "24:39")
            study.togglePause(at: now.addingTimeInterval(75))
            study.tick(now.addingTimeInterval(1075))
            expect("暂停期间保留剩余秒数", study.remaining == "23:45" && !study.focusing && study.totalMinutes == 1)
            let reload = Study()
            expect("重启恢复暂停状态", reload.remaining == "23:45" && reload.notebook.goal == "验证演示数据")
            study.togglePause(at: now.addingTimeInterval(1075))
            expect("接力恢复小挽昼守时", handover.last == ["小挽昼"])
            study.tick(now.addingTimeInterval(2500))
            expect("完成后中挽昼接班", handover.last == ["中挽昼"] && study.totalMinutes == 25 && !study.focusing)
            expect(
                "纪念卡保存三人及主动填写目标",
                study.notebook.cards.first?.names.count == 3 && study.notebook.cards.first?.goal == "验证演示数据")
            study.clockOut()
            expect("收工召集三人", handover.last == Study.trioNames)
            study.begin(.countdown, seconds: 12, relay: false, at: now)
            study.tick(now.addingTimeInterval(13))
            expect("倒计时不计入专注", study.totalMinutes == 25 && study.notebook.lastPhase == .countdown)
            study.notebook.auto = true
            study.begin(.focus, seconds: 120, relay: false, at: now)
            study.tick(now.addingTimeInterval(121))
            expect("自动进入休息", study.notebook.run?.phase == .rest)
            study.tick(now.addingTimeInterval(421))
            expect("休息后自动进入下一轮", study.focusing)
            study.tick(now.addingTimeInterval(80_000))
            expect("长时间休眠不补开多轮", study.notebook.run == nil && study.totalMinutes == 52)
            let tomorrow = Calendar.current.startOfDay(for: now.addingTimeInterval(86400 * 3))
            let previous = tomorrow.addingTimeInterval(-65)
            study.begin(.focus, seconds: 190, relay: false, at: previous)
            study.stop(at: tomorrow.addingTimeInterval(62))
            expect("跨日专注按日归档", study.seconds(on: previous) == 65 && study.seconds(on: tomorrow) == 62)
            study.addMemo("明天翻开", kind: .diary, tomorrow: true)
            expect("明天公开纸条", study.notebook.memos[0].visible > now)
            study.addMemo("实验课", kind: .date, tomorrow: false, deadline: now.addingTimeInterval(2))
            study.checkReminders(at: now.addingTimeInterval(4))
            let announced = messages.count
            study.checkReminders(at: now.addingTimeInterval(6))
            expect("指定日期只触发一次", announced == messages.count && messages.last?.contains("实验课") == true)
            var water = study.notebook.bells[0]
            water.enabled = true
            water.value = 5
            study.configure(water, now: now)
            study.checkReminders(at: now.addingTimeInterval(301))
            expect("间隔提醒", messages.last == water.prompt)
            expect("游戏种类", StudyGameMode.allCases.count == 7)
        }
        /// Render only our own hidden test views. No display or screen capture.
        @MainActor static func snapshots() throws {
            _ = NSApplication.shared
            let study = Study.shared
            let shelf = Station.shared
            shelf.message = ""
            shelf.selected = Set(shelf.items.suffix(2).map(\.id))
            study.notebook.auto = false
            study.notebook.relay = true
            study.notebook.lastPhase = .focus
            study.notebook.pendingRelay = true
            study.notebook.lastReminder = ""
            study.notebook.goal = "整理物理实验的全部数据，整理课堂练习并打印"
            study.notebook.cards[0].names = Study.trioNames
            study.notebook.cards[0].goal = study.notebook.goal
            study.addMemo("明天带上实验记录本。", kind: .todo, tomorrow: false)
            let rendered = ImageRenderer(content: StudyPostcard(card: study.notebook.cards[0], reverse: false))
            rendered.scale = 3
            let result = rendered.cgImage
            expect("纪念卡真实输出尺寸", result?.width == 1260 && result?.height == 672)
            if let result, let png = NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:]) {
                try png.write(to: appHome.appendingPathComponent("card-export.png"))
            }
            for dark in [false, true] {
                func show<V: View>(_ label: String, _ body: V) throws {
                    let frame = NSRect(x: 0, y: 0, width: 710, height: 580)
                    let window = NSWindow(
                        contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
                    window.isReleasedWhenClosed = false
                    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                    let root = body.frame(width: 710, height: 580).background(Color(nsColor: .windowBackgroundColor))
                        .environment(\.colorScheme, dark ? .dark : .light)
                        .tint(
                            dark ? Color(red: 0.72, green: 0.92, blue: 0.14) : Color(red: 0.28, green: 0.44, blue: 0.09)
                        )
                        .accentColor(
                            dark ? Color(red: 0.72, green: 0.92, blue: 0.14) : Color(red: 0.28, green: 0.44, blue: 0.09)
                        )
                    let host = NSHostingView(rootView: root)
                    host.frame = frame
                    window.contentView = host
                    host.layoutSubtreeIfNeeded()
                    RunLoop.current.run(until: Date().addingTimeInterval(0.13))
                    host.displayIfNeeded()
                    if let rep = host.bitmapImageRepForCachingDisplay(in: frame) {
                        host.cacheDisplay(in: frame, to: rep)
                        let name = (dark ? "D-" : "L-") + label + ".png"
                        try rep.representation(using: .png, properties: [:])?.write(
                            to: appHome.appendingPathComponent(name))
                    }
                    window.close()
                }
                try show("files", StationPage(storage: false))
                try show("storage", StationPage(storage: true))
                for i in 0...3 { try show("study-\(i)", StudyPage(section: i)) }
                try show("card", StudyPostcard(card: study.notebook.cards[0], reverse: false))
                for m in StudyGameMode.allCases { try show(m.rawValue, StudyGameBoard(mode: m, study: study)) }
            }
        }
        @MainActor static func verifyViews() {
            _ = NSApplication.shared
            for section in 0...3 {
                let host = NSHostingView(rootView: StudyPage(section: section).frame(width: 690, height: 580))
                expect("学习视图 \(section) 可布局", host.fittingSize.width >= 690)
            }
            for storage in [true, false] {
                let host = NSHostingView(rootView: StationPage(storage: storage).frame(width: 690, height: 580))
                expect("文件视图 storage=\(storage) 可布局", host.fittingSize.width >= 690)
            }
            for mode in StudyGameMode.allCases {
                let view = NSHostingView(rootView: StudyGameBoard(mode: mode, study: Study.shared))
                expect("小游戏「\(mode.rawValue)」可布局", view.fittingSize.width >= 400)
            }
        }
    }
#endif
