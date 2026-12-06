import XCTest
import AVFoundation
@testable import GufyPlayer

// The crossfaded join: the outgoing song's tail, then a fade mixed with the incoming song's start.
final class GaplessJoinCrossfadeTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("xfade-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    // Writes a stereo float WAV of one constant value.
    private func write(_ name: String, value: Float, frames: Int) throws -> URL {
        let url = folder.appendingPathComponent(name)
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44100.0,
                                       AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 32,
                                       AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(frames))!
        buffer.frameLength = AVAudioFrameCount(frames)
        for c in 0..<2 { for n in 0..<frames { buffer.floatChannelData![c][n] = value } }
        try file.write(from: buffer)
        return url
    }

    // All samples of the first channel.
    private func readAll(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    func testFadeOfTwoSeconds() throws {
        let a = try write("a.wav", value: 0.5, frames: 441000)
        let b = try write("b.wav", value: 0.25, frames: 441000)
        let made = try GaplessJoinMaker.make(out: a, incoming: b, trim: false, fade: 2)
        XCTAssertEqual(made.report.fadeMs, 2000)
        XCTAssertEqual(made.blend.splice.toFrame, 132300)
        XCTAssertEqual(made.blend.splice.outgoingEnd, 7.0, accuracy: 1e-6)
        XCTAssertEqual(made.blend.splice.incomingFrom, 2.0, accuracy: 1e-6)

        let join = try readAll(made.blend.file)
        XCTAssertEqual(join.count, 132300)
        // Before the fade: the outgoing song untouched.
        XCTAssertEqual(join[0], 0.5, accuracy: 1e-5)
        XCTAssertEqual(join[44099], 0.5, accuracy: 1e-5)
        // The first and last mixed frames.
        let fadeFrames = 88200
        let g0 = CrossfadePlan.gains(frame: 0, of: fadeFrames)
        XCTAssertEqual(join[44100], 0.5 * g0.out + 0.25 * g0.in, accuracy: 1e-5)
        let gl = CrossfadePlan.gains(frame: fadeFrames - 1, of: fadeFrames)
        XCTAssertEqual(join[132299], 0.5 * gl.out + 0.25 * gl.in, accuracy: 1e-5)
    }

    func testFadeOffIsGapless() throws {
        let a = try write("a.wav", value: 0.5, frames: 441000)
        let b = try write("b.wav", value: 0.25, frames: 441000)
        let made = try GaplessJoinMaker.make(out: a, incoming: b, trim: false, fade: 0)
        XCTAssertEqual(made.report.fadeMs, 0)
        XCTAssertEqual(made.blend.splice.toFrame, 44100)
        XCTAssertEqual(try readAll(made.blend.file).count, 44100)
    }

    // Songs too short for the fade fall back to the plain gapless join.
    func testTooShortFallsBack() throws {
        let a = try write("a.wav", value: 0.5, frames: 88200)
        let b = try write("b.wav", value: 0.25, frames: 88200)
        let made = try GaplessJoinMaker.make(out: a, incoming: b, trim: false, fade: 2)
        XCTAssertEqual(made.report.fadeMs, 0)
        XCTAssertEqual(made.blend.splice.toFrame, 44100)
    }
}
