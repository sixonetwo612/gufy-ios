import XCTest
@testable import GufyPlayer

// The queue that the smart Shuffle button starts (PlayQueue.start(tracks:order:)).
final class AutoplayRulesTests: XCTestCase {
    private let songs = Array(FakeLibrary.big(count: 6).tracks)
    private var keys: [String] { songs.map { $0.key } }

    func testStartsInTheGivenOrderAndIsShuffled() {
        let queue = PlayQueue.start(tracks: songs, order: [3, 1, 5, 0, 2, 4])
        XCTAssertTrue(queue.isShuffled)
        XCTAssertEqual(queue.items.map { $0.track.key }, [3, 1, 5, 0, 2, 4].map { keys[$0] })
        XCTAssertEqual(queue.current?.track.key, keys[3])
    }

    func testShuffleOffGoesBackToTheOriginalOrder() {
        var queue = PlayQueue.start(tracks: songs, order: [3, 1, 5, 0, 2, 4])
        queue.setShuffle(false)
        XCTAssertFalse(queue.isShuffled)
        XCTAssertEqual(queue.items.map { $0.track.key }, keys)
        XCTAssertEqual(queue.current?.track.key, keys[3])
    }

    func testSongsMissingFromTheOrderStillPlay() {
        let queue = PlayQueue.start(tracks: songs, order: [4, 4, 99, 2])
        XCTAssertEqual(queue.items.map { $0.track.key }, [4, 2, 0, 1, 3, 5].map { keys[$0] })
    }

    func testEmptyTracksGiveAnEmptyQueue() {
        XCTAssertTrue(PlayQueue.start(tracks: [], order: [0, 1]).isEmpty)
    }
}
