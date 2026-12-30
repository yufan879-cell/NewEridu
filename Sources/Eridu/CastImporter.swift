import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Finder may deliver two documents in one event, or in two consecutive events.
/// Serialize installs so neither activation invalidates the other one's snapshot.
final class CastImporter: ObservableObject {
    static let shared = CastImporter()
    @Published private(set) var progress: Double?
    @Published private(set) var message = ""
    @Published private(set) var failed = false
    @Published private(set) var current: MediaArchive = .visual
    private var pending: [URL] = []
    private var working: URL?
    var busy: Bool { working != nil }
    func clear() { message = "" }

    func choose() { choose(.visual) }
    func chooseVoice() { choose(.voice) }

    private func choose(_ kind: MediaArchive) {
        guard !isAudit, !busy else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: kind.ext) ?? .data]
        panel.prompt = "导入" + kind.title
        panel.message = "选择配套的 .\(kind.ext) 文件。首次安装建议预留 \(kind.space) 空间。"
        if panel.runModal() == .OK, let url = panel.url { enqueue([url]) }
    }

    func enqueue(_ urls: [URL]) {
        guard !isAudit || (room.controller?.noWindows == true && CommandLine.arguments.contains("--cast-open-check"))
        else { return }
        for url in urls where MediaArchive.type(of: url) != nil && working != url && !pending.contains(url) {
            pending.append(url)
        }
        guard !busy, !pending.isEmpty else { return }
        if !isAudit { room.open(.home) }
        clear()
        failed = false
        startNext()
    }

    private func startNext() {
        let url = pending.removeFirst()
        guard let kind = MediaArchive.type(of: url) else { return }
        working = url
        current = kind
        progress = 0
        let revision = room.libraryRevision
        let oldVoice = VoiceLibrary.root
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result {
                try kind.install(url) { fraction in
                    DispatchQueue.main.async { self.progress = fraction }
                }
            }
            DispatchQueue.main.async {
                let status: String
                do {
                    let root = try result.get()
                    switch kind {
                    case .visual:
                        guard room.libraryRevision == revision else {
                            throw KitError("导入期间已切换角色库，保留当前选择。可再次打开资源包。")
                        }
                        try LocalLibrary.activateImported(root)
                        status = "八位伙伴已就位 · 18 套动态衣装 · 20 段待机。"
                    case .voice:
                        guard VoiceLibrary.root == oldVoice else {
                            throw KitError("导入期间已切换语音库，保留当前选择。可再次打开语音包。")
                        }
                        try VoiceLibrary.activateImported(root)
                        status = "八人语音已就位 · 中文 7,897 段 · 日文 7,071 段。"
                    }
                } catch {
                    self.failed = true
                    status = kind.title + "未导入。" + error.localizedDescription
                }
                self.message += (self.message.isEmpty ? "" : "\n") + status
                self.working = nil
                if !self.pending.isEmpty {
                    self.startNext()
                    return
                }
                self.progress = nil
                if !self.failed, room.page == .home { room.page = kind == .voice ? .sound : .people }
            }
        }
    }
}

struct CastButton: View {
    @ObservedObject private var importer = CastImporter.shared
    var body: some View {
        Button(action: importer.choose) {
            Label("导入八人包", systemImage: "person.2.badge.plus")
        }.disabled(importer.busy).help("选择 .eridupack 文件导入八位角色、衣装与待机。配音可单独安装。")
    }
}

struct VoiceButton: View {
    @ObservedObject private var importer = CastImporter.shared
    var body: some View {
        Button(action: importer.chooseVoice) {
            Label("导入语音包", systemImage: "waveform.badge.plus")
        }.disabled(importer.busy).help("选择 .eriduvoice 文件导入八位角色的中日语音、字幕与动作配音。")
    }
}

struct CastStatus: View {
    @ObservedObject private var importer = CastImporter.shared
    var body: some View {
        if let fraction = importer.progress {
            HStack {
                Text("正在校验并导入" + importer.current.title)
                ProgressView(value: fraction).frame(maxWidth: 240)
                Text("\(Int(100 * fraction))%").monospacedDigit()
            }.padding(.bottom, 12)
        } else if !importer.message.isEmpty {
            HStack(spacing: 10) {
                Image(systemName: importer.failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(importer.failed ? Color.orange : Color.green)
                Text(importer.message).font(.callout).textSelection(.enabled)
                Spacer()
                Button("知道了") { importer.clear() }
            }.padding(.horizontal, 25).padding(.bottom, 12)
        }
    }
}
