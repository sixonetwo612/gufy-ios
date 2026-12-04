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

    func testKeepsTime() {
        XCTAssertTrue(BlendHandover.keepsTime(moved: 0.1, passed: 0.11))
        XCTAssertFalse(BlendHandover.keepsTime(moved: 0.0, passed: 0.1))
        XCTAssertFalse(BlendHandover.keepsTime(moved: 0.3, passed: 0.1))
    }
}
