import XCTest
@testable import GufyPlayer

// DownloadMaskPlan: which downloaded song gets its stem mixer masks fetched next.
final class DownloadMaskPlanTests: XCTestCase {
    private let open = MaskKeepGate(settingOn: true, signedIn: true, paused: false, lowData: false, notAllowed: false)

    private func job(_ keys: [String], gate: MaskKeepGate? = nil, states: [String: MaskKeepState] = [:],
                     tried: Set<String> = []) -> String? {
        return DownloadMaskPlan.nextJob(candidates: keys, gate: gate ?? open,
                                        state: { states[$0] ?? .missing }, tried: tried)
    }

    func testPicksTheFirstSongWithoutMasks() {
        XCTAssertEqual(job(["a", "b"]), "a")
    }

    func testSkipsSongsThatHaveMasks() {
        XCTAssertEqual(job(["a", "b", "c"], states: ["a": .kept, "b": .kept]), "c")
        XCTAssertNil(job(["a"], states: ["a": .kept]))
    }

    func testSkipsRecentNotReadyNoteButRetriesAnExpiredOne() {
        // The store reports an expired note (24 h or older) as .missing.
        XCTAssertEqual(job(["a", "b"], states: ["a": .notReadyRecent]), "b")
        XCTAssertEqual(job(["a", "b"], states: ["a": .missing]), "a")
        XCTAssertFalse(DownloadMaskPlan.noteExpired(markedAt: Date(timeIntervalSince1970: 0),
                                                    now: Date(timeIntervalSince1970: 24 * 3600 - 1)))
        XCTAssertTrue(DownloadMaskPlan.noteExpired(markedAt: Date(timeIntervalSince1970: 0),
                                                   now: Date(timeIntervalSince1970: 24 * 3600)))
    }

    func testSkipsSongsTriedInThisRun() {
        XCTAssertEqual(job(["a", "b"], tried: ["a"]), "b")
        XCTAssertNil(job(["a"], tried: ["a"]))
    }

    func testNothingWhenBlocked() {
        var gate = open
        gate.signedIn = false
        XCTAssertNil(job(["a"], gate: gate))
        gate = open
        gate.paused = true
        XCTAssertNil(job(["a"], gate: gate))
        gate = open
        gate.lowData = true
        XCTAssertNil(job(["a"], gate: gate))
        gate = open
        gate.notAllowed = true
        XCTAssertNil(job(["a"], gate: gate))
        gate = open
        gate.settingOn = false
        XCTAssertNil(job(["a"], gate: gate))
    }

    // ---- MaskPace ----

    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testPaceLeavesAGapBetweenSongs() {
        var pace = MaskPace()
        XCTAssertEqual(pace.wait(now: t0), 0)
        pace.finished(.answered, now: t0)
        XCTAssertEqual(pace.wait(now: t0), 2)
        XCTAssertEqual(pace.wait(now: t0.addingTimeInterval(5)), 0)
    }

    func testPaceBacksOffWhenTheServerIsBusy() {
        var pace = MaskPace()
        var waits: [TimeInterval?] = []
        for _ in 0..<7 {
            pace.finished(.busy, now: t0)
            waits.append(pace.wait(now: t0))
        }
        XCTAssertEqual(waits, [60, 120, 240, 480, 960, 1800, 1800])
        pace.finished(.answered, now: t0)
        pace.finished(.trouble, now: t0)
        XCTAssertEqual(pace.wait(now: t0), 60)   // a good answer starts the count afresh
    }

    func testPaceStopsForGoodWhenRefused() {
        var pace = MaskPace()
        pace.finished(.refused, now: t0)
        XCTAssertNil(pace.wait(now: t0.addingTimeInterval(1_000_000)))
    }
}
