import XCTest
@testable import GufyPlayer

final class AutoMixTransitionQueueTests: XCTestCase {
    private let nowDate = Date(timeIntervalSince1970: 1_800_000_000)
    private var file: URL!

    override func setUp() {
        file = FileManager.default.temporaryDirectory
            .appendingPathComponent("gufy-transitions-\(UUID().uuidString).json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: file)
    }

    private func queue(file: URL? = nil) -> AutoMixTransitionQueue {
        let clock = nowDate
        return AutoMixTransitionQueue(file: file ?? self.file, now: { clock })
    }

    // An event number n, `ageSeconds` old. Ids are valid UUIDs made from the number.
    private func event(_ n: Int, ageSeconds: Int = 0) -> AutoMixTransition {
        let id = String(format: "00000000-0000-4000-8000-%012d", n)
        return AutoMixTransition(
            id: id, device: "gufy-ios-test", app: "ios", at: Int(nowDate.timeIntervalSince1970) - ageSeconds,
            fromSong: AutoMixTransitionTests.hashA, toSong: AutoMixTransitionTests.hashB, planId: nil,
            engine: "ios-1", preset: nil, kind: "cut", bars: nil, seconds: 0, tempoChange: nil, keyRelation: nil,
            confidence: nil, fallback: false, source: "device", route: nil, context: "other", shuffle: false,
            outcome: .pending, thumb: nil, skipAfter: nil, noLearn: false)
    }

    private func id(_ n: Int) -> String { event(n).id }

    func testAddedEventIsInTheNextBatch() {
        let q = queue()
        q.add(event(1))
        XCTAssertEqual(q.nextBatch().map { $0.event.id }, [id(1)])
    }

    func testSentPendingEventStaysStoredButIsNotSentAgain() {
        let q = queue()
        q.add(event(1))
        let batch = q.nextBatch()
        q.markSent(batch.map { (id: $0.event.id, revision: $0.revision) })
        XCTAssertTrue(q.nextBatch().isEmpty)
        XCTAssertEqual(q.count, 1)
    }

    func testResolveSendsItAgainWithTheNewOutcomeAndNothingElseChanged() throws {
        let q = queue()
        q.add(event(1))
        q.markSent(q.nextBatch().map { (id: $0.event.id, revision: $0.revision) })
        XCTAssertTrue(q.resolve(id: id(1), outcome: .skippedEarly, skipAfter: 4.5))
        let batch = q.nextBatch()
        let sent = try XCTUnwrap(batch.first).event
        XCTAssertEqual(sent.outcome, .skippedEarly)
        XCTAssertEqual(sent.skipAfter, 4.5)
        var expected = event(1)
        expected.outcome = .skippedEarly
        expected.skipAfter = 4.5
        XCTAssertEqual(sent, expected)
    }

    func testAResolvedEventIsRemovedOnceSent() {
        let q = queue()
        q.add(event(1))
        q.resolve(id: id(1), outcome: .kept, skipAfter: nil)
        q.markSent(q.nextBatch().map { (id: $0.event.id, revision: $0.revision) })
        XCTAssertEqual(q.count, 0)
    }

    func testAChangeDuringASendStaysDirty() {
        let q = queue()
        q.add(event(1))
        let batch = q.nextBatch()                                   // the send starts
        q.resolve(id: id(1), outcome: .playedOut, skipAfter: nil)   // the outcome arrives meanwhile
        q.markSent(batch.map { (id: $0.event.id, revision: $0.revision) })
        let again = q.nextBatch()
        XCTAssertEqual(again.count, 1)
        XCTAssertEqual(again.first?.event.outcome, .playedOut)
    }

    func testThumbMakesItDirtyAgain() {
        let q = queue()
        q.add(event(1))
        q.markSent(q.nextBatch().map { (id: $0.event.id, revision: $0.revision) })
        XCTAssertTrue(q.setThumb(id: id(1), thumb: 1))
        XCTAssertEqual(q.nextBatch().first?.event.thumb, 1)
    }

    func testAddingAKnownIdChangesOnlyTheOutcomeFields() {
        let q = queue()
        q.add(event(1))
        var again = event(1)
        again.outcome = .replayed
        again.thumb = -1
        again.noLearn = true
        again.kind = "blend"            // must not change
        again.seconds = 9               // must not change
        q.add(again)
        XCTAssertEqual(q.count, 1)
        let saved = q.nextBatch().first?.event
        XCTAssertEqual(saved?.outcome, .replayed)
        XCTAssertEqual(saved?.thumb, -1)
        XCTAssertEqual(saved?.noLearn, true)
        XCTAssertEqual(saved?.kind, "cut")
        XCTAssertEqual(saved?.seconds, 0)
    }

    func testAnOutcomeNeverGoesBackToPending() {
        let q = queue()
        q.add(event(1))
        q.resolve(id: id(1), outcome: .kept, skipAfter: nil)
        q.resolve(id: id(1), outcome: .pending, skipAfter: nil)
        XCTAssertEqual(q.nextBatch().first?.event.outcome, .kept)
        q.add(event(1))                                    // an old pending copy arrives again
        XCTAssertEqual(q.nextBatch().first?.event.outcome, .kept)
    }

    func testUnknownIdsReturnFalse() {
        let q = queue()
        XCTAssertFalse(q.resolve(id: id(9), outcome: .kept, skipAfter: nil))
        XCTAssertFalse(q.setThumb(id: id(9), thumb: 1))
    }

    func testTwoHundredFiftyGoInTwoBatches() {
        let q = queue()
        for n in 0..<250 { q.add(event(n, ageSeconds: 1000 - n)) }
        let first = q.nextBatch()
        XCTAssertEqual(first.count, 200)
        XCTAssertEqual(first.first?.event.id, id(0))
        q.markSent(first.map { (id: $0.event.id, revision: $0.revision) })
        XCTAssertEqual(q.nextBatch().count, 50)
    }

    func testEventsOlderThanThirtyDaysAreDropped() {
        let q = queue()
        q.add(event(1, ageSeconds: 31 * 86_400))
        q.add(event(2))
        XCTAssertEqual(q.nextBatch().map { $0.event.id }, [id(2)])
        XCTAssertEqual(q.count, 1)
    }

    func testACleanPendingEventOlderThanADayIsDropped() {
        let q = queue()
        q.add(event(1, ageSeconds: 2 * 86_400))
        q.markSent(q.nextBatch().map { (id: $0.event.id, revision: $0.revision) })
        XCTAssertEqual(q.count, 0, "sent, still pending and over a day old: forgotten")
        q.add(event(2, ageSeconds: 2 * 86_400))
        q.markSent([(id: id(2), revision: -1)])        // a stale revision: stays dirty, so it stays
        XCTAssertEqual(q.count, 1)
    }

    func testADirtyPendingEventOlderThanADayIsKept() {
        let q = queue()
        q.add(event(1, ageSeconds: 2 * 86_400))
        XCTAssertEqual(q.nextBatch().count, 1)
    }

    func testAnInvalidEventIsDropped() {
        let q = queue()
        var bad = event(1)
        bad.fromSong = "nope"
        q.add(bad)
        XCTAssertTrue(q.nextBatch().isEmpty)
        XCTAssertEqual(q.count, 0)
    }

    func testRemoveTakesEventsOut() {
        let q = queue()
        q.add(event(1))
        q.add(event(2))
        q.remove(ids: [id(1)])
        XCTAssertEqual(q.nextBatch().map { $0.event.id }, [id(2)])
    }

    func testFileRoundTripKeepsEventsAndDirtyFlags() {
        let first = queue()
        first.add(event(1))
        first.add(event(2))
        first.markSent(first.nextBatch().filter { $0.event.id == id(1) }.map { (id: $0.event.id, revision: $0.revision) })
        let again = queue()
        XCTAssertEqual(again.count, 2)
        XCTAssertEqual(again.nextBatch().map { $0.event.id }, [id(2)])
    }

    func testACorruptFileStartsEmpty() throws {
        try Data("not json".utf8).write(to: file)
        let q = queue()
        XCTAssertEqual(q.count, 0)
        q.add(event(1))
        XCTAssertEqual(q.count, 1)
    }

    func testOnlyTwoThousandAreKeptAndTheOldestGo() {
        let q = queue()
        for n in 0..<2005 { q.add(event(n, ageSeconds: 5000 - n)) }
        XCTAssertEqual(q.count, 2000)
        let all = q.nextBatch()
        XCTAssertEqual(all.first?.event.id, id(5))
    }
}
