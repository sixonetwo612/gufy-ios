import XCTest
@testable import GufyPlayer

// A stand-in for Plex: records what it was asked and fails on demand.
final class StubSync: PlexSyncing, @unchecked Sendable {
    private let lock = NSLock()
    private var failure: PlexError?
    private var log: [String] = []

    func fail(with error: PlexError?) { lock.lock(); failure = error; lock.unlock() }
    var calls: [String] { lock.lock(); defer { lock.unlock() }; return log }

    func scrobble(server: PlexServer, key: String) async throws {
        try record("scrobble \(key)")
    }

    func rate(server: PlexServer, key: String, rating: Int) async throws {
        try record("rate \(key) \(rating)")
    }

    private func record(_ text: String) throws {
        lock.lock()
        defer { lock.unlock() }
        if let failure = failure { throw failure }
        log.append(text)
    }
}

final class SyncQueueTests: XCTestCase {
    private let server = PlexServer(name: "Test", uri: "https://server.example.invalid:32400",
                                    machine: "m", remote: false, token: "fake")

    func testSendWorksWhenOnline() async {
        let sync = StubSync()
        let queue = SyncQueue(file: nil)
        let outcome = await queue.send(.scrobble("5"), server: server, using: sync)
        XCTAssertEqual(outcome, .sent)
        XCTAssertEqual(sync.calls, ["scrobble 5"])
        let waiting = await queue.pending()
        XCTAssertTrue(waiting.isEmpty)
    }

    func testOfflineItemWaitsAndGoesOutLater() async {
        let sync = StubSync()
        let queue = SyncQueue(file: nil)
        sync.fail(with: PlexError("offline"))
        let outcome = await queue.send(.scrobble("5"), server: server, using: sync)
        XCTAssertEqual(outcome, .queued)
        let waiting = await queue.pending()
        XCTAssertEqual(waiting, [.scrobble("5")])

        sync.fail(with: nil)
        await queue.flush(server: server, using: sync)
        XCTAssertEqual(sync.calls, ["scrobble 5"])
        let after = await queue.pending()
        XCTAssertTrue(after.isEmpty)
    }

    func testWaitingItemsGoOutInOrderAndStopAtTheFirstFailure() async {
        let sync = StubSync()
        let queue = SyncQueue(file: nil)
        await queue.enqueue(.scrobble("a"))
        await queue.enqueue(.rate("b", 10))
        sync.fail(with: PlexError("offline"))
        await queue.flush(server: server, using: sync)
        XCTAssertTrue(sync.calls.isEmpty)
        sync.fail(with: nil)
        await queue.flush(server: server, using: sync)
        XCTAssertEqual(sync.calls, ["scrobble a", "rate b 10"])
    }

    func testARefusedItemIsDropped() async {
        let sync = StubSync()
        let queue = SyncQueue(file: nil)
        sync.fail(with: PlexError("gone", status: 404))
        let outcome = await queue.send(.rate("9", 10), server: server, using: sync)
        XCTAssertEqual(outcome, .rejected)
        let waiting = await queue.pending()
        XCTAssertTrue(waiting.isEmpty)
    }

    func testServerTroubleKeepsTheItem() async {
        let sync = StubSync()
        let queue = SyncQueue(file: nil)
        sync.fail(with: PlexError("busy", status: 500))
        let first = await queue.send(.scrobble("1"), server: server, using: sync)
        XCTAssertEqual(first, .queued)
        sync.fail(with: PlexError("sign in", status: 401))
        let second = await queue.send(.scrobble("2"), server: server, using: sync)
        XCTAssertEqual(second, .queued)
        let waiting = await queue.pending()
        XCTAssertEqual(waiting.count, 2)
    }

    func testPermanentErrorRule() {
        XCTAssertTrue(SyncQueue.isPermanent(PlexError("x", status: 404)))
        XCTAssertTrue(SyncQueue.isPermanent(PlexError("x", status: 400)))
        XCTAssertFalse(SyncQueue.isPermanent(PlexError("x", status: 401)))
        XCTAssertFalse(SyncQueue.isPermanent(PlexError("x", status: 429)))
        XCTAssertFalse(SyncQueue.isPermanent(PlexError("x", status: 503)))
        XCTAssertFalse(SyncQueue.isPermanent(PlexError("x")))
    }

    func testOnlyTheNewestRatingOfASongIsKept() async {
        let queue = SyncQueue(file: nil)
        await queue.enqueue(.rate("k", 10))
        await queue.enqueue(.scrobble("k"))
        await queue.enqueue(.rate("k", -1))
        let waiting = await queue.pending()
        XCTAssertEqual(waiting, [.scrobble("k"), .rate("k", -1)])
    }

    func testTheQueueKeepsAtMostFiveHundred() async {
        let queue = SyncQueue(file: nil)
        for n in 0..<505 { await queue.enqueue(.scrobble("\(n)")) }
        let waiting = await queue.pending()
        XCTAssertEqual(waiting.count, 500)
        XCTAssertEqual(waiting.first?.key, "5")
    }

    func testTheQueueSurvivesARestart() async {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("sync-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let first = SyncQueue(file: file)
        await first.enqueue(.scrobble("1"))
        await first.enqueue(.rate("2", 10))
        let second = SyncQueue(file: file)
        let waiting = await second.pending()
        XCTAssertEqual(waiting, [.scrobble("1"), .rate("2", 10)])
    }
}
