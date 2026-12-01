import XCTest
@testable import GufyPlayer

final class GufyAutoMixClientTests: XCTestCase {
    private let home = "http://192.168.1.10:6612"

    private func refreshJSON() -> String {
        return """
        {"access_token":"tok","token_type":"Bearer","expires_in":900,"refresh_token":"r2",
         "user":{"id":"7b1d2f3a-0000-4000-8000-000000000001","username":"sam"}}
        """
    }

    // A client that is signed in already (it holds a refresh token), so the first call refreshes.
    private func makeClient() -> GufyServerClient {
        let defaults = UserDefaults(suiteName: "gufy-automix-tests-\(UUID().uuidString)")!
        let store = GufyAddressStore(defaults: defaults)
        store.home = home
        store.away = ""
        let session = StubURLProtocol.session()
        let picker = GufyAddressPicker(store: store, session: session, log: { _ in })
        return GufyServerClient(picker: picker, session: session, tokens: MemoryTokenStore(token: "r1"),
                                now: { Date(timeIntervalSince1970: 1_800_000_000) }, log: { _ in })
    }

    // Answers the refresh, and everything else with `answer`.
    private func stub(_ answer: @escaping (URLRequest) -> (Int, String)) {
        StubURLProtocol.reset { request in
            if request.url?.path == "/api/auth/refresh" { return (200, self.refreshJSON()) }
            return answer(request)
        }
    }

    private func callsAfterRefresh() -> [URLRequest] {
        return StubURLProtocol.requests.filter { $0.url?.path != "/api/auth/refresh" }
    }

    private func body(_ request: URLRequest) -> [String: Any] {
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open()
            var bytes = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read <= 0 { break }
                bytes.append(buffer, count: read)
            }
            stream.close()
            data = bytes
        }
        guard let data = data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return json
    }

    func testLookupPostsTheSongsAndDecodesTheList() async throws {
        stub { _ in
            (200, #"[{"hash":"ab","state":"ready","ready":true,"rates":[48000]},{"hash":"cd","state":"missing","ready":false,"needs_upload":true}]"#)
        }
        let client = makeClient()
        let list = try await client.analysisLookup(hashes: ["ab", "cd"], rate: 48000)
        XCTAssertEqual(list.count, 2)
        XCTAssertTrue(list[0].ready)
        XCTAssertTrue(list[1].needsUpload)
        let request = try XCTUnwrap(callsAfterRefresh().first)
        XCTAssertEqual(request.url?.path, "/api/analysis/lookup")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
        let songs = body(request)["songs"] as? [[String: Any]]
        XCTAssertEqual(songs?.count, 2)
        XCTAssertEqual(songs?[0]["hash"] as? String, "ab")
        XCTAssertEqual(songs?[0]["rate"] as? Int, 48000)
    }

    func testWaitRenderIsAGetWithATimeoutAndABearer() async throws {
        stub { _ in (200, #"{"state":"queued"}"#) }
        let client = makeClient()
        let state = try await client.waitRender(key: "abc_def")
        XCTAssertEqual(state.kind, .queued)
        let request = try XCTUnwrap(callsAfterRefresh().first)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.path, "/api/automix/render/abc_def/wait")
        XCTAssertEqual(request.url?.query, "timeout=20")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
    }

    func testStartRenderRefusedWithA403IsNotAllowed() async {
        stub { _ in (403, #"{"message":"no"}"#) }
        let client = makeClient()
        let ask = AutoMixAsk(key: "K", rate: 44100, earliest: 0, position: 0, inDuration: nil, options: AutoMixOptions())
        do {
            _ = try await client.startRender(ask)
            XCTFail("should have thrown")
        } catch {
            XCTAssertEqual(error as? GufyError, .notAllowed)
        }
    }

    func testRenderAudioGivesTheBytes() async throws {
        stub { _ in (200, "abcdefgh") }
        let client = makeClient()
        let data = try await client.renderAudio(key: "k1")
        XCTAssertEqual(data, Data("abcdefgh".utf8))
        let request = try XCTUnwrap(callsAfterRefresh().first)
        XCTAssertEqual(request.url?.path, "/api/automix/render/k1/audio")
    }

    func testRenderAudio404IsServer404() async {
        stub { _ in (404, "") }
        let client = makeClient()
        do {
            _ = try await client.renderAudio(key: "k1")
            XCTFail("should have thrown")
        } catch {
            XCTAssertEqual(error as? GufyError, .server(404))
        }
    }
}
