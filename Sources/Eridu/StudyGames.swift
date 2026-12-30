import AppKit
import SwiftUI

private typealias PlayState<T> = SwiftUI.State<T>

enum StudyGameMode: String, CaseIterable, Identifiable {
    case bug = "一起捉虫"
    case hide = "捉迷藏"
    case janken = "猜拳"
    case falling = "接住星星"
    case find = "寻找道具"
    case chase = "光标追逐"
    case reaction = "反应挑战"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .bug: return "ladybug.fill"
        case .hide: return "shippingbox.fill"
        case .janken: return "hand.raised.fill"
        case .falling: return "star.fill"
        case .find: return "magnifyingglass"
        case .chase: return "cursorarrow.motionlines"
        case .reaction: return "bolt.fill"
        }
    }
    var hint: String {
        switch self {
        case .bug: return "点击飞过的小虫，抓空会扣分。"
        case .hide: return "猜猜我藏在哪只箱子里？"
        case .janken: return "出拳吧，赢一局记一分。"
        case .falling: return "左右移动指针，让篮子接住星星。"
        case .find: return "找到图案不同的那一枚。"
        case .chase: return "让光标追上移动的纸飞机。"
        case .reaction: return "等到绿色亮起后再点击。"
        }
    }
}

final class StudyGamePanel: NSPanel {
    var onClose: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
    override func close() {
        onClose?()
        onClose = nil
        contentView = nil
        super.close()
    }
}

/// Self-contained play field. Mouse movements originate inside this view.
/// No input taps or global keyboard monitors are installed.
struct StudyGameBoard: View {
    let mode: StudyGameMode
    @ObservedObject var study: Study
    @PlayState private var session = UUID()
    @PlayState private var start = Date()
    @PlayState private var seconds = 20.0
    @PlayState private var score = 0
    @PlayState private var point = CGPoint(x: 185, y: 50)
    @PlayState private var lastTouch = CGPoint.zero
    @PlayState private var target = 1
    @PlayState private var slide = 178.0
    @PlayState private var flash = 0.0
    @PlayState private var reveal = false
    @PlayState private var result = ""
    @PlayState private var peeking = false
    @PlayState private var next = Date()
    @PlayState private var go: Date?
    @PlayState private var cursor: CGPoint?
    @PlayState private var lastEvent = Date.distantPast
    @PlayState private var iconSet = 0
    private let width = 380.0
    private let height = 205.0
    private let symbols = [
        ["leaf.fill", "leaf"], ["bell", "bell.fill"], ["moon.stars", "moon"], ["pencil", "pencil.line"],
        ["heart", "heart.fill"],
    ]
    private var style: (String, String) {
        if study.trio { return ("中挽昼赶虫，小挽昼拦截，大挽昼收尾！", "person.3.fill") }
        switch study.pet {
        case "星见雅": return ("收刀。已经在盒子里了。", "bolt.fill")
        case "仪玄": return ("一纸灵符，青溟鸟也来帮忙。", "bird.fill")
        case "叶瞬光": return ("原来你藏在书签后面呀。", "book.closed.fill")
        case "大挽昼": return ("方向判断正确，下一只。", "scope")
        case "中挽昼": return ("追上啦！再来一只！", "figure.run")
        case "小挽昼": return ("盾牌接住了！", "shield.fill")
        case "千夏": return ("在谱纸上画个圈，捉住你啦。", "pencil.tip")
        case "蕾米埃尔": return ("看那边……其实早就抓到啦。", "sparkles")
        default: return ("抓到了！", "checkmark.circle")
        }
    }
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(mode.hint).font(.callout)
                Spacer()
                Text("\(Int(ceil(seconds))) 秒").monospacedDigit().foregroundStyle(.secondary)
                Text("\(score) 分").font(.headline.monospacedDigit())
            }
            ZStack {
                RoundedRectangle(cornerRadius: 16).fill(Color.accentColor.opacity(0.075))
                Canvas { context, size in
                    for x in stride(from: 8, to: Int(size.width), by: 17) {
                        for y in stride(from: 9, to: Int(size.height), by: 17) {
                            context.fill(
                                Path(ellipseIn: CGRect(x: CGFloat(x), y: CGFloat(y), width: 1.4, height: 1.4)),
                                with: .color(.secondary.opacity(0.22)))
                        }
                    }
                }.allowsHitTesting(false)
                if seconds > 0 && (mode == .bug || mode == .chase || mode == .falling) {
                    HStack(spacing: -10) {
                        ForEach(study.trio ? Study.trioNames : [study.pet], id: \.self) { name in
                            if let photo = studyPortrait(name) {
                                Image(nsImage: photo).resizable().scaledToFit().frame(width: 72, height: 94)
                            }
                        }
                    }
                    .opacity(0.48).position(x: study.trio ? 101 : 51, y: height - 44)
                    .allowsHitTesting(false)
                }
                if seconds > 0 {
                    field
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: score > 0 ? "rosette" : "sparkles").font(.system(size: 32))
                        Text("本轮 \(score) 分").font(.title2.bold())
                        Button("再来一轮") { session = UUID() }.buttonStyle(.borderedProminent)
                    }
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(alignment: .bottom) {
                if peeking, seconds > 0 {
                    Text("记住我藏的位置").font(.caption.bold()).padding(.horizontal, 9).padding(.vertical, 4).background(
                        .thinMaterial, in: Capsule()
                    ).padding(.bottom, 5).allowsHitTesting(false)
                }
            }
            HStack {
                Text(result.isEmpty ? "本轮 20 秒，随时按 Esc 退出。" : result).font(.caption).lineLimit(2)
                Spacer()
                Button("结束") { study.stopGame() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        .frame(width: 420, height: 324)
        .task(id: session) {
            reset()
            while !Task.isCancelled, seconds > 0 {
                try? await Task.sleep(
                    nanoseconds: (mode == .chase || mode == .falling || mode == .bug || mode == .reaction)
                        ? 40_000_000 : 100_000_000)
                if Task.isCancelled { return }
                tick(Date())
            }
        }
    }

    @ViewBuilder private var field: some View {
        switch mode {
        case .bug, .chase:
            ZStack {
                Circle().fill(Color.accentColor.opacity(0.2)).frame(width: 46, height: 46).position(point)
                Image(systemName: mode == .bug ? "ladybug.fill" : "paperplane.fill")
                    .font(.system(size: 24)).foregroundStyle(mode == .bug ? Color.orange : Color.blue)
                    .rotationEffect(.degrees(sin(seconds * 9) * 12)).position(point)
                if flash > 0 {
                    Circle().stroke(Color.accentColor, lineWidth: 3).frame(
                        width: 62 - 34 * flash, height: 62 - 34 * flash
                    ).position(lastTouch)
                    Image(systemName: style.1).font(.title).position(x: lastTouch.x, y: lastTouch.y - 35 + 30 * flash)
                }
            }
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .onTapGesture { p in
                guard mode == .bug else { return }
                if distance(p, point) <= 28 {
                    hit(p, style.0)
                    move()
                } else {
                    miss("扑空了，再试一次。")
                }
            }
            .onContinuousHover { state in
                if case .active(let p) = state { cursor = p } else { cursor = nil }
            }
        case .hide:
            HStack(spacing: 9) {
                ForEach(0..<4, id: \.self) { i in
                    Button {
                        guard !reveal && !peeking else { return }
                        reveal = true
                        if i == target { hit(.zero, "被你发现啦！") } else { miss("这里没有，再找找。") }
                        next = Date().addingTimeInterval(1.1)
                    } label: {
                        Group {
                            if (reveal || peeking) && i == target, let portrait = studyPortrait(study.pet) {
                                Image(nsImage: portrait).resizable().scaledToFit()
                            } else {
                                Image(
                                    systemName: (reveal || peeking) && i == target
                                        ? "star.fill" : reveal ? "shippingbox" : "shippingbox.fill"
                                ).font(.largeTitle)
                            }
                        }.frame(width: 58, height: 94)
                    }.buttonStyle(.borderless)
                }
            }
        case .janken:
            HStack(spacing: 26) {
                let hands = ["石头", "剪刀", "布"]
                ForEach(0..<3, id: \.self) { i in
                    Button {
                        guard !reveal else { return }
                        reveal = true
                        let opponent = Int.random(in: 0..<3)
                        let reply = "我出\(hands[opponent])。"
                        if opponent == i {
                            result = reply + "平局！"
                        } else if opponent == (i + 1) % 3 {
                            hit(.zero, reply + "你赢了！")
                        } else {
                            result = reply + "我赢啦！"
                        }
                        next = Date().addingTimeInterval(0.5)
                    } label: {
                        VStack(spacing: 8) {
                            Text(["✊", "✌️", "🖐️"][i]).font(.system(size: 35))
                            Text(hands[i])
                        }.padding(7)
                    }.disabled(reveal)
                }
            }
        case .falling:
            ZStack {
                Image(systemName: "star.fill").font(.title2).foregroundStyle(.orange).position(point)
                RoundedRectangle(cornerRadius: 5).fill(Color.accentColor).frame(width: 76, height: 12).position(
                    x: slide, y: height - 19)
            }
            .frame(width: width, height: height).contentShape(Rectangle())
            .onContinuousHover { if case .active(let p) = $0 { slide = min(width - 38, max(38, p.x)) } }
        case .find:
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(42)), count: 6), spacing: 10) {
                ForEach(0..<18, id: \.self) { i in
                    Button {
                        if target == i {
                            hit(.zero, "眼力真好！")
                            target = Int.random(in: 0..<18)
                            iconSet = (iconSet + 1) % symbols.count
                        } else {
                            miss("再看看图案的细节。")
                        }
                    } label: {
                        Image(systemName: symbols[iconSet][target == i ? 1 : 0]).font(.title2).frame(
                            width: 35, height: 27)
                    }
                }
            }
        case .reaction:
            Button {
                let now = Date()
                if let lit = go {
                    let ms = max(0, Int(now.timeIntervalSince(lit) * 1000))
                    hit(.zero, "用时 \(ms) 毫秒")
                } else {
                    miss("抢跑！等绿色亮起。")
                }
                go = nil
                next = now.addingTimeInterval(Double.random(in: 1.0...3.4))
            } label: {
                Text(go != nil ? "现在点击！" : "等待绿灯…").font(.title2.bold()).frame(width: 210, height: 95)
                    .foregroundStyle(.white).background(
                        go != nil ? Color.green : Color.gray, in: RoundedRectangle(cornerRadius: 20))
            }.buttonStyle(.plain)
        }
    }

    private func reset() {
        start = Date()
        score = 0
        seconds = 20
        peeking = mode == .hide
        result = ""
        reveal = false
        flash = 0
        target = Int.random(in: 0..<(mode == .find ? 18 : 4))
        move()
        go = nil
        next = start.addingTimeInterval(mode == .hide ? 0.70 : Double.random(in: 1...2.8))
    }
    private func move() {
        point = CGPoint(
            x: Double.random(in: 25...(width - 25)), y: mode == .falling ? 10 : Double.random(in: 30...(height - 40)))
        next = Date().addingTimeInterval(1.4)
    }
    private func distance(_ p: CGPoint, _ q: CGPoint) -> CGFloat { hypot(p.x - q.x, p.y - q.y) }
    private func hit(_ p: CGPoint, _ line: String) {
        score += 1
        lastTouch = p
        flash = 1
        result = line
        if Date().timeIntervalSince(lastEvent) > 1.2 {
            study.onEvent(line)
            lastEvent = Date()
        }
    }
    private func miss(_ line: String) {
        score = max(0, score - 1)
        result = line
        if Date().timeIntervalSince(lastEvent) > 1.2 {
            study.onEvent(line)
            lastEvent = Date()
        }
    }
    private func tick(_ now: Date) {
        let elapsed = max(0, now.timeIntervalSince(start))
        let dt = min(0.1, max(0, elapsed - (20 - seconds)))
        seconds = max(0, 20 - elapsed)
        flash = max(0, flash - dt * 2.8)
        if seconds <= 0 {
            let best = max(score, study.notebook.scores[mode.rawValue, default: 0])
            study.notebook.scores[mode.rawValue] = best
            result = "个人最佳 \(best) 分"
            study.onEvent(score > 0 ? "收工！这一轮拿到了 \(score) 分。" : "下次再试，我陪你。")
            return
        }
        switch mode {
        case .reaction:
            if now >= next && go == nil { go = now }
        case .bug:
            if now >= next {
                move()
            } else {
                point.x = min(width - 23, max(23, point.x + sin(elapsed * 6) * dt * 55))
                point.y = min(height - 25, max(25, point.y + cos(elapsed * 4) * dt * 42))
            }
        case .chase:
            point.x = width / 2 + sin(elapsed * 2.9) * (width / 2 - 27)
            point.y = height / 2 + sin(elapsed * 4.3) * (height / 2 - 27)
            if let p = cursor, distance(p, point) < 22 && distance(p, lastTouch) > 20 && flash == 0 {
                hit(point, "追上了！")
            }
        case .falling:
            point.y += dt * (155 + elapsed * 7)
            if point.y >= height - 26 {
                if abs(slide - point.x) <= 42 { hit(point, "稳稳接住！") } else { miss("差一点点。") }
                move()
            }
        case .hide, .janken:
            if peeking && now >= next { peeking = false }
            if reveal && now >= next {
                reveal = false
                target = Int.random(in: 0..<4)
                peeking = mode == .hide
                next = now.addingTimeInterval(max(0.15, 0.68 - elapsed * 0.03))
            }
        case .find: break
        }
    }
}
