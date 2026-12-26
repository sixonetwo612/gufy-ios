import XCTest
@testable import GufyPlayer

// The timing rules of the hand-over to a second player (plain numbers, no audio).
final class BlendHandoverTests: XCTestCase {
    func testPlanFarAwayWaitsThenArms() {
        XCTAssertEqual(BlendHandover.plan(stopAt: 100, position: 90), .armIn(7))
    }

    func testPlanWithinLeadArmsNow() {
        XCTAssertEqual(BlendHandover.plan(stopAt: 100, position: 99), .armNow)
    }

    func testPlanTooCloseIsTooLate() {
        XCTAssertEqual(BlendHandover.plan(stopAt: 100, position: 99.8), .tooLate)
        XCTAssertEqual(BlendHandover.plan(stopAt: 100, position: 101), .tooLate)
    }

    func testNapLongWaitIsCapped() {
        XCTAssertEqual(BlendHandover.nap(stopAt: 203, position: 0), 10, accuracy: 1e-9)
    }

    func testNapHalvesWhatIsLeft() {
        XCTAssertEqual(BlendHandover.nap(stopAt: 23, position: 10), 5, accuracy: 1e-9)
    }

    func testNapHasAFloorAndNeverOvershoots() {
        XCTAssertEqual(BlendHandover.nap(stopAt: 13.4, position: 10), 0.25, accuracy: 1e-9)
        XCTAssertEqual(BlendHandover.nap(stopAt: 13.1, position: 10), 0.1, accuracy: 1e-9)
    }

    func testNapIsZeroWhenTimeHasCome() {
        XCTAssertEqual(BlendHandover.nap(stopAt: 13, position: 10), 0)
        XCTAssertEqual(BlendHandover.nap(stopAt: 12, position: 10), 0)
        XCTAssertEqual(BlendHandover.nap(stopAt: 13, position: .nan), 0)
    }

    func testStopSafety() {
        XCTAssertTrue(BlendHandover.isStopSafe(stopAt: 200, itemDuration: 240))
        XCTAssertFalse(BlendHandover.isStopSafe(stopAt: 239.8, itemDuration: 240))
        XCTAssertFalse(BlendHandover.isStopSafe(stopAt: 0, itemDuration: 240))
        XCTAssertTrue(BlendHandover.isStopSafe(stopAt: 50, itemDuration: .nan))
    }

    func testFadeVolumesStepDownToSilence() {
        let volumes = BlendHandover.fadeVolumes()
        XCTAssertEqual(volumes.count, 6)
        XCTAssertEqual(volumes.last, 0)
        XCTAssertEqual(volumes.first!, 5.0 / 6.0, accuracy: 0.0001)
    }

    // Both players play the same music at the splice: the volumes must always add up to 1.
    func testCrossfadeKeepsTheLoudness() {
        for fraction in [-0.5, 0, 0.1, 0.5, 0.9, 1, 1.7] {
            let v = BlendHandover.crossfade(fraction)
            XCTAssertEqual(v.old + v.new, 1, accuracy: 0.0001)
        }
        XCTAssertEqual(BlendHandover.crossfade(0).old, 1)
        XCTAssertEqual(BlendHandover.crossfade(1).new, 1)
    }

    func testFadeWait() {
        XCTAssertEqual(BlendHandover.fadeWait(plannedHost: 10, now: 8), 2, accuracy: 0.0001)
        XCTAssertEqual(BlendHandover.fadeWait(plannedHost: 10, now: 11), 0)
    }

    func testPlannedHostUsesConvertedWhenClose() {
        XCTAssertEqual(BlendHandover.plannedHost(converted: 10.03, now: 8, stopAt: 100, position: 98), 10.03, accuracy: 0.0001)
    }

    func testPlannedHostFallsBackWhenConvertedIsFarOff() {
        XCTAssertEqual(BlendHandover.plannedHost(converted: 50, now: 8, stopAt: 100, position: 98), 10, accuracy: 0.0001)
        XCTAssertEqual(BlendHandover.plannedHost(converted: nil, now: 8, stopAt: 100, position: 98), 10, accuracy: 0.0001)
    }

    func testStartError() {
        // Planned at 10.0, now 10.5, the spare has played 0.45 s: it started 50 ms late.
        XCTAssertEqual(BlendHandover.startErrorMs(hostNow: 10.5, plannedHost: 10.0, spareSeconds: 0.45), 50, accuracy: 0.001)
    }

    func testOnPlan() {
        XCTAssertTrue(BlendHandover.onPlan(stopAt: 100, position: 99.95))
        XCTAssertFalse(BlendHandover.onPlan(stopAt: 100, position: 99.5))
    }

    func testLateFadeOK() {
        // 300 ms late, spare 310 ms in: in step, fade.
        XCTAssertTrue(BlendHandover.lateFadeOK(stopAt: 100, position: 100.3, spareSeconds: 0.31, sparePlaying: true))
        // Exactly at the limit.
        XCTAssertTrue(BlendHandover.lateFadeOK(stopAt: 100, position: 100.5, spareSeconds: 0.5, sparePlaying: true))
        // Too late.
        XCTAssertFalse(BlendHandover.lateFadeOK(stopAt: 100, position: 100.6, spareSeconds: 0.6, sparePlaying: true))
        // On time (onPlan covers it), or early.
        XCTAssertFalse(BlendHandover.lateFadeOK(stopAt: 100, position: 100.05, spareSeconds: 0.05, sparePlaying: true))
        XCTAssertFalse(BlendHandover.lateFadeOK(stopAt: 100, position: 99.7, spareSeconds: 0, sparePlaying: true))
        // Spare not in step (did not start, or started late), or not playing.
        XCTAssertFalse(BlendHandover.lateFadeOK(stopAt: 100, position: 100.3, spareSeconds: 0.0, sparePlaying: true))
        XCTAssertFalse(BlendHandover.lateFadeOK(stopAt: 100, position: 100.3, spareSeconds: 0.15, sparePlaying: true))
        XCTAssertFalse(BlendHandover.lateFadeOK(stopAt: 100, position: 100.3, spareSeconds: 0.3, sparePlaying: false))
        XCTAssertFalse(BlendHandover.lateFadeOK(stopAt: 100, position: .nan, spareSeconds: 0.3, sparePlaying: true))
    }

    func testKeepsTime() {
        XCTAssertTrue(BlendHandover.keepsTime(moved: 0.1, passed: 0.11))
        XCTAssertFalse(BlendHandover.keepsTime(moved: 0.0, passed: 0.1))
        XCTAssertFalse(BlendHandover.keepsTime(moved: 0.3, passed: 0.1))
    }

    // MARK: late join

    func testLateJoinAimsTheJoinAHeadOfNow() throws {
        // 0.2 s left to the splice: join 0.5 s into the blend, so the join is 0.7 s ahead of now.
        let x = try XCTUnwrap(BlendHandover.lateJoin(stopAt: 100, position: 99.8, itemDuration: 200, blendSeconds: 30))
        XCTAssertEqual(x, 0.5, accuracy: 1e-9)
        // Already past the planned splice by 0.3 s: 1.0 s in.
        let y = try XCTUnwrap(BlendHandover.lateJoin(stopAt: 100, position: 100.3, itemDuration: 200, blendSeconds: 30))
        XCTAssertEqual(y, 1.0, accuracy: 1e-9)
    }

    func testLateJoinNotNeededWhenThereIsTimeToArm() {
        XCTAssertNil(BlendHandover.lateJoin(stopAt: 100, position: 99.6, itemDuration: 200, blendSeconds: 30))
    }

    func testLateJoinGivesUpWhenTooFarIn() {
        // 0.6 s past the splice would mean 1.3 s in: the new song is too loud by then.
        XCTAssertNil(BlendHandover.lateJoin(stopAt: 100, position: 100.6, itemDuration: 200, blendSeconds: 30))
        XCTAssertNil(BlendHandover.lateJoin(stopAt: 100, position: 101, itemDuration: 200, blendSeconds: 30))
    }

    func testLateJoinKeepsTheEndMarginAndNeedsBlendLeft() {
        // The join (100.5) would sit closer than endMargin to the song's end.
        XCTAssertNil(BlendHandover.lateJoin(stopAt: 100, position: 99.8, itemDuration: 100.8, blendSeconds: 30))
        XCTAssertNotNil(BlendHandover.lateJoin(stopAt: 100, position: 99.8, itemDuration: 101.1, blendSeconds: 30))
        // A blend with hardly anything left after the join is not worth it.
        XCTAssertNil(BlendHandover.lateJoin(stopAt: 100, position: 99.8, itemDuration: 200, blendSeconds: 2.4))
    }

    func testLateJoinBadNumbersGiveNothing() {
        XCTAssertNil(BlendHandover.lateJoin(stopAt: 100, position: .nan, itemDuration: 200, blendSeconds: 30))
    }

    func testHasRoom() {
        XCTAssertTrue(BlendHandover.hasRoom(joinAt: 100.5, position: 100.2))
        XCTAssertFalse(BlendHandover.hasRoom(joinAt: 100.5, position: 100.4))
        XCTAssertFalse(BlendHandover.hasRoom(joinAt: 100.5, position: .nan))
    }

    // The stem mixer makes sound come out late: the two songs must meet where they are HEARD.
    func testStartAndFadeTimesWithTheMixer() {
        let d = 2048.0 / 44100
        // (old song late, new song late, speed) -> (start, fade), after the splice at 100
        let cases: [(out: Double, new: Double, speed: Double, start: Double, fade: Double)] = [
            (0, 0, 1, 0, 0),
            (d, d, 1, 0, d),              // both late: start on time, fade when it is heard
            (d, 0, 1, d, d),              // switched off mid-song: the new song waits for the old one's last sound
            (0, d, 1, -d, 0),             // only the new one: it starts earlier
            (d, 0, 2, d / 2, d / 2),      // on the wall clock, so half as long at double speed
            (0, d, 0.5, -2 * d, 0),
            (d, 4096.0 / 88200, 1, 0, d), // another sample rate, the same time
        ]
        for c in cases {
            let t = BlendHandover.times(spliceHost: 100, outLate: c.out, inLate: c.new, speed: c.speed)
            XCTAssertEqual(t.start, 100 + c.start, accuracy: 1e-9, "\(c)")
            XCTAssertEqual(t.fade, 100 + c.fade, accuracy: 1e-9, "\(c)")
            // Heard: the new song's first sound comes out exactly when the fade begins.
            XCTAssertEqual(t.start + c.new / c.speed, t.fade, accuracy: 1e-9)
        }
    }
}
