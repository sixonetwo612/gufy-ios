import XCTest
@testable import GufyPlayer

final class GufyListenQueueTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var file: URL!

    override func setUp() {
        file = FileManager.default.temporaryDirectory
            .appendingPathComponent("gufy-queue-\(UUID().uuidString).json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: file)
    }

    private func queue() -> GufyListenQueue {
        let clock = now
        return GufyListenQueue(file: file, now: { clock })
    }

    private func listen(_ number: Int, ageDays: Double = 0) -> GufyListen {
        return GufyListen(id: "id-\(number)", title: "Song \(number)", artist: "Artist", album: "Album",
                          seconds: 200, playedAt: Int(now.timeIntervalSince1970 - ageDays * 86_400))
    }

    func testListensSurviveARestartWithTheSameIds() {
        let first = queue()
        first.add(listen(1))
        first.add(listen(2))
        let again = queue()
        XCTAssertEqual(again.count, 2)
        XCTAssertEqual(again.nextBatch().map { $0.id }, ["id-1", "id-2"])
    }

    func testIdsStayTheSameAcrossRetries() {
        let q = queue()
        q.add(listen(1))
        let one = q.nextBatch().map { $0.id }
        let two = q.nextBatch().map { $0.id }
        XCTAssertEqual(one, two)
        XCTAssertEqual(q.count, 1, "reading a batch removes nothing")
    }

    func testBatchesHoldAtMostTwoHundredAndGoOldestFirst() {
        let q = queue()
        for number in 0..<450 { q.add(listen(number)) }
        let first = q.nextBatch()
        XCTAssertEqual(first.count, 200)
        XCTAssertEqual(first.first?.id, "id-0")
        q.remove(ids: first.map { $0.id })
        let second = q.nextBatch()
        XCTAssertEqual(second.count, 200)
        XCTAssertEqual(second.first?.id, "id-200")
        q.remove(ids: second.map { $0.id })
        XCTAssertEqual(q.nextBatch().count, 50)
    }

    func testOnlyTwoThousandAreKeptAndTheOldestGo() {
        let q = queue()
        for number in 0..<2105 { q.add(listen(number)) }
        XCTAssertEqual(q.count, 2000)
        XCTAssertEqual(q.nextBatch().first?.id, "id-105")
    }

    func testListensOverThirtyDaysOldAreDroppedBeforeSending() {
        let q = queue()
        q.add(listen(1, ageDays: 31))
        q.add(listen(2, ageDays: 29))
        q.add(listen(3, ageDays: 1))
        XCTAssertEqual(q.nextBatch().map { $0.id }, ["id-2", "id-3"])
        XCTAssertEqual(q.count, 2)
    }

    func testRemoveTakesOutOnlyTheSentOnes() {
        let q = queue()
        for number in 1...3 { q.add(listen(number)) }
        q.remove(ids: ["id-2"])
        XCTAssertEqual(q.nextBatch().map { $0.id }, ["id-1", "id-3"])
    }

    func testMakeTidiesTextAndKeepsSecondsInRange() throws {
        let long = String(repeating: "a", count: 300)
        let made = try XCTUnwrap(GufyListen.make(title: "  Hello\n ", artist: long, album: "  ", seconds: 99_999,
                                                 playedAt: now.addingTimeInterval(600), now: now))
        XCTAssertEqual(made.title, "Hello")
        XCTAssertEqual(made.artist.count, 200)
        XCTAssertNil(made.album, "a blank album is left out")
        XCTAssertEqual(made.seconds, 21_600)
        XCTAssertEqual(made.playedAt, Int(now.timeIntervalSince1970), "never in the future")
        XCTAssertNil(GufyListen.make(title: " ", artist: "A", album: nil, seconds: 30, playedAt: now, now: now))
        XCTAssertNil(GufyListen.make(title: "T", artist: "A", album: nil, seconds: 0, playedAt: now, now: now))
    }

    func testWireJsonHasExactlyTheServersKeys() throws {
        let with = GufyListenWire(GufyListen(id: "x", title: "T", artist: "A", album: "B", seconds: 5, playedAt: 7))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(with)) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["id", "title", "artist", "album", "seconds", "played_at"])
        let without = GufyListenWire(GufyListen(id: "x", title: "T", artist: "A", album: nil, seconds: 5, playedAt: 7))
        let small = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(without)) as? [String: Any])
        XCTAssertEqual(Set(small.keys), ["id", "title", "artist", "seconds", "played_at"])
    }

    // MARK: how a listen ended

    private func wireKeys(_ listen: GufyListen, withEndings: Bool = true) throws -> [String: Any] {
        let data = try JSONEncoder().encode(GufyListenWire(listen, withEndings: withEndings))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func testWireHasEndedAndEndPositionOnlyWhenSet() throws {
        let plain = try wireKeys(listen(1))
        XCTAssertNil(plain["ended"])
        XCTAssertNil(plain["end_position"])
        let ended = GufyListen(id: "id-1", title: "T", artist: "A", album: nil, seconds: 60, playedAt: 5,
                               ended: .mixedOut, endPosition: 187.26)
        let json = try wireKeys(ended)
        XCTAssertEqual(json["ended"] as? String, "mixed_out")
        XCTAssertEqual(json["end_position"] as? Double, 187.3)
        let stripped = try wireKeys(ended, withEndings: false)
        XCTAssertNil(stripped["ended"])
        XCTAssertNil(stripped["end_position"])
    }

    func testEndPositionIsClamped() {
        let high = GufyListen(title: "T", artist: "A", album: nil, seconds: 60, playedAt: 5, ended: .finished, endPosition: 99_999)
        XCTAssertEqual(high.endPosition, 21_600)
        let low = GufyListen(title: "T", artist: "A", album: nil, seconds: 60, playedAt: 5, ended: .skipped, endPosition: -4)
        XCTAssertEqual(low.endPosition, 0)
    }

    func testAnOldSavedFileWithoutTheNewFieldsStillLoads() throws {
        let old = "[{\"id\":\"id-7\",\"title\":\"T\",\"artist\":\"A\",\"seconds\":90,\"playedAt\":1799999000}]"
        try Data(old.utf8).write(to: file)
        let q = queue()
        XCTAssertEqual(q.count, 1)
        let loaded = q.nextBatch().first
        XCTAssertEqual(loaded?.id, "id-7")
        XCTAssertNil(loaded?.ended)
        XCTAssertNil(loaded?.endPosition)
    }

    func testEndingsSurviveARestart() {
        let first = queue()
        first.add(GufyListen(id: "id-1", title: "T", artist: "A", album: nil, seconds: 60,
                             playedAt: Int(now.timeIntervalSince1970), ended: .skipped, endPosition: 41.5))
        let again = queue().nextBatch().first
        XCTAssertEqual(again?.ended, .skipped)
        XCTAssertEqual(again?.endPosition, 41.5)
    }
}
