import XCTest
import AVFoundation
@testable import GufyPlayer

// The gapless join maker: the last second of the outgoing song, up to its last sound.
final class GaplessJoinTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("gapless-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    // The sine at song frame n (44100 Hz), 440 Hz, amplitude 0.5.
    private func sine(_ n: Int, rate: Double = 44100) -> Float {
        Float(0.5 * sin(2 * Double.pi * 440 * Double(n) / rate))
    }

    // Writes a float WAV from a sample function (the same on every channel).
    private func write(_ name: String, rate: Double = 44100, channels: Int = 2, frames: Int,
                       sample: (Int) -> Float) throws -> URL {
        let url = folder.appendingPathComponent(name)
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate,
                                       AVNumberOfChannelsKey: channels, AVLinearPCMBitDepthKey: 32,
                                       AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(frames))!
        buffer.frameLength = AVAudioFrameCount(frames)
        for c in 0..<channels { for n in 0..<frames { buffer.floatChannelData![c][n] = sample(n) } }
        try file.write(from: buffer)
        return url
    }

    // All samples of one channel, and the channel count.
    private func readAll(_ url: URL) throws -> (samples: [Float], channels: Int) {
        let file = try AVAudioFile(forReading: url)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        let samples = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        return (samples, Int(file.processingFormat.channelCount))
    }

    // Song A: `tone` frames of sine, then `quiet` zeros.
    private func songA(tone: Int, quiet: Int = 0) throws -> URL {
        try write("a.wav", frames: tone + quiet) { $0 < tone ? self.sine($0) : 0 }
    }

    // Song B: `quiet` zeros, then `tone` frames of sine.
    private func songB(quiet: Int, tone: Int) throws -> URL {
        try write("b.wav", frames: quiet + tone) { $0 < quiet ? 0 : self.sine($0 - quiet) }
    }

    func testContinuousSine() throws {
        let a = try write("a.wav", frames: 132300) { self.sine($0) }
        let b = try write("b.wav", frames: 132300) { self.sine($0 + 132300) }
        let made = try GaplessJoinMaker.make(out: a, incoming: b, trim: true)
        XCTAssertEqual(made.blend.splice.outgoingEnd, 2.0, accuracy: 1e-6)
        XCTAssertEqual(made.blend.splice.toFrame, 44100)
        XCTAssertEqual(made.blend.splice.incomingFrom, 0, accuracy: 1e-9)
        XCTAssertEqual(made.report.cutOutMs, 0)
        XCTAssertEqual(made.report.cutInMs, 0)

        // The join file: 44100 frames, the last second of A.
        let join = try readAll(made.blend.file)
        XCTAssertEqual(join.samples.count, 44100)
        for i in stride(from: 0, to: 44100, by: 97) {
            XCTAssertEqual(join.samples[i], sine(88200 + i), accuracy: 1e-4)
        }

        // Join plus the rest of B is one smooth sine.
        let flatURL = folder.appendingPathComponent("flat.wav")
        let flat = try FlatBlendFile.write(blend: made.blend.file, incoming: b, splice: made.blend.splice, to: flatURL)
        XCTAssertEqual(flat.frames, 176400)
        let samples = try readAll(flatURL).samples
        for i in 0..<200 {
            let want = Float(0.5 * sin(2 * Double.pi * 440 * Double(88200 + 44000 + i) / 44100))
            XCTAssertEqual(samples[44000 + i], want, accuracy: 1e-3)
        }
    }

    func testQuietEdges() throws {
        let a = try songA(tone: 132300, quiet: 22050)
        let b = try songB(quiet: 13230, tone: 132300)
        let trimmed = try GaplessJoinMaker.make(out: a, incoming: b, trim: true)
        XCTAssertEqual(trimmed.report.cutOutMs, 400)
        XCTAssertEqual(trimmed.report.cutInMs, 280)
        XCTAssertEqual(trimmed.blend.splice.outgoingEnd, 136710.0 / 44100 - 1.0, accuracy: 1e-6)
        XCTAssertEqual(trimmed.blend.splice.incomingFrom, 12348.0 / 44100, accuracy: 1e-6)

        let plain = try GaplessJoinMaker.make(out: a, incoming: b, trim: false)
        XCTAssertEqual(plain.report.cutOutMs, 0)
        XCTAssertEqual(plain.report.cutInMs, 0)
        XCTAssertEqual(plain.blend.splice.outgoingEnd, 154350.0 / 44100 - 1.0, accuracy: 1e-6)
    }

    func testSilentIncomingSong() throws {
        let a = try write("a.wav", frames: 132300) { self.sine($0) }
        let b = try write("b.wav", frames: 132300) { _ in 0 }
        let made = try GaplessJoinMaker.make(out: a, incoming: b, trim: true)
        XCTAssertEqual(made.report.cutInMs, 0)
        XCTAssertEqual(made.blend.splice.incomingFrom, 0, accuracy: 1e-9)
    }

    func testOtherSampleRate() throws {
        let a = try write("a.wav", rate: 48000, frames: 96000) { self.sine($0, rate: 48000) }
        let b = try write("b.wav", rate: 44100, frames: 132300) { self.sine($0) }
        let made = try GaplessJoinMaker.make(out: a, incoming: b, trim: true)
        XCTAssertEqual(made.blend.splice.rate, 44100)
        XCTAssertEqual(made.blend.splice.toFrame, 44100)
        XCTAssertEqual(try readAll(made.blend.file).samples.count, 44100)
    }

    func testTooShortOutgoingSong() throws {
        let a = try write("a.wav", frames: 22050) { self.sine($0) }
        let b = try write("b.wav", frames: 132300) { self.sine($0) }
        XCTAssertThrowsError(try GaplessJoinMaker.make(out: a, incoming: b, trim: true))
    }

    func testMonoOutgoingSong() throws {
        let a = try write("a.wav", channels: 1, frames: 132300) { self.sine($0) }
        let b = try write("b.wav", frames: 132300) { self.sine($0) }
        let made = try GaplessJoinMaker.make(out: a, incoming: b, trim: true)
        XCTAssertEqual(try readAll(made.blend.file).channels, 2)
    }
}
