import XCTest
@testable import GufyPlayer

final class PlexSyncClientTests: XCTestCase {
    private let server = PlexServer(name: "Test", uri: "https://server.example.invalid:32400",
                                    machine: "machine-a", remote: false, token: "fake-server-token")

    private func client() -> PlexClient {
        PlexClient(clientID: "test-client", session: StubURLProtocol.session(), retryDelay: 0.01)
    }

    private func query(_ request: URLRequest, _ name: String) -> String? {
        guard let url = request.url,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        return parts.queryItems?.first(where: { $0.name == name })?.value
    }

    func testScrobbleIsAGetWithTheSongKey() async throws {
        StubURLProtocol.reset { _ in (200, "") }
        try await client().scrobble(server: server, key: "4521")
        let request = try XCTUnwrap(StubURLProtocol.requests.first)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.path, "/:/scrobble")
        XCTAssertEqual(query(request, "key"), "4521")
        XCTAssertEqual(query(request, "identifier"), "com.plexapp.plugins.library")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Plex-Token"), "fake-server-token")
    }

    func testLikeIsAPutWithRatingTen() async throws {
        StubURLProtocol.reset { _ in (200, "") }
        try await client().rate(server: server, key: "4521", rating: 10)
        let request = try XCTUnwrap(StubURLProtocol.requests.first)
        XCTAssertEqual(request.httpMethod, "PUT")
        XCTAssertEqual(request.url?.path, "/:/rate")
        XCTAssertEqual(query(request, "key"), "4521")
        XCTAssertEqual(query(request, "rating"), "10")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Plex-Token"), "fake-server-token")
    }

    func testUnlikeSendsMinusOne() async throws {
        StubURLProtocol.reset { _ in (200, "") }
        try await client().rate(server: server, key: "4521", rating: -1)
        XCTAssertEqual(query(try XCTUnwrap(StubURLProtocol.requests.first), "rating"), "-1")
    }

    func testRefusalCarriesTheStatus() async {
        StubURLProtocol.reset { _ in (404, "") }
        do {
            try await client().scrobble(server: server, key: "1")
            XCTFail("should have thrown")
        } catch {
            XCTAssertEqual((error as? PlexError)?.status, 404)
        }
    }

    func testPlayCountAndRatingAreRead() throws {
        let text = #"""
        {"ratingKey": "9", "title": "Counted", "grandparentTitle": "A", "parentTitle": "B",
         "viewCount": 7, "userRating": 10.0,
         "Media": [{"container": "flac", "Part": [{"key": "/library/parts/9/1/file.flac"}]}]}
        """#
        let object = try PlexParse.object(from: Data(text.utf8))
        let track = try XCTUnwrap(PlexParse.track(object))
        XCTAssertEqual(track.viewCount, 7)
        XCTAssertEqual(track.userRating, 10)
    }

    func testMissingCountAndRatingStayEmpty() throws {
        let track = try XCTUnwrap(PlexParse.track(try PlexParse.object(from: Data(Fixtures.track.utf8))))
        XCTAssertNil(track.viewCount)
        XCTAssertNil(track.userRating)
    }
}
