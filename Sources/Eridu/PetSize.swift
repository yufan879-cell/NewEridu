import AppKit
import SwiftUI

/// Saved size is the user's requested height in points. A short display or focus
/// mode can limit the panel temporarily without changing that preference.
enum PetSize {
    static let range = 140.0...600.0
    static let standard = 285.0
    static let baselineOffset = 0.018

    static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return standard }
        return min(range.upperBound, max(range.lowerBound, value))
    }

    static func label(_ value: Double) -> String { "\(Int(clamp(value).rounded())) pt" }

    static func display(for position: [Double], screens: [CGRect], fallback: CGRect) -> CGRect {
        guard position.count == 2 else { return fallback }
        let foot = CGPoint(x: position[0] + 0.5, y: position[1] + 0.5)
        return screens.first { $0.contains(foot) } ?? fallback
    }

    static func panel(_ value: Double, in screen: CGRect, focus: Bool, wide: Bool, aspect: Double) -> CGSize {
        let height = min(clamp(value), screen.height * 0.76) * (focus ? 0.76 : 1)
        let ratio = wide ? max(0.88, aspect * 1.07) : 0.88
        return CGSize(width: min(screen.width * 0.65, height * ratio), height: height * 1.25)
    }

    static func fittedHeight(_ size: CGSize, aspect: Double) -> Double {
        min(size.height * 0.80, size.width * 0.91 / max(0.1, aspect))
    }

    /// Keep one floating-point anchor across a drag. Recomputing it from each
    /// pixel-rounded NSWindow frame makes the character drift on a long pinch.
    struct Anchor {
        let screen: CGRect
        let aspect: Double
        let center: Double
        let baseline: Double
        let docked: Bool
        var frame: CGRect

        init(_ frame: CGRect, screen: CGRect, aspect: Double) {
            self.frame = frame
            self.screen = screen
            self.aspect = aspect
            center = frame.midX
            // drawPet insets the image by 4.5% on each side. The user's foot
            // correction is constant across sizes and cancels in the delta.
            baseline = frame.minY + fittedHeight(frame.size, aspect: aspect) * (0.045 - baselineOffset)
            docked = abs(frame.minY - screen.minY) < 0.5
        }

        func fit(_ size: CGSize, avoiding others: [CGRect] = []) -> CGRect {
            let y = docked ? screen.minY : baseline - fittedHeight(size, aspect: aspect) * (0.045 - baselineOffset)
            let desired = CGRect(x: center - size.width / 2, y: y, width: size.width, height: size.height)
            let target = ScreenLayout.constrained(desired, screens: [screen], primary: screen)
            let occupied = others.map { $0.insetBy(dx: $0.width * 0.19, dy: 8) }
            func overlaps(_ frame: CGRect) -> Bool {
                let body = frame.insetBy(dx: frame.width * 0.19, dy: 8)
                return occupied.contains { $0.intersects(body) }
            }
            guard overlaps(target) else { return target }
            // Only relocate this actor. Keep the same floor and choose the
            // nearest free interval if enlarging would cover a teammate.
            var nearest = target
            var distance = Double.infinity
            for peer in occupied {
                let left = peer.minX - size.width * 0.81 - 1
                let right = peer.maxX - size.width * 0.19 + 1
                for x in [left, right] {
                    let candidate = CGRect(origin: CGPoint(x: x, y: target.minY), size: size)
                    let gap = abs(candidate.midX - center)
                    if gap < distance, screen.contains(candidate), !overlaps(candidate) {
                        nearest = candidate
                        distance = gap
                    }
                }
            }
            return nearest
        }
    }
}

extension Companion {
    func panelSize(_ requested: Double, in screen: CGRect) -> CGSize {
        let wide = name == "蕾米埃尔" && room.style(name) == "原图"
        return PetSize.panel(requested, in: screen, focus: room.prefs.mode == "专注", wide: wide, aspect: model.aspect)
    }
}

extension Room {
    /// Resize only this panel. A global refresh would also cancel other actors'
    /// walks and move their panels back to their last saved origins.
    func resizePet(_ name: String, to requested: Double) {
        guard requested.isFinite, var option = prefs.options[name] else { return }
        let value = PetSize.clamp(requested)
        guard option.size != value else { return }
        option.size = value
        guard let desk = controller, let pet = desk.pets[name], let panel = pet.window,
            let screen = (panel.screen ?? NSScreen.main)?.visibleFrame
        else {
            prefs.options[name] = option
            return
        }
        guard pet.acceptsResize else { return }
        pet.finishWalk(save: false)
        if pet.drift != 0 {
            pet.drift = 0
            if ["行走", "奔跑"].contains(pet.action) {
                pet.action = ""
                pet.mood = "平静"
                pet.priority = 0
                pet.until = 0
            }
        }
        pet.nextIdle = max(pet.nextIdle, instant + 5)
        var anchor = pet.resizeAnchor ?? .init(panel.petFrame, screen: screen, aspect: pet.model.aspect)
        if anchor.frame != panel.petFrame || anchor.screen != screen || anchor.aspect != pet.model.aspect {
            anchor = .init(panel.petFrame, screen: screen, aspect: pet.model.aspect)
        }
        let peers = desk.panels.values.filter { $0 !== panel && $0.isVisible && !option.locked }.map(\.petFrame)
        let target = anchor.fit(pet.panelSize(value, in: screen), avoiding: peers)
        if panel.petFrame != target { panel.placePet(target) }
        anchor.frame = panel.petFrame
        pet.resizeAnchor = anchor
        option.lastPosition = [panel.petFrame.minX, panel.petFrame.minY]
        prefs.options[name] = option
        pet.arrange()
        pet.lastRender = 0
        pet.effect.needsDisplay = true
        if !invisible && !desk.suspended && !pet.model.isHidden {
            pet.model.update(pet.model.pose)
        }
    }
}

private final class SizeMenuSlider: NSView {
    let slider = NSSlider()
    let readout = NSTextField(labelWithString: "")
    let actor: String
    var onChange: ((Double) -> Void)?

    init(actor: String) {
        self.actor = actor
        super.init(frame: NSRect(x: 0, y: 0, width: 244, height: 58))
        let name = NSTextField(labelWithString: room.display(actor))
        name.font = .systemFont(ofSize: 13, weight: .semibold)
        name.lineBreakMode = .byTruncatingTail
        name.frame = NSRect(x: 17, y: 32, width: 141, height: 19)
        readout.frame = NSRect(x: 160, y: 32, width: 67, height: 19)
        readout.alignment = .right
        readout.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        slider.frame = NSRect(x: 16, y: 5, width: 212, height: 24)
        slider.minValue = PetSize.range.lowerBound
        slider.maxValue = PetSize.range.upperBound
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(slide)
        slider.setAccessibilityLabel(room.display(actor) + "的桌宠大小")
        slider.toolTip = "拖动滑杆即可在桌面预览"
        addSubview(name)
        addSubview(readout)
        addSubview(slider)
        sync()
    }
    required init?(coder: NSCoder) { fatalError() }

    func sync() {
        let size = room.opt(actor).size
        slider.doubleValue = size
        readout.stringValue = PetSize.label(size)
        onChange?(size)
    }

    @objc private func slide() {
        room.resizePet(actor, to: slider.doubleValue.rounded())
        sync()
    }
}

extension PetSize {
    static func menu(for name: String, includeTeam: Bool = false, actorTitle: Bool = false) -> NSMenuItem {
        let label = actorTitle ? room.display(name) : "桌宠大小"
        let entry = NSMenuItem(title: label, action: nil, keyEquivalent: "")
        entry.image = NSImage(systemSymbolName: "arrow.up.left.and.arrow.down.right", accessibilityDescription: nil)
        let list = NSMenu()
        list.autoenablesItems = false
        entry.submenu = list
        let controls = SizeMenuSlider(actor: name)
        let row = NSMenuItem()
        row.view = controls
        list.addItem(row)
        list.addItem(.separator())
        let plus = MenuAction("放大 25 pt", "plus") { room.resizePet(name, to: room.opt(name).size + 25) }
        let minus = MenuAction("缩小 25 pt", "minus") { room.resizePet(name, to: room.opt(name).size - 25) }
        list.addItem(plus)
        list.addItem(minus)
        list.addItem(.separator())
        let options = [("小巧", 180.0), ("恢复默认", standard), ("大号", 400.0), ("特大", 540.0)]
        var items = [MenuAction]()
        for (title, value) in options {
            let item = MenuAction(title + " · " + PetSize.label(value)) { room.resizePet(name, to: value) }
            list.addItem(item)
            items.append(item)
        }
        controls.onChange = { [weak entry] value in
            entry?.title = label + " · " + PetSize.label(value)
            plus.isEnabled = value < range.upperBound
            minus.isEnabled = value > range.lowerBound
            for (item, option) in zip(items, options) {
                item.state = value.rounded() == option.1 ? .on : .off
            }
        }
        controls.sync()
        if includeTeam {
            let others = room.prefs.active.filter { $0 != name }
            if !others.isEmpty {
                list.addItem(.separator())
                for other in others { list.addItem(menu(for: other, actorTitle: true)) }
            }
        }
        return entry
    }
}

struct PetSizeControl: View {
    let name: String
    var compact = false
    @ObservedObject var session = room
    private var size: Double { session.opt(name).size }
    private var binding: Binding<Double> {
        Binding(get: { size.rounded() }, set: { session.resizePet(name, to: $0.rounded()) })
    }
    private var help: String {
        if !session.prefs.active.contains(name) { return "大小已按角色单独保存，上桌后生效。" }
        if session.prefs.mode == "专注" { return "专注时会临时缩小，退出专注后恢复。" }
        if let screen = session.controller?.pets[name]?.window?.screen, size > screen.visibleFrame.height * 0.76 {
            return "当前屏幕高度有限，已按可用空间缩小显示。"
        }
        return "也可以右键选择「桌宠大小」，或在桌宠上用双指捏合。"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: compact ? 6 : 10) {
                if !compact { Label("桌宠大小", systemImage: "arrow.up.left.and.arrow.down.right").font(.headline) }
                Slider(value: binding, in: PetSize.range)
                    .frame(minWidth: compact ? 74 : 90, maxWidth: compact ? 120 : .infinity)
                    .accessibilityLabel(session.display(name) + "的桌宠大小")
                    .accessibilityValue(PetSize.label(size))
                Text(PetSize.label(size)).monospacedDigit().frame(width: 52, alignment: .trailing)
                if !compact {
                    Stepper("微调", value: binding, in: PetSize.range, step: 1).labelsHidden()
                }
                Button {
                    session.resizePet(name, to: PetSize.standard)
                } label: {
                    if compact { Image(systemName: "arrow.counterclockwise") } else { Text("恢复默认") }
                }.disabled(size == PetSize.standard)
                    .help("恢复到 " + PetSize.label(PetSize.standard))
                    .accessibilityLabel(session.display(name) + "恢复默认大小")
            }
            if !compact { Text(help).font(.caption).foregroundStyle(.secondary) }
        }
    }
}
