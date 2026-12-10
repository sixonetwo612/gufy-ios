import XCTest
@testable import GufyPlayer

// Batch 9e, L3: pins StepTempo. Skipped until L3 builds it (remove the skip line in setUpWithError).
final class StepTempoTests: XCTestCase {
    override func setUpWithError() throws {
        throw XCTSkip("9e L3: StepTempo not built yet")
    }

    func testStepsPerMinute() {
        XCTAssertEqual(StepTempo.stepsPerMinute(cadence: 2.8)!, 168, accuracy: 1e-9)
        XCTAssertEqual(StepTempo.stepsPerMinute(cadence: 1.0)!, 60, accuracy: 1e-9)
        XCTAssertNil(StepTempo.stepsPerMinute(cadence: 0.5))
        XCTAssertNil(StepTempo.stepsPerMinute(cadence: 4.1))
        XCTAssertNil(StepTempo.stepsPerMinute(cadence: nil))
        XCTAssertNil(StepTempo.stepsPerMinute(cadence: .nan))
    }

    func testSmoothed() {
        XCTAssertEqual(StepTempo.smoothed([160, 170, 165]), 165)
        XCTAssertNil(StepTempo.smoothed([160, 170]))
        XCTAssertNil(StepTempo.smoothed([]))
        XCTAssertEqual(StepTempo.smoothed([100, 160, 170, 165, 168, 300]), 168)
        XCTAssertEqual(StepTempo.smoothed([160, 170, 165, 168]), 166.5)
        XCTAssertNil(StepTempo.smoothed([1, 2, 3, .nan, .nan, 160, .nan]))  // the last five hold only 2 finite readings
        XCTAssertEqual(StepTempo.smoothed([.nan, 160, 170, 165, .nan]), 165)
    }

    func testGap() {
        XCTAssertEqual(StepTempo.gap(bpm: 84, spm: 168, halfTime: true)!, 0, accuracy: 1e-12)
        XCTAssertEqual(StepTempo.gap(bpm: 170, spm: 168, halfTime: true)!, 2.0 / 168, accuracy: 1e-12)
        XCTAssertEqual(StepTempo.gap(bpm: 336, spm: 168, halfTime: true)!, 0, accuracy: 1e-12)
        XCTAssertEqual(StepTempo.gap(bpm: 336, spm: 168, halfTime: false)!, 1.0, accuracy: 1e-12)
        XCTAssertEqual(StepTempo.gap(bpm: 120, spm: 168, halfTime: true)!, 48.0 / 168, accuracy: 1e-12)
        XCTAssertNil(StepTempo.gap(bpm: nil, spm: 168, halfTime: true))
        XCTAssertNil(StepTempo.gap(bpm: 0, spm: 168, halfTime: true))
        XCTAssertNil(StepTempo.gap(bpm: 120, spm: 0, halfTime: true))
    }

    func testPick() {
        let t = { (k: String) in Track(key: k, title: k) }
        let candidates: [(track: Track, bpm: Double?)] = [
            (t("c"), 120), (t("b"), 170), (t("a"), 84), (t("d"), nil), (t("e"), 167), (t("f"), 171), (t("g"), 84),
        ]
        let keys = { (list: [Track]) in list.map(\.key) }
        XCTAssertEqual(keys(StepTempo.pick(candidates, spm: 168, halfTime: true, avoid: ["e"], count: 10)),
                       ["a", "g", "b", "f"])
        XCTAssertEqual(keys(StepTempo.pick(candidates, spm: 168, halfTime: true, avoid: ["e"], count: 2)), ["a", "g"])
        XCTAssertEqual(keys(StepTempo.pick(candidates, spm: 168, halfTime: true, avoid: [], count: 3)), ["a", "g", "e"])
        XCTAssertEqual(StepTempo.pick(candidates, spm: 168, halfTime: true, avoid: [], count: 0), [])
    }

    func testShouldRepick() {
        XCTAssertTrue(StepTempo.shouldRepick(old: 168, new: 182))
        XCTAssertFalse(StepTempo.shouldRepick(old: 168, new: 180))
        XCTAssertTrue(StepTempo.shouldRepick(old: 168, new: 150))
        XCTAssertFalse(StepTempo.shouldRepick(old: 0, new: 150))
        XCTAssertFalse(StepTempo.shouldRepick(old: 168, new: .nan))
    }
}
