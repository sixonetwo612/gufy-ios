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
}
