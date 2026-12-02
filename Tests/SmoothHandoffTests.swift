import XCTest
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
