import SwiftUI

/// Sketch on a normalized canvas; never pass a user's original to an editor or write into it.
private final class FlowInk: ObservableObject {
    struct Stroke {
        var points: [CGPoint]
        var color: Int
        var width: CGFloat
    }
    static let colors: [NSColor] = [.systemRed, .systemYellow, .systemBlue, .systemGreen, .white, .black]
    @Published var strokes: [Stroke] = []
    @Published var selected = 0
    @Published var pen: CGFloat = 4
    let image: CGImage
    let size: CGSize
    init(_ image: CGImage) {
        self.image = image
        let k = min(680 / CGFloat(image.width), 430 / CGFloat(image.height))
        size = CGSize(width: CGFloat(image.width) * k, height: CGFloat(image.height) * k)
    }
    func flatten() throws -> CGImage {
        let w = image.width
        let h = image.height
        guard
            let canvas = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4 * w,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw FlowError("无法建立标注画布") }
        canvas.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        canvas.setLineJoin(.round)
        canvas.setLineCap(.round)
        for s in strokes {
            canvas.setStrokeColor(Self.colors[s.color].cgColor)
            canvas.setLineWidth(s.width * CGFloat(w) / size.width)
            canvas.addLines(between: s.points.map { CGPoint(x: $0.x * CGFloat(w), y: (1 - $0.y) * CGFloat(h)) })
            canvas.strokePath()
        }
        guard let output = canvas.makeImage() else { throw FlowError("无法渲染标注") }
        return output
    }
}
private struct FlowMarkup: View {
    @ObservedObject var ink: FlowInk
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                ForEach(FlowInk.colors.indices, id: \.self) { i in
                    Button {
                        ink.selected = i
                    } label: {
                        Circle().fill(Color(nsColor: FlowInk.colors[i])).frame(width: 18, height: 18)
                            .overlay(Circle().stroke(Color.accentColor, lineWidth: ink.selected == i ? 2 : 0))
                    }.buttonStyle(.plain)
                }
                Slider(value: $ink.pen, in: 1...16).frame(width: 100)
                Button("撤销") { if !ink.strokes.isEmpty { ink.strokes.removeLast() } }.disabled(ink.strokes.isEmpty)
            }
            Image(decorative: ink.image, scale: 1).resizable().frame(width: ink.size.width, height: ink.size.height)
                .overlay {
                    Canvas { ctx, size in
                        for s in ink.strokes {
                            var path = Path()
                            path.addLines(s.points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) })
                            ctx.stroke(
                                path, with: .color(Color(nsColor: FlowInk.colors[s.color])),
                                style: StrokeStyle(lineWidth: s.width, lineCap: .round, lineJoin: .round))
                        }
                    }
                }
                .clipped().contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { v in
                        func point(_ p: CGPoint) -> CGPoint {
                            CGPoint(x: p.x / ink.size.width, y: p.y / ink.size.height)
                        }
                        if v.translation == .zero || ink.strokes.isEmpty {
                            ink.strokes.append(
                                .init(points: [point(v.startLocation)], color: ink.selected, width: ink.pen))
                        }
                        ink.strokes[ink.strokes.count - 1].points.append(point(v.location))
                    })
        }
    }
}

extension FlowHub {
    func markup(_ file: URL) {
        message = "正在准备画布…"
        DispatchQueue.global(qos: .userInitiated).async {
            let engine = FlowImaging(FlowGate(), { _ in })
            do {
                let image = try engine.read(file, FlowNode(.image))
                DispatchQueue.main.async {
                    self.message = ""
                    let ink = FlowInk(image)
                    let dialog = NSAlert()
                    dialog.messageText = "标注图片"
                    dialog.informativeText = "在图上拖动画笔。保存后，列表中对应的输入会切换为新增 PNG 副本。"
                    let view = NSHostingView(rootView: FlowMarkup(ink: ink))
                    view.frame = CGRect(x: 0, y: 0, width: max(440, ink.size.width), height: ink.size.height + 50)
                    dialog.accessoryView = view
                    dialog.addButton(withTitle: "保存副本")
                    dialog.addButton(withTitle: "取消")
                    guard dialog.runModal() == .alertFirstButtonReturn else { return }
                    let folder = self.destination
                    DispatchQueue.global(qos: .utility).async {
                        do {
                            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                            let dest = FlowNaming.fresh(folder, file.flowBase + "_标注", "png")
                            try engine.encode(ink.flatten(), dest, 100)
                            DispatchQueue.main.async {
                                if let i = self.inputs.firstIndex(of: file) { self.inputs[i] = dest }
                                self.onResult([dest])
                                self.message = "已保存标注副本 · " + dest.lastPathComponent
                            }
                        } catch { DispatchQueue.main.async { self.message = error.localizedDescription } }
                    }
                }
            } catch { DispatchQueue.main.async { self.message = error.localizedDescription } }
        }
    }
}
