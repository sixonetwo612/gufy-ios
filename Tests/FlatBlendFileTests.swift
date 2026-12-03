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

    // Blend 4 s at 48 kHz, song 16 s at `songRate`, the song continues from its second 10.
    private func check(songRate: Double, mono: Bool = false, file: StaticString = #filePath, line: UInt = #line) throws {
        let rate = 48000
        let splice = BlendSplice(outgoingEnd: 100, fromFrame: 0, toFrame: 4 * rate, incomingFrom: 10, rate: rate)
        XCTAssertEqual(splice.blendSeconds, 4, accuracy: 1e-9, file: file, line: line)
        // The blend covers song time 6...10 (incomingOffset = incomingFrom - blendSeconds = 6).
        let blend = try writeTone(name: "blend.wav", rate: 48000, start: splice.incomingOffset, frames: 4 * rate)
        let song = try writeTone(name: "song.wav", rate: songRate, start: 0, frames: Int(16 * songRate), channels: mono ? 1 : 2)
        let out = folder.appendingPathComponent("out.wav")
        let result = try FlatBlendFile.write(blend: blend, incoming: song, splice: splice, to: out)
        let samples = try readAll(out)

        // Length: the blend plus the 6 s of song that are left, at 48 kHz.
        XCTAssertEqual(result.blendFrames, 4 * rate, file: file, line: line)
        XCTAssertTrue(abs(samples.count - 10 * rate) <= 200, "length \(samples.count)", file: file, line: line)

        // The blend part matches the expected tone exactly. The song part may sit a few frames off when it was
        // resampled (the converter's own delay, 1 ms or less, inaudible), so its best fit within +-3 ms is used.
        func expected(_ n: Int, shift: Int) -> Float { tone(splice.incomingOffset + Double(n + shift) / Double(rate)) }
        var worstBlend: Float = 0
        for n in 0..<(4 * rate - 100) { worstBlend = max(worstBlend, abs(samples[n] - expected(n, shift: 0))) }
        XCTAssertLessThan(worstBlend, 0.02, "the blend part differs from the expected tone", file: file, line: line)
        let from = 4 * rate + 2400
        let to = min(samples.count, 10 * rate) - 2400   // leave the last 50 ms (the resampler's tail)
        var bestShift = 0
        var bestError = Float.greatestFiniteMagnitude
        for shift in -144...144 {
            var worst: Float = 0
            for n in stride(from: from, to: to, by: 7) { worst = max(worst, abs(samples[n] - expected(n, shift: shift))) }
            if worst < bestError { bestError = worst; bestShift = shift }
        }
        if songRate == 48000 { XCTAssertEqual(bestShift, 0, file: file, line: line) }
        XCTAssertLessThan(bestError, 0.02, "the song part differs from the expected tone (shift \(bestShift))", file: file, line: line)
        // The first 50 ms of the song part (where a resampler without a run-up would fade in) are right too.
        var worstJoin: Float = 0
        for n in (4 * rate)..<from { worstJoin = max(worstJoin, abs(samples[n] - expected(n, shift: bestShift))) }
        XCTAssertLessThan(worstJoin, 0.03, "the start of the song part is not at full strength", file: file, line: line)
        XCTAssertLessThanOrEqual(abs(bestShift), 48, "the song part is shifted", file: file, line: line)
        var worstStep: Float = 0
        for n in 1..<to { worstStep = max(worstStep, abs(samples[n] - samples[n - 1])) }
        // A 440 Hz tone at 0.5 moves at most about 0.03 a frame at 48 kHz; a click would be far bigger.
        XCTAssertLessThan(worstStep, 0.05, "a jump in the sound", file: file, line: line)
    }

    func testSongAtSameRate() throws { try check(songRate: 48000) }
    func testSongAt44100IsResampledWithoutAJump() throws { try check(songRate: 44100) }
    func testMonoSongIsOpenedUpToStereo() throws { try check(songRate: 44100, mono: true) }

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
