import XCTest
@testable import GufyPlayer

// DeezerClient with a made-up network: what it asks, what it keeps on disk for a week.
final class DeezerClientTests: XCTestCase {
    private var folder: URL!
    private let clock = GufyTestClock()

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("deezer-test-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func make() -> DeezerClient {
        let clock = self.clock
        return DeezerClient(session: StubURLProtocol.session(), folder: folder, now: { clock.date })
    }

    private func answer(_ request: URLRequest) -> (Int, String) {
        let path = request.url?.path ?? ""
        if path.hasSuffix("/search/artist") {
            return (200, #"{"data":[{"id":42,"name":"Aurora Vale","nb_fan":1234567,"link":"https://www.deezer.com/artist/42"}]}"#)
        }
        if path.hasSuffix("/artist/42/related") {
            return (200, #"{"data":[{"id":5,"name":"Glass Harbor","nb_fan":900}]}"#)
        }
        return (404, "")
    }

    func testAsksOnceThenServesFromDiskForAWeek() async {
        StubURLProtocol.reset { self.answer($0) }
        let client = make()
        let first = await client.extras(for: "Aurora Vale")
        XCTAssertEqual(first?.artist?.fans, 1_234_567)
        XCTAssertEqual(first?.related.map { $0.name }, ["Glass Harbor"])
        XCTAssertEqual(StubURLProtocol.requests.count, 2)

        let again = await client.extras(for: "aurora vale")
        XCTAssertEqual(again, first)
        XCTAssertEqual(StubURLProtocol.requests.count, 2)

        clock.date = clock.date.addingTimeInterval(7 * 24 * 3600 + 1)
        _ = await client.extras(for: "Aurora Vale")
        XCTAssertEqual(StubURLProtocol.requests.count, 4)
    }

    func testSendsOnlyTheNameAsTheQuery() async {
        StubURLProtocol.reset { self.answer($0) }
        _ = await make().extras(for: "Aurora Vale")
        let first = StubURLProtocol.requests.first
        let items = URLComponents(url: first!.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(Set(items.map { $0.name }), ["q", "limit"])
        XCTAssertEqual(items.first { $0.name == "q" }?.value, "Aurora Vale")
        XCTAssertNil(first?.value(forHTTPHeaderField: "Authorization"))
    }

    func testUnknownArtistIsKeptAsNoMatch() async {
        StubURLProtocol.reset { _ in (200, #"{"data":[]}"#) }
        let client = make()
        let found = await client.extras(for: "Nobody")
        XCTAssertNotNil(found)
        XCTAssertNil(found?.artist)
        _ = await client.extras(for: "Nobody")
        XCTAssertEqual(StubURLProtocol.requests.count, 1)
    }

    func testFailureGivesNilAndIsNotKept() async {
        StubURLProtocol.reset { _ in (500, "") }
        let client = make()
        let found = await client.extras(for: "Aurora Vale")
        XCTAssertNil(found)
        StubURLProtocol.reset { self.answer($0) }
        let later = await client.extras(for: "Aurora Vale")
        XCTAssertNotNil(later?.artist)
    }

    func testPictureFromAnotherHostIsNeverFetched() async {
        StubURLProtocol.reset { _ in (200, "x") }
        let data = await make().pictureData("https://evil.example.com/a.jpg")
        XCTAssertNil(data)
        XCTAssertEqual(StubURLProtocol.requests.count, 0)
    }
}
