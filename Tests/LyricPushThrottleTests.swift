import XCTest
@testable import GufyPlayer

final class LyricPushThrottleTests: XCTestCase {
    private let last = Date(timeIntervalSince1970: 1_000_000)

    func testSameTextSkips() {
        let d = LyricPushThrottle.decide(now: last.addingTimeInterval(10), lastPushAt: last, lastText: "a", newText: "a")
        XCTAssertEqual(d, .skip)
    }

    func testBothNilSkips() {
        let d = LyricPushThrottle.decide(now: last, lastPushAt: nil, lastText: nil, newText: nil)
        XCTAssertEqual(d, .skip)
    }

    func testNewTextFiveSecondsLaterPushesNow() {
        let d = LyricPushThrottle.decide(now: last.addingTimeInterval(5), lastPushAt: last, lastText: "a", newText: "b")
        XCTAssertEqual(d, .pushNow)
    }

    func testNewTextOneSecondLaterWaitsUntilThreeSeconds() {
        let d = LyricPushThrottle.decide(now: last.addingTimeInterval(1), lastPushAt: last, lastText: "a", newText: "b")
        XCTAssertEqual(d, .pushAt(last.addingTimeInterval(3)))
    }

    func testExactlyThreeSecondsPushesNow() {
        let d = LyricPushThrottle.decide(now: last.addingTimeInterval(3), lastPushAt: last, lastText: "a", newText: "b")
        XCTAssertEqual(d, .pushNow)
    }

    func testNoEarlierPushPushesNow() {
        let d = LyricPushThrottle.decide(now: last, lastPushAt: nil, lastText: nil, newText: "b")
        XCTAssertEqual(d, .pushNow)
    }

    func testLineEndingCountsAsChange() {
        let d = LyricPushThrottle.decide(now: last.addingTimeInterval(4), lastPushAt: last, lastText: "a", newText: nil)
        XCTAssertEqual(d, .pushNow)
    }
}
