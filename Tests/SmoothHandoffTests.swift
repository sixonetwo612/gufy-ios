import XCTest
import CoreMedia
@testable import GufyPlayer

// The rules that keep song changes and blend arrival free of audio glitches.
final class SmoothHandoffTests: XCTestCase {
    func testMixIsOnlyGivenToAnItemWithoutOne() {
        XCTAssertTrue(EQMixPolicy.shouldAssign(needsTap: true, hasMix: false, tokenKnown: true))
        XCTAssertFalse(EQMixPolicy.shouldAssign(needsTap: true, hasMix: true, tokenKnown: true))
        XCTAssertFalse(EQMixPolicy.shouldAssign(needsTap: false, hasMix: false, tokenKnown: true))
        XCTAssertFalse(EQMixPolicy.shouldAssign(needsTap: true, hasMix: false, tokenKnown: false))
    }

    func testOffMainRunsOffTheMainThread() async throws {
        let onMain = try await OffMain.run { Thread.isMainThread }
        XCTAssertFalse(onMain)
        let value = try await OffMain.run { 21 * 2 }
        XCTAssertEqual(value, 42)
    }

    func testOffMainPassesErrorsOn() async {
        do {
            _ = try await OffMain.run { () throws -> Int in throw BlendError.unplayable }
            XCTFail("should throw")
        } catch {
            XCTAssertEqual(error as? BlendError, .unplayable)
        }
    }

    private func reason(run: Bool = true, cancelled: Bool = false, current: Bool = true, out: Bool = true,
                        next: Bool = true, queued: Bool = false, left: Double = 10) -> String? {
        BlendApplyCheck.staleReason(runMatches: run, cancelled: cancelled, currentIsOutgoing: current,
                                    outgoingIdMatches: out, nextIdMatches: next, alreadyQueued: queued,
                                    secondsLeft: left)
    }

    func testFreshBlendIsApplied() {
        XCTAssertNil(reason())
    }

    func testStaleBlendsAreDropped() {
        XCTAssertEqual(reason(run: false), "changed")
        XCTAssertEqual(reason(cancelled: true), "changed")
        XCTAssertEqual(reason(current: false), "changed")
        XCTAssertEqual(reason(out: false), "changed")
        XCTAssertEqual(reason(next: false), "changed")
        XCTAssertEqual(reason(queued: true), "duplicate")
        XCTAssertEqual(reason(left: 1.5), "late")
        XCTAssertEqual(reason(left: 1.51), nil)
    }

    func testHeldBlendFileIsNotDeleted() throws {
        let url = BlendFiles.folder.appendingPathComponent("held-test.wav")
        try FileManager.default.createDirectory(at: BlendFiles.folder, withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: url)
        defer { BlendFileGuard.hold(nil); try? FileManager.default.removeItem(at: url) }
        BlendFileGuard.hold(url)
        BlendFiles.removeOld(olderThan: -1)    // everything counts as old
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        BlendFileGuard.hold(nil)
        BlendFiles.removeOld(olderThan: -1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    // MARK: fail open

    func testFormatCheckAcceptsOnlyFloatSeparateChannels() {
        func ok(pcm: Bool = true, float: Bool = true, bits: Int = 32, separate: Bool = true, ch: Int = 2) -> Bool {
            EQTapFormat.isSupported(isLinearPCM: pcm, isFloat: float, bitsPerChannel: bits, nonInterleaved: separate,
                                    channels: ch, maxChannels: 8)
        }
        XCTAssertTrue(ok())
        XCTAssertTrue(ok(ch: 1))
        XCTAssertTrue(ok(ch: 8))
        XCTAssertFalse(ok(pcm: false))
        XCTAssertFalse(ok(float: false))          // Int16
        XCTAssertFalse(ok(bits: 16))
        XCTAssertFalse(ok(separate: false))       // interleaved
        XCTAssertFalse(ok(ch: 0))
        XCTAssertFalse(ok(ch: 9))
    }

    func testScrubReplacesBrokenNumbersAndKeepsTheRest() {
        var samples: [Float] = [0.5, .nan, -0.25, .infinity, -.infinity, 1]
        let bad = samples.withUnsafeMutableBufferPointer { EQSafety.scrub($0.baseAddress!, count: 6) }
        XCTAssertEqual(bad, 3)
        XCTAssertEqual(samples, [0.5, 0, -0.25, 0, 0, 1])
    }

    func testScrubLeavesGoodAudioUntouched() {
        var samples: [Float] = [0, 0.1, -0.9, 1]
        let bad = samples.withUnsafeMutableBufferPointer { EQSafety.scrub($0.baseAddress!, count: 4) }
        XCTAssertEqual(bad, 0)
        XCTAssertEqual(samples, [0, 0.1, -0.9, 1])
    }
}

// Fade-in, exact stop time and the voice's gentle entry after a blend.
final class SmoothTransitionTests: XCTestCase {
    func testFadeLengthIs20ms() {
        XCTAssertEqual(SmoothTransition.fadeInFrames(sampleRate: 44100), 882)
        XCTAssertEqual(SmoothTransition.fadeInFrames(sampleRate: 48000), 960)
        XCTAssertEqual(SmoothTransition.fadeInFrames(sampleRate: 0), 0)
    }

    func testFadeGainNumbers() {
        XCTAssertEqual(SmoothTransition.fadeGain(frame: 0, total: 882), 0)
        XCTAssertEqual(SmoothTransition.fadeGain(frame: 441, total: 882), 0.5, accuracy: 1e-6)
        XCTAssertEqual(SmoothTransition.fadeGain(frame: 882, total: 882), 1)
        XCTAssertEqual(SmoothTransition.fadeGain(frame: 5000, total: 882), 1)
        XCTAssertEqual(SmoothTransition.fadeGain(frame: -5, total: 882), 0)
        XCTAssertEqual(SmoothTransition.fadeGain(frame: 3, total: 0), 1)
    }

    func testFadeNeverOvershootsAndOnlyRises() {
        var last: Float = -1
        for frame in -10...1000 {
            let g = SmoothTransition.fadeGain(frame: frame, total: 882)
            XCTAssertGreaterThanOrEqual(g, 0)
            XCTAssertLessThanOrEqual(g, 1)
            XCTAssertGreaterThanOrEqual(g, last)
            last = g
        }
    }

    func testApplyFadeInAcrossTwoBuffers() {
        // A steady signal of 1.0: the fade shows up as the gain itself, also when split in two buffers.
        var first = [Float](repeating: 1, count: 500)
        var second = [Float](repeating: 1, count: 500)
        first.withUnsafeMutableBufferPointer { SmoothTransition.applyFadeIn(samples: $0.baseAddress!, count: 500, startFrame: 0, total: 882) }
        second.withUnsafeMutableBufferPointer { SmoothTransition.applyFadeIn(samples: $0.baseAddress!, count: 500, startFrame: 500, total: 882) }
        XCTAssertEqual(first[0], 0)
        XCTAssertEqual(first[441], 0.5, accuracy: 1e-6)
        XCTAssertEqual(second[382 - 0], 1, accuracy: 1e-6)   // frame 882
        XCTAssertEqual(second[499], 1)
        XCTAssertEqual(second[0], 500.0 / 882.0, accuracy: 1e-6)
    }

    func testStopTimeScaleIsExactForCommonRates() {
        let scale = Int64(SmoothTransition.exactTimescale)
        XCTAssertEqual(scale % 44100, 0)
        XCTAssertEqual(scale % 48000, 0)
        XCTAssertEqual(scale / 44100, 160)
        XCTAssertEqual(scale / 48000, 147)
        // Frame 441000 at 44.1 kHz (10 s) is an exact whole number of ticks.
        let time = CMTime(value: 441000 * 160, timescale: SmoothTransition.exactTimescale)
        XCTAssertEqual(time.seconds, 10, accuracy: 1e-12)
    }

    func testVoiceEntersGentlyAfterABlend() {
        // The blend ends at frame 100000; the voice comes in over 4800 frames.
        XCTAssertEqual(SmoothTransition.voiceEntryGain(songFrame: 100000, notBefore: 100000, total: 4800), 0)
        XCTAssertEqual(SmoothTransition.voiceEntryGain(songFrame: 102400, notBefore: 100000, total: 4800), 0.5, accuracy: 1e-6)
        XCTAssertEqual(SmoothTransition.voiceEntryGain(songFrame: 104800, notBefore: 100000, total: 4800), 1)
        // An ordinary song (notBefore 0) is never touched.
        XCTAssertEqual(SmoothTransition.voiceEntryGain(songFrame: 0, notBefore: 0, total: 4800), 1)
    }
}
