import XCTest
@testable import GufyPlayer

// The shared MusicBrainz client with a made-up network and a fake clock.
final class MusicBrainzClientTests: XCTestCase {
    private let clock = GufyTestClock()
    private let slept = Slept()

    final class Slept: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [Double] = []
        var all: [Double] { lock.lock(); defer { lock.unlock() }; return list }
        func add(_ value: Double) { lock.lock(); list.append(value); lock.unlock() }
    }

    // `moving`: sleeping moves the fake clock on.
    private func make(moving: Bool = true) -> MusicBrainzClient {
        let clock = self.clock, slept = self.slept
        return MusicBrainzClient(session: StubURLProtocol.session(), now: { clock.date },
                                 sleep: { seconds in
                                     slept.add(seconds)
                                     if moving { clock.date = clock.date.addingTimeInterval(seconds) }
                                 })
    }

    func testBusyIsAskedAgainUntilItAnswers() async {
        let count = Slept()
        StubURLProtocol.reset { _ in
            count.add(1)
            return count.all.count < 3 ? (503, "") : (200, "ok")
        }
        let answer = await make().get("artist", [("query", "a+b")])
        XCTAssertEqual(answer, .data(Data("ok".utf8)))
        XCTAssertEqual(slept.all, [2, 4])
        let request = StubURLProtocol.requests.first
        XCTAssertEqual(request?.url?.absoluteString, "https://musicbrainz.org/ws/2/artist?query=a%2Bb&fmt=json")
        XCTAssertEqual(request?.value(forHTTPHeaderField: "User-Agent"), "Gufy/1.0")
    }

    func testSixBusyAnswersGiveUp() async {
        StubURLProtocol.reset { _ in (503, "") }
        let answer = await make().get("artist", [])
        XCTAssertEqual(answer, .busy)
        XCTAssertEqual(StubURLProtocol.requests.count, 6)
        XCTAssertEqual(slept.all, [2, 4, 8, 16, 30])
    }

    func testRetryAfterIsKeptAndCapped() async {
        StubURLProtocol.reset(headers: ["Retry-After": "10"]) { _ in (429, "") }
        _ = await make().get("artist", [])
        XCTAssertEqual(slept.all, [10, 10, 10, 16, 30])
        StubURLProtocol.reset(headers: ["Retry-After": "600"]) { _ in (503, "") }
        _ = await make().get("artist", [])
        XCTAssertEqual(Array(slept.all.suffix(5)), [60, 60, 60, 60, 60])
    }

    func testOtherStatusIsNotAskedAgain() async {
        StubURLProtocol.reset { _ in (404, "") }
        let answer = await make().get("work/x", [])
        XCTAssertEqual(answer, .refused(404))
        XCTAssertEqual(StubURLProtocol.requests.count, 1)
    }

    func testCallersAtOnceAreSpaced() async {
        StubURLProtocol.reset { _ in (200, "ok") }
        let client = make(moving: false)
        async let first = client.get("artist", [])
        async let second = client.get("artist", [])
        async let third = client.get("artist", [])
        _ = await (first, second, third)
        let waits = slept.all.sorted()
        XCTAssertEqual(waits.count, 2)
        XCTAssertEqual(waits.first ?? 0, 1.1, accuracy: 0.001)
        XCTAssertEqual(waits.last ?? 0, 2.2, accuracy: 0.001)
    }

    func testAClockSetBackDoesNotWaitLong() async {
        StubURLProtocol.reset { _ in (200, "ok") }
        let client = make()
        _ = await client.get("artist", [])
        clock.date = clock.date.addingTimeInterval(-3_600)
        _ = await client.get("artist", [])
        XCTAssertTrue(slept.all.isEmpty)
    }

    func testCancelledAsksNothingMore() async {
        StubURLProtocol.reset { _ in (503, "") }
        // Cancelled while waiting to try again.
        let client = MusicBrainzClient(session: StubURLProtocol.session(), sleep: { _ in throw CancellationError() })
        let answer = await client.get("artist", [])
        XCTAssertEqual(answer, .offline)
        XCTAssertEqual(StubURLProtocol.requests.count, 1)
        // Cancelled before it starts.
        let other = make()
        let task = Task { () -> MusicBrainzClient.Answer in
            withUnsafeCurrentTask { $0?.cancel() }
            return await other.get("artist", [])
        }
        let cancelled = await task.value
        XCTAssertEqual(cancelled, .offline)
        XCTAssertEqual(StubURLProtocol.requests.count, 1)
    }
}
