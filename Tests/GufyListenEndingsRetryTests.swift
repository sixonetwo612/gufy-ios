import XCTest
@testable import GufyPlayer

// An older server refuses the new listen fields with 400. The app must resend the batch without them
// (not drop it) and then keep leaving them out for the rest of the run.
@MainActor
final class GufyListenEndingsRetryTests: XCTestCase {
    private func bodyJSON(_ request: URLRequest) -> [String: Any] {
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
        guard let data = data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return json
    }

    private func hasEnded(_ request: URLRequest) -> Bool {
        let events = bodyJSON(request)["events"] as? [[String: Any]] ?? []
        return events.contains { $0["ended"] != nil || $0["end_position"] != nil }
    }

    func testAnOldServerGetsTheListenAgainWithoutTheEndings() async {
        let session = """
        {"access_token":"a1","token_type":"Bearer","expires_in":900,"refresh_token":"r1",
         "user":{"id":"7b1d2f3a-0000-4000-8000-000000000001","username":"sam"}}
        """
        StubURLProtocol.reset { request in
            switch request.url?.path {
            case "/api/auth/refresh": return (200, session)
            case "/api/stats/listen":
                // The old server refuses any listen that carries the new keys.
                if self.hasEnded(request) { return (400, "{\"field\":\"events\",\"message\":\"unknown field\"}") }
                return (200, "{\"accepted\":1,\"total_seconds\":60,\"total_plays\":1}")
            default: return (200, "{}")
            }
        }
        let defaults = UserDefaults(suiteName: "gufy-endings-\(UUID().uuidString)")!
        defaults.set("sam", forKey: GufyAccountModel.usernameKey)
        let folder = FileManager.default.temporaryDirectory
        let listens = folder.appendingPathComponent("endings-listens-\(UUID().uuidString).json")
        let moves = folder.appendingPathComponent("endings-moves-\(UUID().uuidString).json")
        defer {
            try? FileManager.default.removeItem(at: listens)
            try? FileManager.default.removeItem(at: moves)
        }
        let model = GufyAccountModel(isFake: false, defaults: defaults, tokens: MemoryTokenStore(token: "r1"),
                                     session: StubURLProtocol.session(), queueFile: listens, transitionsFile: moves)
        model.homeText = "http://192.168.1.10:6612"
        XCTAssertNil(model.saveAddresses())
        model.recordListen(title: "T", artist: "A", album: nil, seconds: 60, playedAt: Date(),
                           ended: .skipped, endPosition: 61.5)
        XCTAssertEqual(model.listensWaiting, 1)

        await model.sendQueued()
        let first = StubURLProtocol.requests.filter { $0.url?.path == "/api/stats/listen" }
        XCTAssertEqual(first.count, 2, "one refused, one resent")
        XCTAssertTrue(hasEnded(first[0]))
        XCTAssertFalse(hasEnded(first[1]))
        XCTAssertEqual(model.listensWaiting, 0, "the listen was sent, not dropped")

        // The next listen is sent without the endings at once.
        model.recordListen(title: "T2", artist: "A", album: nil, seconds: 60, playedAt: Date(),
                           ended: .finished, endPosition: 200)
        await model.sendQueued()
        let all = StubURLProtocol.requests.filter { $0.url?.path == "/api/stats/listen" }
        XCTAssertEqual(all.count, 3)
        XCTAssertFalse(hasEnded(all[2]))
        XCTAssertEqual(model.listensWaiting, 0)
    }
}
