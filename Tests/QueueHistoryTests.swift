import XCTest
@testable import GufyPlayer

// Earlier queues (Sources/Core/QueueHistory.swift). Pins the rules at the top of QueueHistory.
// Skipped until the queue-history piece is built: the builder removes the `try skipUntilBuilt()` lines.
final class QueueHistoryTests: XCTestCase {
    private func skipUntilBuilt() throws { throw XCTSkip("QueueHistory not built yet") }

    private func songs(_ n: Int, album: String = "", artist: String = "A") -> [Track] {
        (0..<n).map { Track(key: "\(album)\($0)", title: "Song \($0)", artist: artist, album: album, albumKey: album) }
    }

    func testNewestFirstAndLimit() throws {
        try skipUntilBuilt()
        let history = QueueHistory(file: nil)
        for i in 0..<(QueueHistory.limit + 5) {
            history.record(tracks: songs(3, album: "al\(i)"), index: 0, now: Date(timeIntervalSince1970: Double(i)))
        }
        XCTAssertEqual(history.entries.count, QueueHistory.limit)
        XCTAssertEqual(history.entries.first?.tracks.first?.albumKey, "al\(QueueHistory.limit + 4)")
    }

    func testShortQueueNotKept() throws {
        try skipUntilBuilt()
        let history = QueueHistory(file: nil)
        history.record(tracks: songs(1), index: 0)
        history.record(tracks: [], index: 0)
        XCTAssertTrue(history.entries.isEmpty)
    }

    func testSameSongsReplaceNewest() throws {
        try skipUntilBuilt()
        let history = QueueHistory(file: nil)
        history.record(tracks: songs(4, album: "x"), index: 0, now: Date(timeIntervalSince1970: 1))
        history.record(tracks: songs(4, album: "x"), index: 2, now: Date(timeIntervalSince1970: 2))
        XCTAssertEqual(history.entries.count, 1)
        XCTAssertEqual(history.entries[0].index, 2)
        XCTAssertEqual(history.entries[0].savedAt, Date(timeIntervalSince1970: 2))
    }

    func testLongQueueKeepsSongsAroundIndex() throws {
        try skipUntilBuilt()
        let history = QueueHistory(file: nil)
        history.record(tracks: songs(1000), index: 700)
        let entry = try XCTUnwrap(history.entries.first)
        XCTAssertLessThanOrEqual(entry.tracks.count, QueueHistory.maxTracks)
        XCTAssertEqual(entry.tracks[entry.index].key, "700")
    }

    func testFileRoundTripAndBrokenFile() throws {
        try skipUntilBuilt()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("qh-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let history = QueueHistory(file: url)
        history.record(tracks: songs(3, album: "kept"), index: 1)
        history.remove(id: UUID())   // unknown id: nothing changes
        // Saving may happen in the background; a new history must see it after a short wait.
        let expectation = expectation(description: "saved")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { expectation.fulfill() }
        wait(for: [expectation], timeout: 2)
        XCTAssertEqual(QueueHistory(file: url).entries.first?.tracks.first?.albumKey, "kept")
        try Data("not json".utf8).write(to: url)
        XCTAssertTrue(QueueHistory(file: url).entries.isEmpty)
    }

    func testRemoveAndClear() throws {
        try skipUntilBuilt()
        let history = QueueHistory(file: nil)
        history.record(tracks: songs(3, album: "a"), index: 0)
        history.record(tracks: songs(3, album: "b"), index: 0)
        history.remove(id: history.entries[0].id)
        XCTAssertEqual(history.entries.map { $0.tracks[0].albumKey }, ["a"])
        history.clear()
        XCTAssertTrue(history.entries.isEmpty)
    }

    func testTitle() throws {
        try skipUntilBuilt()
        XCTAssertEqual(QueueHistory.title(for: []), "Queue")
        XCTAssertEqual(QueueHistory.title(for: [Track(key: "1", title: "t", artist: "X", album: "Blue", albumKey: "b"),
                                                Track(key: "2", title: "u", artist: "X", album: "Blue", albumKey: "b")]),
                       "Blue")
        let mixed = [Track(key: "1", title: "t", artist: "A", album: "One", albumKey: "1"),
                     Track(key: "2", title: "u", artist: "B", album: "Two", albumKey: "2"),
                     Track(key: "3", title: "v", artist: "A", album: "Three", albumKey: "3")]
        XCTAssertEqual(QueueHistory.title(for: mixed), "A and B")
        let more = mixed + [Track(key: "4", title: "w", artist: "C", album: "Four", albumKey: "4")]
        XCTAssertEqual(QueueHistory.title(for: more), "A, B and more")
        XCTAssertEqual(QueueHistory.title(for: [mixed[0], mixed[2]]), "A")
    }
}
