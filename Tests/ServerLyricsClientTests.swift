import XCTest
@testable import GufyPlayer

// The library list and lyrics search calls of GufyServerClient, against a stubbed server.
final class ServerLyricsClientTests: XCTestCase {
    static let sessionJSON = """
    {"access_token":"a1","token_type":"Bearer","expires_in":900,"refresh_token":"r1",
     "user":{"id":"7b1d2f3a-0000-4000-8000-000000000001","username":"sam"}}
    """

    // A client with a saved token, so the first call refreshes (the stub answers the session) and then goes on.
    static func makeClient() -> GufyServerClient {
        let defaults = UserDefaults(suiteName: "gufy-lyrics-tests-\(UUID().uuidString)")!
        let store = GufyAddressStore(defaults: defaults)
        store.home = "http://192.168.1.10:6612"
        store.away = ""
        let session = StubURLProtocol.session()
        let picker = GufyAddressPicker(store: store, session: session, log: { _ in })
        return GufyServerClient(picker: picker, session: session, tokens: MemoryTokenStore(token: "r0"), log: { _ in })
    }

    static func bodyData(_ request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var bytes = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            bytes.append(buffer, count: read)
        }
        return bytes
    }

    // Answers the token refresh, and hands every other path to `answer`.
    static func serve(_ answer: @escaping (URLRequest) -> (Int, String)) {
        StubURLProtocol.reset { request in
            if request.url?.path == "/api/auth/refresh" { return (200, sessionJSON) }
            return answer(request)
        }
    }

    func testUploadSendsSnakeCaseJsonWithEverySong() async throws {
        Self.serve { _ in (200, "{\"songs\":2,\"skipped\":0}") }
        let songs = [LibrarySongWire(key: "1", file: "/a.flac", title: "One", artist: "Ann", album: "Alb", durationMs: 1000),
                     LibrarySongWire(key: "2", title: "Two")]
        let done = try await Self.makeClient().libraryUpload(songs)
        XCTAssertEqual(done.songs, 2)
        XCTAssertEqual(done.skipped, 0)
        let put = try XCTUnwrap(StubURLProtocol.requests.first { $0.url?.path == "/api/library/songs" })
        XCTAssertEqual(put.httpMethod, "PUT")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Self.bodyData(put)) as? [String: Any])
        let sent = try XCTUnwrap(json["songs"] as? [[String: Any]])
        XCTAssertEqual(sent.count, 2)
        XCTAssertEqual(sent[0]["duration_ms"] as? Int, 1000)
        XCTAssertEqual(sent[0]["key"] as? String, "1")
        XCTAssertNil(sent[0]["durationMs"])
    }

    func testUpload404ThrowsServer404() async {
        Self.serve { _ in (404, "") }
        do {
            _ = try await Self.makeClient().libraryUpload([LibrarySongWire(key: "1", title: "One")])
            XCTFail("should throw")
        } catch {
            XCTAssertEqual(error as? GufyError, GufyError.server(404))
        }
    }

    func testCountReadsSongs() async throws {
        Self.serve { _ in (200, "{\"songs\":7,\"skipped\":0}") }
        let count = try await Self.makeClient().libraryCount()
        XCTAssertEqual(count, 7)
    }

    func testLyricsSearchDecodesHitsAndEncodesTheQuery() async throws {
        Self.serve { _ in
            (200, "[{\"key\":\"9\",\"file\":\"/f.flac\",\"title\":\"T\",\"artist\":\"A\",\"album\":\"B\",\"line\":\"all you need is love\"}]")
        }
        let hits = try await Self.makeClient().lyricsSearch("love & peace")
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits[0].key, "9")
        XCTAssertEqual(hits[0].line, "all you need is love")
        let asked = try XCTUnwrap(StubURLProtocol.requests.first { $0.url?.path == "/api/lyrics/search" })
        XCTAssertEqual(asked.url?.absoluteString.hasSuffix("?q=love%20%26%20peace"), true)
    }

    func testLyricsSearch404GivesNoHits() async throws {
        Self.serve { _ in (404, "") }
        let hits = try await Self.makeClient().lyricsSearch("love")
        XCTAssertEqual(hits, [])
    }

    func testLyricsStatusDecodesAnd404IsNil() async throws {
        Self.serve { _ in (200, "{\"songs\":10,\"checked\":4,\"found\":3,\"online\":true}") }
        let status = try await Self.makeClient().lyricsStatus()
        XCTAssertEqual(status, ServerLyricStatus(songs: 10, checked: 4, found: 3, online: true))
        Self.serve { _ in (404, "") }
        let none = try await Self.makeClient().lyricsStatus()
        XCTAssertNil(none)
    }

    // P6: GET /api/lyrics/song?key=<percent-encoded>, 200 decodes, 404 is nil, 500 throws.
    func testSongLyricsRequestAndAnswers() async throws {
        Self.serve { _ in
            (200, #"{"key":"a b/1","source":"file","synced":true,"words":true,"verdict":"good","lyrics":"[00:12.30]<00:12.30>hello <00:12.80>world"}"#)
        }
        let got = try await Self.makeClient().songLyrics(key: "a b/1")
        XCTAssertEqual(got?.words, true)
        XCTAssertEqual(got?.verdict, "good")
        XCTAssertEqual(got?.lyrics, "[00:12.30]<00:12.30>hello <00:12.80>world")
        let request = try XCTUnwrap(StubURLProtocol.requests.first { $0.url?.path == "/api/lyrics/song" })
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertTrue(request.url?.absoluteString.hasSuffix("/api/lyrics/song?key=a%20b%2F1") ?? false)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer a1")

        Self.serve { _ in (404, "{}") }
        let none = try await Self.makeClient().songLyrics(key: "5")
        XCTAssertNil(none)

        Self.serve { _ in (500, "") }
        do {
            _ = try await Self.makeClient().songLyrics(key: "5")
            XCTFail("should throw")
        } catch {
            XCTAssertEqual(error as? GufyError, GufyError.server(500))
        }
    }

    func testSongLyricsDecodesNullVerdict() async throws {
        Self.serve { _ in (200, #"{"key":"5","source":"tag","synced":false,"words":false,"verdict":null,"lyrics":"plain"}"#) }
        let got = try await Self.makeClient().songLyrics(key: "5")
        XCTAssertNil(got?.verdict)
        XCTAssertEqual(got?.synced, false)
    }
}
