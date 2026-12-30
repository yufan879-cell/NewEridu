// Convert reviewed WAV inputs with the macOS AAC encoder. No metadata is copied.
// Job list: JSON array of [absolute WAV path, absolute M4A path]. Use a private staging directory.
import AVFoundation
import Foundation

enum CodecError: Error { case file, conversion, duration }

func encode(_ src: AVAudioFile, _ dst: URL) throws {
    let input = src.processingFormat
    let rate = [44100.0, 48000.0].contains(input.sampleRate) ? input.sampleRate : 48000.0
    guard (1...2).contains(input.channelCount), src.length > 0,
          Double(src.length) <= input.sampleRate * 60,
          let pcm = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(src.length))
    else { throw CodecError.file }
    try src.read(into: pcm)
    let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate,
        AVNumberOfChannelsKey: Int(input.channelCount),
        AVEncoderBitRateKey: input.channelCount == 1 ? 128_000 : 192_000,
        AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
    ]
    let file = try AVAudioFile(forWriting: dst, settings: settings)
    if rate == input.sampleRate {
        try file.write(from: pcm)
    } else {
        guard let converter = AVAudioConverter(from: input, to: file.processingFormat),
              let out = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                frameCapacity: AVAudioFrameCount(ceil(Double(src.length) * rate / input.sampleRate)) + 512)
        else { throw CodecError.conversion }
        var used = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, state in
            if used { state.pointee = .endOfStream; return nil }
            used = true
            state.pointee = .haveData
            return pcm
        }
        if let error { throw error }
        guard status != .error, out.frameLength > 0 else { throw CodecError.conversion }
        try file.write(from: out)
    }
}

func verify(_ src: AVAudioFile, _ dst: URL) throws {
    let encoded = try AVAudioFile(forReading: dst)
    let duration = Double(src.length) / src.processingFormat.sampleRate
    let rate = encoded.processingFormat.sampleRate
    guard encoded.fileFormat.streamDescription.pointee.mFormatID == kAudioFormatMPEG4AAC,
          encoded.processingFormat.channelCount == src.processingFormat.channelCount,
          let buffer = AVAudioPCMBuffer(pcmFormat: encoded.processingFormat, frameCapacity: AVAudioFrameCount(encoded.length))
    else { throw CodecError.file }
    try encoded.read(into: buffer)
    let frames = buffer.frameLength
    guard frames > 0, abs(Double(frames) / rate - duration) < 0.055 else { throw CodecError.duration }
}

let args = CommandLine.arguments
let jobs = try JSONDecoder().decode([[String]].self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
let pool = OperationQueue()
pool.maxConcurrentOperationCount = 6
let lock = NSLock()
var failures = 0, count = 0
for pair in jobs {
    pool.addOperation {
        autoreleasepool {
            let target = URL(fileURLWithPath: pair[1])
            do {
                let src = try AVAudioFile(forReading: URL(fileURLWithPath: pair[0]))
                if !FileManager.default.fileExists(atPath: target.path) { try encode(src, target) }
                try verify(src, target)
            } catch {
                lock.lock()
                failures += 1
                if failures <= 15 { print("Failed", target.lastPathComponent, error) }
                lock.unlock()
            }
            lock.lock()
            count += 1
            if count % 500 == 0 || count == jobs.count {
                print(count, "of", jobs.count, "failed", failures)
                fflush(stdout)
            }
            lock.unlock()
        }
    }
}
pool.waitUntilAllOperationsAreFinished()
if failures > 0 { exit(1) }
