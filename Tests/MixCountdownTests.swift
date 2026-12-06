import XCTest
@testable import GufyPlayer

// "Mix in 0:12": the wall-clock moment of the join, and the one-off pieces of "Mix into this now".
final class MixCountdownTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    func testNormalSpeed() {
        let at = MixCountdown.mixAt(join: 100, position: 88, speed: 1, now: now)
        XCTAssertEqual(at?.timeIntervalSince(now) ?? -1, 12, accuracy: 0.000001)
    }

    func testFasterSpeedShortensTheWait() {
        let at = MixCountdown.mixAt(join: 100, position: 88, speed: 1.25, now: now)
        XCTAssertEqual(at?.timeIntervalSince(now) ?? -1, 9.6, accuracy: 0.000001)
    }

    func testNilWhenJoinIsBehindOrAtThePlayhead() {
        XCTAssertNil(MixCountdown.mixAt(join: 80, position: 88, speed: 1, now: now))
        XCTAssertNil(MixCountdown.mixAt(join: 88, position: 88, speed: 1, now: now))
    }

    func testNilWhenSpeedIsNotAboveZero() {
        XCTAssertNil(MixCountdown.mixAt(join: 100, position: 88, speed: 0, now: now))
        XCTAssertNil(MixCountdown.mixAt(join: 100, position: 88, speed: -1, now: now))
    }

    // An activity saved by an older version has no "mixAt": it still reads, with no countdown.
    func testOlderActivityStateStillDecodes() throws {
        let state = GufyActivityAttributes.ContentState(
            title: "t", artist: "a", coverFile: nil, tint: nil, isPlaying: true, elapsed: 1, duration: 100,
            start: now, liked: nil, mixAt: now.addingTimeInterval(12))
        let data = try JSONEncoder().encode(state)
        var object = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        object.removeValue(forKey: "mixAt")
        let older = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(GufyActivityAttributes.ContentState.self, from: older)
        XCTAssertNil(decoded.mixAt)
        XCTAssertEqual(decoded.title, "t")
        let again = try JSONDecoder().decode(GufyActivityAttributes.ContentState.self, from: data)
        XCTAssertEqual(again.mixAt, state.mixAt)
    }
}

final class MixNowRulesTests: XCTestCase {
    func testTheNumbers() {
        XCTAssertEqual(MixNowRules.leadSeconds, 12)
        XCTAssertEqual(MixNowRules.waitSeconds, 25)
        XCTAssertEqual(MixNowRules.earliest(position: 88), 100, accuracy: 0.000001)
    }

    func testAllowedInTheMiddleOfASong() {
        XCTAssertNil(MixNowRules.fallbackReason(position: 60, outgoingDuration: 200, incomingDuration: 180, repeatOne: false))
    }

    func testRepeatOneFallsBack() {
        XCTAssertEqual(MixNowRules.fallbackReason(position: 60, outgoingDuration: 200, incomingDuration: 180, repeatOne: true),
                       "repeat one")
    }

    func testShortSongsFallBack() {
        XCTAssertEqual(MixNowRules.fallbackReason(position: 1, outgoingDuration: 7.9, incomingDuration: 180, repeatOne: false), "short")
        XCTAssertEqual(MixNowRules.fallbackReason(position: 60, outgoingDuration: 200, incomingDuration: 5, repeatOne: false), "short")
    }

    // 12 s + the 0.5 s end margin must be left in the playing song.
    func testTooCloseToTheEndFallsBack() {
        XCTAssertNil(MixNowRules.fallbackReason(position: 187.5, outgoingDuration: 200, incomingDuration: 180, repeatOne: false))
        XCTAssertEqual(MixNowRules.fallbackReason(position: 187.6, outgoingDuration: 200, incomingDuration: 180, repeatOne: false),
                       "too close to the end")
        XCTAssertEqual(MixNowRules.fallbackReason(position: 195, outgoingDuration: 200, incomingDuration: 180, repeatOne: false),
                       "too close to the end")
    }

    func testWaitIsOverAt25Seconds() {
        XCTAssertFalse(MixNowRules.isOverdue(secondsSinceTap: 24.9))
        XCTAssertTrue(MixNowRules.isOverdue(secondsSinceTap: 25))
    }
}
