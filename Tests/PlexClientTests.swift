import XCTest
@testable import GufyPlayer

final class PlexClientTests: XCTestCase {
    private let server = PlexServer(name: "Test", uri: "https://server.example.invalid:32400",
                                    machine: "machine-a", remote: false, token: "fake-server-token")

    private func client() -> PlexClient {
        return PlexClient(clientID: "test-client", session: StubURLProtocol.session(), retryDelay: 0.01)
    }

    private func query(_ request: URLRequest, _ name: String) -> String? {
        guard let url = request.url,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        return parts.queryItems?.first(where: { $0.name == name })?.value
    }

    func testTracksArePagedTwoHundredAtATime() async throws {
        StubURLProtocol.reset { request in
            let start = Int(self.query(request, "X-Plex-Container-Start") ?? "0") ?? 0
            let count = min(200, 450 - start)
            return (200, Fixtures.tracksPage(start: start, count: max(count, 0), total: 450))
        }
        let tracks = try await client().tracks(server: server, section: "4")
        XCTAssertEqual(tracks.count, 450)
        XCTAssertEqual(tracks.first?.key, "0")
        XCTAssertEqual(tracks.last?.key, "449")
        let starts = StubURLProtocol.requests.compactMap { query($0, "X-Plex-Container-Start") }
        XCTAssertEqual(starts, ["0", "200", "400"])
        let sizes = StubURLProtocol.requests.compactMap { query($0, "X-Plex-Container-Size") }
        XCTAssertEqual(sizes, ["200", "200", "200"])
        XCTAssertTrue(StubURLProtocol.requests.allSatisfy { $0.url?.path == "/library/sections/4/all" })
    }

    func testRequestsCarryTokenAndClientHeaders() async throws {
        StubURLProtocol.reset { _ in (200, Fixtures.sections) }
        let sections = try await client().musicSections(server: server)
        XCTAssertEqual(sections, ["4", "7"])
        let request = try XCTUnwrap(StubURLProtocol.requests.first)
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Plex-Token"), "fake-server-token")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Plex-Client-Identifier"), "test-client")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
        XCTAssertNil(request.url?.query, "the token goes in a header, not the address")
    }

    func testServerErrorIsRetried() async throws {
        var calls = 0
        let lock = NSLock()
        StubURLProtocol.reset { _ in
            lock.lock(); calls += 1; let now = calls; lock.unlock()
            return now < 3 ? (503, "") : (200, Fixtures.sections)
        }
        let sections = try await client().musicSections(server: server)
        XCTAssertEqual(sections, ["4", "7"])
        XCTAssertEqual(StubURLProtocol.requests.count, 3)
    }

    func testNotFoundIsNotRetriedAndHidesAddress() async {
        StubURLProtocol.reset { _ in (404, "") }
        do {
            _ = try await client().musicSections(server: server)
            XCTFail("should fail")
        } catch {
            XCTAssertEqual(StubURLProtocol.requests.count, 1)
            let text = error.localizedDescription
            XCTAssertTrue(text.contains("404"))
            XCTAssertFalse(text.contains("example.invalid"))
            XCTAssertFalse(text.contains("fake-server-token"))
        }
    }

    func testStartAndPollPin() async throws {
        StubURLProtocol.reset { request in
            if request.httpMethod == "POST" { return (201, Fixtures.pin) }
            return (200, Fixtures.pinApproved)
        }
        let plex = client()
        let pin = try await plex.startPin()
        XCTAssertEqual(pin, PlexPin(id: 123456, code: "abcd1234efgh"))
        let token = try await plex.pollPin(id: pin.id)
        XCTAssertEqual(token, "fake-account-token")
        XCTAssertEqual(StubURLProtocol.requests.last?.url?.path, "/api/v2/pins/123456")
        let link = try XCTUnwrap(plex.authURL(code: pin.code)).absoluteString
        XCTAssertTrue(link.hasPrefix("https://app.plex.tv/auth#?clientID=test-client&code=abcd1234efgh"))
    }

    // Each server is reached through the best address that answers as the right machine.
    func testServersPickTheBestAnsweringAddress() async throws {
        StubURLProtocol.reset { request in
            let host = request.url?.host ?? ""
            if host == "plex.tv" { return (200, Fixtures.resources) }
            switch host {
            case "lan-one.example.invalid":
                return (200, Fixtures.identity("someone-else"))   // a different machine: not it
            case "public.example.invalid":
                return (200, Fixtures.identity("machine-a"))
            case "relay.example.invalid":
                return (200, Fixtures.identity("machine-a"))
            default:
                return (-1, "")                                  // the friend's server is off
            }
        }
        let found = try await client().servers(accountToken: "account")
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.name, "Home")
        XCTAssertEqual(found.first?.uri, "https://public.example.invalid:32400")
        XCTAssertEqual(found.first?.machine, "machine-a")
        XCTAssertEqual(found.first?.token, "fake-server-token")
        XCTAssertEqual(found.first?.remote, true)
    }

    func testPlaylistThatFailsIsSkipped() async throws {
        StubURLProtocol.reset { request in
            switch request.url?.path ?? "" {
            case "/playlists": return (200, Fixtures.playlists)
            case "/playlists/500/items": return (200, Fixtures.playlistItems)
            default: return (404, "")
            }
        }
        let lists = try await client().playlists(server: server)
        XCTAssertEqual(lists.map { $0.title }, ["Road Trip"])
        XCTAssertEqual(lists.first?.tracks.count, 2)
    }

    func testCoverRequestGoesThroughTheTranscoder() throws {
        let request = try XCTUnwrap(PlexClient.coverRequest(server: server, thumb: "/library/metadata/88/thumb/1", side: 300))
        let text = try XCTUnwrap(request.url?.absoluteString)
        XCTAssertTrue(text.hasPrefix("https://server.example.invalid:32400/photo/:/transcode?width=300&height=300&minSize=1&upscale=1&url="))
        XCTAssertTrue(text.hasSuffix("url=%2Flibrary%2Fmetadata%2F88%2Fthumb%2F1"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Plex-Token"), "fake-server-token")
        let large = try XCTUnwrap(PlexClient.coverRequest(server: server, thumb: "/t", side: 600, upscale: false))
        XCTAssertTrue(large.url?.absoluteString.contains("upscale=0") ?? false)
    }

    func testLargeCoverThumbReadsMetadata() async throws {
        StubURLProtocol.reset { _ in (200, Fixtures.metadata) }
        let thumb = try await client().largeCoverThumb(server: server, trackKey: "4521")
        XCTAssertEqual(thumb, "/library/metadata/4521/thumb/2")
        XCTAssertEqual(StubURLProtocol.requests.first?.url?.path, "/library/metadata/4521")
    }
}
