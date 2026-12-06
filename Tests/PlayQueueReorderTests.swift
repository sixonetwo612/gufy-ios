import XCTest
@testable import GufyPlayer

// Batch 5: PlayQueue.reorderUpcoming (Smooth order).
final class PlayQueueReorderTests: XCTestCase {
    private let songs = Array(FakeLibrary.big(count: 8).tracks)
    private var keys: [String] { songs.map { $0.key } }

    private func upcomingKeys(_ queue: PlayQueue) -> [String] { queue.upcoming.map { $0.track.key } }

    func testPermutationReordersOnlyNextUp() {
        var queue = PlayQueue.start(tracks: songs, from: 2, shuffle: false)
        let ids = queue.items.map { $0.id }
        // next up is songs 3...7 (five songs)
        XCTAssertTrue(queue.reorderUpcoming([1, 0, 4, 2, 3]))
        XCTAssertEqual(upcomingKeys(queue), [keys[4], keys[3], keys[7], keys[5], keys[6]])
        XCTAssertEqual(queue.current?.track.key, keys[2])
        XCTAssertEqual(queue.history.map { $0.track.key }, [keys[0], keys[1]])
        XCTAssertEqual(Set(queue.items.map { $0.id }), Set(ids))   // same places, same ids
    }

    func testNotAPermutationIsIgnored() {
        var queue = PlayQueue.start(tracks: songs, from: 0, shuffle: false)
        let before = queue.items
        XCTAssertFalse(queue.reorderUpcoming([0, 1, 2]))                   // too short
        XCTAssertFalse(queue.reorderUpcoming([0, 0, 1, 2, 3, 4, 5]))       // a place twice
        XCTAssertFalse(queue.reorderUpcoming([1, 2, 3, 4, 5, 6, 9]))       // a place that does not exist
        XCTAssertFalse(queue.reorderUpcoming([0, 1, 2, 3, 4, 5, 6]))       // unchanged
        XCTAssertEqual(queue.items, before)
    }

    func testShuffleStateAndPlainOrderAreKept() {
        var queue = PlayQueue.start(tracks: songs, from: 0, shuffle: true)
        XCTAssertTrue(queue.isShuffled)
        let current = queue.current?.id
        XCTAssertTrue(queue.reorderUpcoming(Array((0..<queue.upcoming.count).reversed())))
        XCTAssertTrue(queue.isShuffled)
        XCTAssertEqual(queue.current?.id, current)
        // Turning shuffle off still puts every song back in the library order.
        queue.setShuffle(false)
        XCTAssertEqual(queue.items.map { $0.track.key }, keys)
    }

    func testEmptyNextUp() {
        var queue = PlayQueue.start(tracks: songs, from: 7, shuffle: false)
        XCTAssertFalse(queue.reorderUpcoming([]))
        var none = PlayQueue()
        XCTAssertFalse(none.reorderUpcoming([]))
    }
}
