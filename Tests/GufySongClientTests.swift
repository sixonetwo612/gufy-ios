import XCTest
@testable import GufyPlayer

final class GufySongClientTests: XCTestCase {
    private let home = "http://192.168.1.10:6612"

    private func makeClient() -> GufyServerClient {
        let defaults = UserDefaults(suiteName: "gufy-song-tests-\(UUID().uuidString)")!
        let store = GufyAddressStore(defaults: defaults)
        store.home = home
        store.away = ""
        let session = StubURLProtocol.session()
        let picker = GufyAddressPicker(store: store, session: session, log: { _ in })
        return GufyServerClient(picker: picker, session: session, tokens: MemoryTokenStore(token: "r1"),
                                now: { Date(timeIntervalSince1970: 1_800_000_000) }, log: { _ in })
    }

    private func stub(_ answer: @escaping (URLRequest) -> (Int, String)) {
        StubURLProtocol.reset { request in
            if request.url?.path == "/api/auth/refresh" {
                return (200, """
                {"access_token":"tok","token_type":"Bearer","expires_in":900,"refresh_token":"r2",
                 "user":{"id":"7b1d2f3a-0000-4000-8000-000000000001","username":"sam"}}
                """)
            }
            return answer(request)
        }
    }

    private func calls() -> [URLRequest] {
        return StubURLProtocol.requests.filter { $0.url?.path != "/api/auth/refresh" }
    }

    func testMap200DecodesAndSendsAGetWithABearer() async throws {
        stub { _ in (200, #"{"version":1,"duration":100,"tempo":{"bpm":120,"steady":0.9}}"#) }
        let map = try await makeClient().songMap(hash: "abc123")
        XCTAssertEqual(map?.tempo?.bpm, 120)
        let request = try XCTUnwrap(calls().first)
        XCTAssertEqual(request.url?.path, "/api/analysis/abc123/map")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
    }

    func testMap404IsNil() async throws {
        stub { _ in (404, "") }
        let map = try await makeClient().songMap(hash: "abc123")
        XCTAssertNil(map)
    }

    func testMap403IsNotAllowed() async {
        stub { _ in (403, #"{"message":"no"}"#) }
        let client = makeClient()
        do {
            _ = try await client.songMap(hash: "abc123")
            XCTFail("should have thrown")
        } catch {
            XCTAssertEqual(error as? GufyError, .notAllowed)
        }
    }

    func testMapGarbageIsServer200() async {
        stub { _ in (200, "this is not json") }
        let client = makeClient()
        do {
            _ = try await client.songMap(hash: "abc123")
            XCTFail("should have thrown")
        } catch {
            XCTAssertEqual(error as? GufyError, .server(200))
        }
    }

    func testVoice200GivesTheBytesAndUsesTheRightRequest() async throws {
        stub { _ in (200, "voicebytes") }
        let answer = try await makeClient().voice(hash: "abc123")
        XCTAssertEqual(answer, .ready(Data("voicebytes".utf8)))
        let request = try XCTUnwrap(calls().first)
        XCTAssertEqual(request.url?.path, "/api/analysis/abc123/vocals")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
    }

    func testVoice409IsNotYet() async throws {
        stub { _ in (409, "") }
        let answer = try await makeClient().voice(hash: "abc123")
        XCTAssertEqual(answer, .notYet)
    }

    func testVoice404IsUnknown() async throws {
        stub { _ in (404, "") }
        let answer = try await makeClient().voice(hash: "abc123")
        XCTAssertEqual(answer, .unknown)
    }

    func testVoice403IsNotAllowed() async {
        stub { _ in (403, "") }
        let client = makeClient()
        do {
            _ = try await client.voice(hash: "abc123")
            XCTFail("should have thrown")
        } catch {
            XCTAssertEqual(error as? GufyError, .notAllowed)
        }
    }

    // ---- stem masks ----

    func testMasksAskForTheWholeSongWithFromAndTo() async throws {
        stub { _ in (200, "GMB1") }
        let data = try await makeClient().masks(hash: "abc123", rate: 48000)
        XCTAssertEqual(data, Data("GMB1".utf8))
        XCTAssertEqual(calls().map { $0.url?.absoluteString },
                       [home + "/api/analysis/abc123/masks/48000?from=0&to=4294967295"])
        XCTAssertEqual(calls().first?.httpMethod, "GET")
    }

    func testTheFakeServerRefusesMasksWithoutFromAndTo() {
        func refuses(_ tail: String) -> Bool {
            StubURLProtocol.realServerRefuses(URLRequest(url: URL(string: home + "/api/analysis/abc/" + tail)!))
        }
        XCTAssertTrue(refuses("masks/48000"))
        XCTAssertTrue(refuses("masks/48000?from=0"))
        XCTAssertTrue(refuses("masks/48000?from=0&to=4294967296"))
        XCTAssertFalse(refuses("masks/48000?from=0&to=4294967295"))
        XCTAssertFalse(refuses("map"))
    }

    func testSongMasksFallBackToThe48kOnes() async throws {
        stub { $0.url?.path.hasSuffix("/48000") == true ? (200, "GMB1") : (404, "") }
        let data = try await makeClient().songMasks(hash: "abc123", rate: 44100)
        XCTAssertEqual(data, Data("GMB1".utf8))
        XCTAssertEqual(calls().compactMap { $0.url?.lastPathComponent }, ["44100", "48000"])
    }

    private func masksError(_ status: Int) async -> Error? {
        stub { _ in (status, "") }
        do {
            _ = try await makeClient().songMasks(hash: "abc123", rate: 44100)
            return nil
        } catch {
            return error
        }
    }

    func testMasksTroubleInWords() async throws {
        let cases: [(Int, String, MaskPace.Outcome, Int)] = [
            (400, "Your Gufy server refused the request", .refused, 1),
            (403, "Your Gufy account can't use song analysis", .answered, 1),
            (404, "Your Gufy server hasn't analysed this song yet", .answered, 2),
            (429, "Your Gufy server is too busy. Try again in a minute", .busy, 1),
            (500, "Your Gufy server had a problem. Try again later", .trouble, 1),
        ]
        for (status, words, outcome, requests) in cases {
            let failure = await masksError(status)
            let error = try XCTUnwrap(failure)
            XCTAssertEqual(SongPartsTrouble.words(for: error), words)
            XCTAssertEqual(MaskPace.outcome(of: error), outcome)
            XCTAssertEqual(calls().count, requests, "requests after \(status)")
        }
    }
}
