import XCTest
import AVFoundation
@testable import GufyPlayer

// The flat blend file: the blend and then the rest of the incoming song in ONE file.
// The test tone is one continuous sine of the song's own time, so every output frame has a known answer.
final class FlatBlendFileTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("flat-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    // The song's sound at second `t` of its own time.
    private func tone(_ t: Double) -> Float { Float(0.5 * sin(2 * Double.pi * 440 * t)) }

    // Writes a stereo float WAV of tone(start + n / rate) for n in 0..<frames.
    private func writeTone(name: String, rate: Double, start: Double, frames: Int, channels: AVAudioChannelCount = 2) throws -> URL {
        let url = folder.appendingPathComponent(name)
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate,
                                       AVNumberOfChannelsKey: Int(channels), AVLinearPCMBitDepthKey: 32,
                                       AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(frames))!
        buffer.frameLength = AVAudioFrameCount(frames)
        for c in 0..<Int(channels) {
            for n in 0..<frames { buffer.floatChannelData![c][n] = tone(start + Double(n) / rate) }
        }
        try file.write(from: buffer)
        return url
    }

    private func readAll(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        XCTAssertEqual(file.processingFormat.channelCount, 2)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    // Blend 4 s at 48 kHz, song 16 s at `songRate`, the song continues from its second 10. The file keeps the
    // song's rate and its own frames (karaoke subtracts the voice frame by frame); only the blend is converted.
    private func check(songRate: Double, mono: Bool = false, file: StaticString = #filePath, line: UInt = #line) throws {
        let blendRate = 48000
        let splice = BlendSplice(outgoingEnd: 100, fromFrame: 0, toFrame: 4 * blendRate, incomingFrom: 10, rate: blendRate)
        XCTAssertEqual(splice.blendSeconds, 4, accuracy: 1e-9, file: file, line: line)
        // The blend covers song time 6...10 (incomingOffset = incomingFrom - blendSeconds = 6).
        let blend = try writeTone(name: "blend.wav", rate: 48000, start: splice.incomingOffset, frames: 4 * blendRate)
        let song = try writeTone(name: "song.wav", rate: songRate, start: 0, frames: Int(16 * songRate), channels: mono ? 1 : 2)
        let out = folder.appendingPathComponent("out.wav")
        let result = try FlatBlendFile.write(blend: blend, incoming: song, splice: splice, to: out)
        let samples = try readAll(out)
        let rate = Int(songRate)

        XCTAssertEqual(result.rate, songRate, file: file, line: line)
        XCTAssertEqual(try AVAudioFile(forReading: out).processingFormat.sampleRate, songRate, file: file, line: line)
        XCTAssertEqual(result.blendFrames, 4 * rate, file: file, line: line)
        XCTAssertEqual(result.songOffset, 6, accuracy: 1e-9, file: file, line: line)
        // The blend plus the 6 s of song that are left, to the frame.
        XCTAssertEqual(samples.count, 10 * rate, file: file, line: line)
        guard samples.count == 10 * rate else { return }

        // The song part is the song itself, bit for bit, from its frame 10 * rate.
        for n in (4 * rate)..<samples.count where samples[n] != tone(Double(n + 6 * rate) / songRate) {
            XCTFail("the song part differs from the song at frame \(n)", file: file, line: line)
            break
        }
        // The blend part sits at the right place too, right up to the song (the first 20 ms are the converter's start).
        var worstBlend: Float = 0
        for n in (rate / 50)..<(4 * rate) {
            worstBlend = max(worstBlend, abs(samples[n] - tone(splice.incomingOffset + Double(n) / songRate)))
        }
        XCTAssertLessThan(worstBlend, 0.01, "the blend part differs from the expected tone", file: file, line: line)
        var worstStep: Float = 0
        for n in 1..<samples.count { worstStep = max(worstStep, abs(samples[n] - samples[n - 1])) }
        // A 440 Hz tone at 0.5 moves at most about 0.03 a frame; a click would be far bigger.
        XCTAssertLessThan(worstStep, 0.05, "a jump in the sound", file: file, line: line)
    }

    func testSongAtSameRate() throws { try check(songRate: 48000) }
    func testSongAt44100KeepsItsOwnFrames() throws { try check(songRate: 44100) }
    func testSongAt96000KeepsItsOwnFrames() throws { try check(songRate: 96000) }
    func testMonoSongIsOpenedUpToStereo() throws { try check(songRate: 44100, mono: true) }

    // The place where the song goes on rarely falls on a whole frame: `songOffset` then says exactly which one it was.
    func testOffsetIsAWholeNumberOfFrames() throws {
        let splice = BlendSplice(outgoingEnd: 100, fromFrame: 0, toFrame: 100_003, incomingFrom: 3.14159, rate: 48000)
        let blend = try writeTone(name: "blend.wav", rate: 48000, start: splice.incomingOffset, frames: 100_003)
        let song = try writeTone(name: "song.wav", rate: 44100, start: 0, frames: 10 * 44100)
        let out = folder.appendingPathComponent("out.wav")
        let result = try FlatBlendFile.write(blend: blend, incoming: song, splice: splice, to: out)
        let frames = result.songOffset * 44100
        XCTAssertEqual(frames, frames.rounded(), accuracy: 1e-6)
        XCTAssertEqual(result.songOffset, splice.incomingOffset, accuracy: 1.0 / 44100)
        let samples = try readAll(out)
        for n in [result.blendFrames, result.blendFrames + 1, samples.count - 1] {
            XCTAssertEqual(samples[n], tone(Double(n + Int(frames.rounded())) / 44100), "frame \(n)")
        }
    }

    // A very high rate is still brought down to the blend's rate.
    func testVeryHighRateGoesToTheBlendsRate() throws {
        let splice = BlendSplice(outgoingEnd: 100, fromFrame: 0, toFrame: 4 * 48000, incomingFrom: 2, rate: 48000)
        let blend = try writeTone(name: "blend.wav", rate: 48000, start: -2, frames: 4 * 48000)
        let song = try writeTone(name: "song.wav", rate: 192_000, start: 0, frames: 5 * 192_000)
        let out = folder.appendingPathComponent("out.wav")
        let result = try FlatBlendFile.write(blend: blend, incoming: song, splice: splice, to: out)
        XCTAssertEqual(result.rate, 48000)
        XCTAssertEqual(result.songOffset, -2, accuracy: 1e-9)
        XCTAssertEqual(Double(try readAll(out).count), 7 * 48000, accuracy: 200)
    }

    func testShortBlendFileIsPaddedWithSilence() throws {
        let rate = 48000
        let splice = BlendSplice(outgoingEnd: 100, fromFrame: 0, toFrame: 4 * rate, incomingFrom: 10, rate: rate)
        // The blend file holds only 3 s although the numbers say 4.
        let blend = try writeTone(name: "blend.wav", rate: 48000, start: 6, frames: 3 * rate)
        let song = try writeTone(name: "song.wav", rate: 48000, start: 0, frames: 16 * rate)
        let out = folder.appendingPathComponent("out.wav")
        _ = try FlatBlendFile.write(blend: blend, incoming: song, splice: splice, to: out)
        let samples = try readAll(out)
        XCTAssertEqual(samples.count, 10 * rate)
        XCTAssertEqual(samples[3 * rate + 100], 0)
        // The song still starts at the right place.
        XCTAssertEqual(samples[4 * rate + 10], tone(10 + 10.0 / Double(rate)), accuracy: 0.001)
    }

    func testSongThatEndsBeforeTheJoinThrows() throws {
        let rate = 48000
        let splice = BlendSplice(outgoingEnd: 100, fromFrame: 0, toFrame: 4 * rate, incomingFrom: 10, rate: rate)
        let blend = try writeTone(name: "blend.wav", rate: 48000, start: 6, frames: 4 * rate)
        let song = try writeTone(name: "song.wav", rate: 48000, start: 0, frames: 10 * rate)
        XCTAssertThrowsError(try FlatBlendFile.make(blend: blend, incoming: song, splice: splice, folder: folder))
        // Nothing half-written is left behind.
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.contains("flat-") || $0.contains("partial") }
        XCTAssertTrue(left.isEmpty)
    }

    func testMakeLeavesOneFinishedFile() throws {
        let rate = 48000
        let splice = BlendSplice(outgoingEnd: 100, fromFrame: 0, toFrame: 4 * rate, incomingFrom: 10, rate: rate)
        let blend = try writeTone(name: "blend.wav", rate: 48000, start: 6, frames: 4 * rate)
        let song = try writeTone(name: "song.wav", rate: 44100, start: 0, frames: 16 * 44100)
        let made = try FlatBlendFile.make(blend: blend, incoming: song, splice: splice, folder: folder)
        XCTAssertTrue(FileManager.default.fileExists(atPath: made.url.path))
        XCTAssertFalse(made.url.lastPathComponent.contains("partial"))
    }
}
