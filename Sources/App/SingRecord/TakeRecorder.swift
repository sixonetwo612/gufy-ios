import AVFoundation

// Batch 9e: writes the microphone to an AAC .m4a file. The tap runs on an audio thread, so the
// numbers it shares with the screen sit behind a lock. Used only by SingRecordModel.
final class TakeRecorder: @unchecked Sendable {
    let sampleRate: Double
    // Called once, from the audio thread, when the first buffer has been written.
    var onFirstBuffer: (@Sendable () -> Void)?

    private let lock = NSLock()
    private var file: AVAudioFile?
    private var frames: AVAudioFramePosition = 0
    private var latestPeak: Float = 0
    private var gotFirst = false

    init(url: URL, format: AVAudioFormat) throws {
        sampleRate = format.sampleRate
        file = try AVAudioFile(forWriting: url,
                               settings: TakeFiles.aacSettings(rate: format.sampleRate, channels: Int(format.channelCount)),
                               commonFormat: .pcmFormatFloat32, interleaved: false)
    }

    // Starts listening on the input node (the node's own format is what the tap gets).
    func install(on node: AVAudioNode, format: AVAudioFormat) {
        node.installTap(onBus: 0, bufferSize: 4096, format: format) { [self] buffer, _ in
            write(buffer)
        }
    }

    private func write(_ buffer: AVAudioPCMBuffer) {
        var level: Float = 0
        if let channel = buffer.floatChannelData?[0] {
            level = TakeMath.peak(Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))))
        }
        lock.lock()
        var first = false
        if let file = file {
            do {
                try file.write(from: buffer)
                frames += AVAudioFramePosition(buffer.frameLength)
                if !gotFirst { gotFirst = true; first = true }
            } catch {
                // A failed buffer is skipped; the take just gets shorter.
            }
        }
        latestPeak = level
        lock.unlock()
        if first { onFirstBuffer?() }
    }

    // Seconds written so far and the loudest sample of the latest buffer.
    func snapshot() -> (seconds: Double, level: Float) {
        lock.lock()
        defer { lock.unlock() }
        return (Double(frames) / sampleRate, latestPeak)
    }

    // Closes the file (call after the tap is removed). Returns the seconds written.
    func finish() -> Double {
        lock.lock()
        defer { lock.unlock() }
        file = nil
        return Double(frames) / sampleRate
    }
}

// File places and formats shared by the recorder and the renderer.
enum TakeFiles {
    static func aacSettings(rate: Double, channels: Int) -> [String: Any] {
        [AVFormatIDKey: kAudioFormatMPEG4AAC,
         AVSampleRateKey: rate,
         AVNumberOfChannelsKey: channels,
         AVEncoderBitRateKey: 64_000 * channels]
    }

    // Application Support/Gufy
    static func baseFolder() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Gufy", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    // Application Support/Gufy/takes (the voice files)
    static func takesFolder(in base: URL) -> URL {
        let folder = base.appendingPathComponent("takes", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    // A short silent file for the -FakeMic test mode.
    static func writeSilence(to url: URL, seconds: Double) throws {
        let rate = 44100.0
        let file = try AVAudioFile(forWriting: url, settings: aacSettings(rate: rate, channels: 1),
                                   commonFormat: .pcmFormatFloat32, interleaved: false)
        let count = AVAudioFrameCount(seconds * rate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count),
              let data = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = count
        for i in 0..<Int(count) { data[i] = 0 }
        try file.write(from: buffer)
    }
}
