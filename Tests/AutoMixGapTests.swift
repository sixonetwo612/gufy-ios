import XCTest
@testable import GufyPlayer

final class AutoMixGapTests: XCTestCase {
    func testAskLeadIsFullForLongSongs() {
        XCTAssertEqual(AutoMixGap.askLead(duration: 300, window: 150), 45)
    }

    func testAskLeadShrinksForShortSongs() {
        XCTAssertEqual(AutoMixGap.askLead(duration: 200, window: 150), 30)
        XCTAssertEqual(AutoMixGap.askLead(duration: 160, window: 150), 0)
        XCTAssertEqual(AutoMixGap.askLead(duration: 100, window: 150), 0)
    }

    func testAskAt() {
        XCTAssertEqual(AutoMixGap.askAt(duration: 300, window: 150), 105)
        XCTAssertEqual(AutoMixGap.askAt(duration: 200, window: 150), 20)
        XCTAssertEqual(AutoMixGap.askAt(duration: 100, window: 150), 0.1)
    }

    func testShouldAsk() {
        XCTAssertFalse(AutoMixGap.shouldAsk(position: 100, duration: 300, window: 150))
        XCTAssertTrue(AutoMixGap.shouldAsk(position: 105, duration: 300, window: 150))
        XCTAssertTrue(AutoMixGap.shouldAsk(position: 200, duration: 300, window: 150))
    }

    func testServerPositionNeverEarlierThanWindow() {
        XCTAssertEqual(AutoMixGap.serverPosition(position: 105, duration: 300, window: 150), 150)
        XCTAssertEqual(AutoMixGap.serverPosition(position: 170, duration: 300, window: 150), 170)
    }

    func testLateRule() {
        XCTAssertTrue(AutoMixGap.isLate(secondsLeft: 3.99))
        XCTAssertFalse(AutoMixGap.isLate(secondsLeft: 4.0))
    }

    func testStreamNext() {
        XCTAssertTrue(AutoMixGap.shouldStreamNext(secondsLeft: 30, fileReady: false, alreadyQueued: false, hasNext: true))
        XCTAssertFalse(AutoMixGap.shouldStreamNext(secondsLeft: 31, fileReady: false, alreadyQueued: false, hasNext: true))
        XCTAssertFalse(AutoMixGap.shouldStreamNext(secondsLeft: 10, fileReady: true, alreadyQueued: false, hasNext: true))
        XCTAssertFalse(AutoMixGap.shouldStreamNext(secondsLeft: 10, fileReady: false, alreadyQueued: true, hasNext: true))
        XCTAssertFalse(AutoMixGap.shouldStreamNext(secondsLeft: 10, fileReady: false, alreadyQueued: false, hasNext: false))
    }

    func testRanOutCause() {
        func cause(up: Bool = true, bad: Bool = false, ready: Bool = true, pending: Bool = false, dropped: Bool = false) -> String {
            AutoMixGap.ranOutCause(hasUpcoming: up, badItem: bad, fileReady: ready, attachPending: pending, blendDropped: dropped)
        }
        XCTAssertEqual(cause(up: false), "no next song")
        XCTAssertEqual(cause(bad: true), "next item failed")
        XCTAssertEqual(cause(pending: true), "attach pending")
        XCTAssertEqual(cause(dropped: true), "blend dropped")
        XCTAssertEqual(cause(ready: false), "file not on disk")
        XCTAssertEqual(cause(), "other")
    }
}
