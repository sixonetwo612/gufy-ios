import XCTest
@testable import GufyPlayer

final class PlayRulesTests: XCTestCase {
    func testThirtySecondsCountsInALongSong() {
        XCTAssertTrue(PlayRules.counts(played: 30, duration: 200, ended: false))
        XCTAssertFalse(PlayRules.counts(played: 29.9, duration: 200, ended: false))
    }

    func testHalfOfAShortSongCounts() {
        // 40 s song: half is 20 s.
        XCTAssertTrue(PlayRules.counts(played: 20, duration: 40, ended: false))
        XCTAssertFalse(PlayRules.counts(played: 19, duration: 40, ended: false))
        // 10 s song: half is 5 s.
        XCTAssertTrue(PlayRules.counts(played: 5, duration: 10, ended: false))
    }

    func testEndingAlwaysCountsButNothingPlayedDoesNot() {
        XCTAssertTrue(PlayRules.counts(played: 0, duration: 200, ended: true))
        XCTAssertFalse(PlayRules.counts(played: 0, duration: 200, ended: false))
    }

    func testUnknownLengthNeedsThirtySeconds() {
        XCTAssertTrue(PlayRules.counts(played: 30, duration: nil, ended: false))
        XCTAssertFalse(PlayRules.counts(played: 29, duration: nil, ended: false))
    }
}

final class PlaySessionTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    func testPausedTimeIsNotCounted() {
        var session = PlaySession(track: "7", album: "al", artist: "ar", duration: 200, playing: true, at: start)
        session.setPlaying(false, at: start.addingTimeInterval(10))    // 10 s played
        session.setPlaying(true, at: start.addingTimeInterval(100))    // 90 s paused
        XCTAssertEqual(session.played(at: start.addingTimeInterval(120)), 30, accuracy: 0.001)
        let record = session.record(ended: false, at: start.addingTimeInterval(120))
        XCTAssertEqual(record, PlayRecord(time: 1_700_000_120, track: "7", album: "al", artist: "ar", seconds: 30))
    }

    func testARecordIsMadeOnlyOnce() {
        var session = PlaySession(track: "7", album: "al", artist: "ar", duration: 200, playing: true, at: start)
        XCTAssertNotNil(session.record(ended: true, at: start.addingTimeInterval(200)))
        XCTAssertNil(session.record(ended: true, at: start.addingTimeInterval(201)))
    }

    func testShortListenDoesNotCountUntilItEnds() {
        var session = PlaySession(track: "7", album: "al", artist: "ar", duration: 200, playing: false, at: start)
        session.setPlaying(true, at: start.addingTimeInterval(5))
        XCTAssertNil(session.record(ended: false, at: start.addingTimeInterval(20)))   // 15 s: too short
        let record = session.record(ended: true, at: start.addingTimeInterval(20))     // but it ended
        XCTAssertEqual(record?.seconds, 15)
    }
}
