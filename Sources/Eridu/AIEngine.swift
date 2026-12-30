import AVFoundation
import AppKit

let aiHome = appHome.appendingPathComponent("AI", isDirectory: true)
let aiVoices: Set<String> = ["千夏", "叶瞬光", "蕾米埃尔", "大挽昼", "中挽昼", "小挽昼"]
// User-selected art directories must never supply executable code.
let aiEngine = bundledResources.appendingPathComponent("AI/Engine")
let hasBundledAI = fm.fileExists(atPath: aiEngine.appendingPathComponent("backend.py").path)
enum AIMode: String, Codable, CaseIterable {
    case eco = "省电"
    case balanced = "均衡"
    case fast = "高性能"
    var key: String { self == .eco ? "eco" : self == .fast ? "fast" : "balanced" }
    var timeout: Double { self == .eco ? 75 : self == .balanced ? 480 : .infinity }
}
struct AISettings: Codable, Equatable {
    static let downloads = fm.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    var enabled = false, history = true, remember = false, pauseMemory = false, read = false
    // Nil preserves the adaptive mode for settings written before 0.16.
    var waitForSpeech: Bool?
    var mode = AIMode.balanced
    var chat = downloads.appendingPathComponent("Qwen3.5-4B/Qwen3.5-4B-Q4_K_M.gguf").path
    var tts = downloads.appendingPathComponent("Qwen3-TTS-12Hz-0.6B-Base").path
    var pinned = false, seconds = 45.0, gestures = true
    var proactive = false, proactiveVoice = false, cooldown = 120, daily = 3, quietStart = 22, quietEnd = 9
    var companions = roster, lastDate = "", times = 0, lastAuto = Date.distantPast
    var taskConsent = false, focusConsent = false
    static let file = aiHome.appendingPathComponent("Settings/AI.json")
    var arguments: [String] { [aiHome.path, assetsRoot.path, chat, tts, mode.key] }
    static func setup() {
        for item in [
            "Profiles", "Knowledge", "Memory", "Conversations", "VoiceProfiles", "Cache", "Settings", "Logs",
            "Adapters",
        ] {
            try? fm.createDirectory(
                at: aiHome.appendingPathComponent(item), withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
        }
    }
}

// The backend is a child process, never a server. All requests have a generation
// id. A late line from a retiring subprocess must not affect a new session.
final class AIEngine {
    private var process: Process?
    private var writer: FileHandle?
    private let serial = DispatchQueue(label: "local.eridu.ai.write", qos: .userInitiated)
    private var fingerprint = [String]()
    var receive: ([String: Any]) -> Void = { _ in }
    var failure: (String) -> Void = { _ in }
    var running: Bool { process?.isRunning == true }
    var pid: Int32 { process?.processIdentifier ?? 0 }

    private func start(_ settings: AISettings) throws {
        let args = settings.arguments
        if running && args == fingerprint { return }
        close()
        signal(SIGPIPE, SIG_IGN)
        let proc = Process()
        let input = Pipe()
        let output = Pipe()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        proc.arguments = ["-B", "-u", aiEngine.appendingPathComponent("backend.py").path] + args
        proc.currentDirectoryURL = aiEngine
        var env = ProcessInfo.processInfo.environment
        for k in ["PYTHONPATH", "PYTHONHOME", "PYTHONSTARTUP", "PYTHONINSPECT"] { env.removeValue(forKey: k) }
        env["PYTHONUTF8"] = "1"
        env["TOKENIZERS_PARALLELISM"] = "false"
        env["OMP_NUM_THREADS"] = settings.mode == .eco ? "2" : "4"
        env["HF_HUB_OFFLINE"] = "1"
        env["TRANSFORMERS_OFFLINE"] = "1"
        proc.environment = env
        proc.standardInput = input
        proc.standardOutput = output
        proc.standardError = FileHandle.nullDevice
        proc.terminationHandler = { [weak self] retired in
            DispatchQueue.main.async {
                guard let self, self.process === retired else { return }
                self.close()
                self.failure("本地推理进程已退出。可重新加载模型，桌宠其他功能仍可用。")
            }
        }
        try proc.run()
        process = proc
        fingerprint = args
        writer = input.fileHandleForWriting
        let stream = output.fileHandleForReading
        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak proc] in
            var pending = Data()
            // FileHandle.read(upToCount:) may wait for the entire buffer on a live pipe.
            // Consume whatever the decoder has already flushed, one read at a time.
            defer { try? stream.close() }
            var buffer = [UInt8](repeating: 0, count: 65536)
            while true {
                let n = buffer.withUnsafeMutableBytes { Darwin.read(stream.fileDescriptor, $0.baseAddress!, $0.count) }
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { break }
                pending.append(contentsOf: buffer.prefix(n))
                if pending.count > 8_388_608 {
                    proc?.terminate()
                    break
                }
                while let end = pending.firstIndex(of: 10) {
                    if let value = try? JSONSerialization.jsonObject(with: pending.prefix(upTo: end)) as? [String: Any]
                    {
                        DispatchQueue.main.async { [weak self, weak proc] in
                            guard let self, let proc, self.process === proc else { return }
                            self.receive(value)
                        }
                    }
                    pending.removeSubrange(...end)
                }
            }
        }
    }

    func post(_ value: [String: Any], settings: AISettings? = nil) throws {
        if let settings { try start(settings) }
        guard let sink = writer else { throw CocoaError(.fileNoSuchFile) }
        let bytes = try JSONSerialization.data(withJSONObject: value) + Data([10])
        serial.async { [weak self] in
            do { try sink.write(contentsOf: bytes) } catch {
                DispatchQueue.main.async {
                    guard let self, self.writer === sink else { return }
                    self.close()
                    self.failure("无法连接本地引擎，请重新加载。")
                }
            }
        }
    }
    func close() {
        let old = process
        let stream = writer
        process = nil
        writer = nil
        old?.terminationHandler = nil
        if old?.isRunning == true { old?.terminate() }
        serial.async { try? stream?.close() }
        if let old {
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                if old.isRunning { kill(old.processIdentifier, SIGKILL) }
            }
        }
    }
    deinit { close() }
}

// The envelope is computed on actual samples in 20 ms bins and read at the
// audio player's clock, not at synthesis time. No input device or tap is used.
final class AISpeaker {
    static let shared = AISpeaker()
    private var engine: AVAudioEngine?
    private var node: AVAudioPlayerNode?
    private let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
    private var pending = 0, serial = 0
    private var levels = [Double]()
    private var partial = 0.0, count = 0
    private(set) var actor = ""
    var didDrain: (() -> Void)?
    var isPlaying: Bool { pending > 0 && node?.isPlaying == true }
    var volume: Float {
        get { node?.volume ?? 0 }
        set { node?.volume = newValue }
    }
    func level(_ who: String) -> Double {
        guard actor == who, isPlaying, let node, let render = node.lastRenderTime,
            let t = node.playerTime(forNodeTime: render), t.isSampleTimeValid, t.sampleTime >= 0, t.sampleRate > 0
        else { return 0 }
        let index = Int(Double(t.sampleTime) * 50 / t.sampleRate)
        return levels.indices.contains(index) ? levels[index] : 0
    }
    func enqueue(_ bytes: Data, as who: String, volume: Double) throws {
        let n = bytes.count / 2
        guard n > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)),
            let sample = buffer.floatChannelData?[0]
        else { return }
        if actor != who { stop() }
        if engine == nil {
            let e = AVAudioEngine()
            let p = AVAudioPlayerNode()
            e.attach(p)
            e.connect(p, to: e.mainMixerNode, format: format)
            self.engine = e
            self.node = p
        }
        guard let node, let engine else { return }
        if !engine.isRunning { try engine.start() }
        actor = who
        node.volume = Float(max(0, min(1, volume)))
        buffer.frameLength = AVAudioFrameCount(n)
        bytes.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for i in 0..<n {
                let v = Float(raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self)) / 32768
                sample[i] = v
                partial += Double(v * v)
                count += 1
                if count == 480 {
                    levels.append(min(1, sqrt(partial / 480) * 7.5))
                    count = 0
                    partial = 0
                }
            }
        }
        let key = serial
        pending += 1
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, key == self.serial else { return }
                self.pending -= 1
                if self.pending == 0 { self.didDrain?() }
            }
        }
        if !node.isPlaying { node.play() }
    }
    func stop() {
        serial += 1
        pending = 0
        actor = ""
        node?.stop()
        engine?.stop()
        node = nil
        engine = nil
        partial = 0
        count = 0
        levels.removeAll()
    }
}
