import XCTest
@testable import GufyPlayer

final class PlayQueueTests: XCTestCase {
    private let songs = Array(FakeLibrary.big(count: 6).tracks)
    private func titles(_ items: [QueueItem]) -> [String] { items.map { $0.track.key } }
    private var keys: [String] { songs.map { $0.key } }

    func testStartFromMiddle() {
        let queue = PlayQueue.start(tracks: songs, from: 2, shuffle: false)
        XCTAssertEqual(queue.current?.track.key, keys[2])
        XCTAssertEqual(titles(queue.history), Array(keys[0..<2]))
        XCTAssertEqual(titles(queue.upcoming), Array(keys[3...]))
    }

    func testStartOutOfRangeIsEmpty() {
        XCTAssertTrue(PlayQueue.start(tracks: songs, from: 99, shuffle: false).isEmpty)
    }

    func testNextAndPrevious() {
        var queue = PlayQueue.start(tracks: songs, from: 0, shuffle: false)
        XCTAssertTrue(queue.next())
        XCTAssertEqual(queue.current?.track.key, keys[1])
        XCTAssertTrue(queue.previous())
        XCTAssertEqual(queue.current?.track.key, keys[0])
        XCTAssertFalse(queue.previous())          // already at the start
        XCTAssertEqual(queue.current?.track.key, keys[0])
    }

    func testNextAtEndStopsUnlessRepeatAll() {
        var queue = PlayQueue.start(tracks: songs, from: 5, shuffle: false)
        XCTAssertFalse(queue.canGoNext)
        XCTAssertFalse(queue.next())
        queue.repeatMode = .all
        XCTAssertTrue(queue.canGoNext)
        XCTAssertTrue(queue.next())
        XCTAssertEqual(queue.current?.track.key, keys[0])
    }

    func testRepeatOneStaysAfterEnd() {
        var queue = PlayQueue.start(tracks: songs, from: 1, shuffle: false)
        queue.repeatMode = .one
        XCTAssertEqual(queue.itemAfterEnd()?.track.key, keys[1])
        queue.advanceAfterEnd()
        XCTAssertEqual(queue.current?.track.key, keys[1])
        // The next button still moves on.
        XCTAssertTrue(queue.next())
        XCTAssertEqual(queue.current?.track.key, keys[2])
    }

    func testRepeatCycle() {
        XCTAssertEqual(RepeatMode.off.cycled, .all)
        XCTAssertEqual(RepeatMode.all.cycled, .one)
        XCTAssertEqual(RepeatMode.one.cycled, .off)
    }

    func testShuffleKeepsCurrentSongAndAllSongs() {
        var queue = PlayQueue.start(tracks: songs, from: 3, shuffle: false)
        queue.setShuffle(true)
        XCTAssertTrue(queue.isShuffled)
        XCTAssertEqual(queue.current?.track.key, keys[3])
        XCTAssertEqual(queue.history.count, 0)
        XCTAssertEqual(Set(queue.items.map { $0.track.key }), Set(keys))
        XCTAssertEqual(queue.items.count, songs.count)
    }

    func testShuffleOffRestoresOrderAndCurrent() {
        var queue = PlayQueue.start(tracks: songs, from: 3, shuffle: false)
        queue.setShuffle(true)
        queue.next()
        let playing = queue.current?.track.key
        queue.setShuffle(false)
        XCTAssertFalse(queue.isShuffled)
        XCTAssertEqual(titles(queue.items), keys)
        XCTAssertEqual(queue.current?.track.key, playing)
    }

    func testStartWithShuffleOnKeepsChosenSongFirst() {
        let queue = PlayQueue.start(tracks: songs, from: 4, shuffle: true)
        XCTAssertEqual(queue.current?.track.key, keys[4])
        XCTAssertEqual(queue.items.count, songs.count)
    }

    func testJump() {
        var queue = PlayQueue.start(tracks: songs, from: 0, shuffle: false)
        let target = queue.upcoming[3].id
        XCTAssertTrue(queue.jump(toID: target))
        XCTAssertEqual(queue.current?.track.key, keys[4])
        XCTAssertFalse(queue.jump(toID: 9999))
    }

    func testMoveUpcoming() {
        var queue = PlayQueue.start(tracks: songs, from: 0, shuffle: false)
        // Upcoming is songs 1...5. Move the first one (song 1) to the end.
        queue.moveUpcoming(fromOffsets: IndexSet(integer: 0), toOffset: 5)
        XCTAssertEqual(titles(queue.upcoming), [keys[2], keys[3], keys[4], keys[5], keys[1]])
        XCTAssertEqual(queue.current?.track.key, keys[0])
    }

    func testRemoveUpcoming() {
        var queue = PlayQueue.start(tracks: songs, from: 1, shuffle: false)
        queue.removeUpcoming(atOffsets: IndexSet([0, 2]))     // songs 2 and 4
        XCTAssertEqual(titles(queue.upcoming), [keys[3], keys[5]])
        XCTAssertEqual(queue.current?.track.key, keys[1])
    }

    func testSongsToFetchAreTheNextOnes() {
        let queue = PlayQueue.start(tracks: songs, from: 4, shuffle: false)
        XCTAssertEqual(queue.songsToFetch(count: 2).map { $0.key }, [keys[5]])
        let middle = PlayQueue.start(tracks: songs, from: 0, shuffle: false)
        XCTAssertEqual(middle.songsToFetch(count: 2).map { $0.key }, [keys[1], keys[2]])
    }

    func testSameSongTwiceHasTwoPlaces() {
        let twice = [songs[0], songs[0]]
        let queue = PlayQueue.start(tracks: twice, from: 0, shuffle: false)
        XCTAssertNotEqual(queue.items[0].id, queue.items[1].id)
    }
}
