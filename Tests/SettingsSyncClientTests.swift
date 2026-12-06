import XCTest
@testable import GufyPlayer

// The settings-backup calls of the Gufy client (GET / PUT /api/sync/phone) and the model's fake store.
final class SettingsSyncClientTests: XCTestCase {
    private let home = "http://192.168.1.10:6612"

    // A stub that can also send headers (the shared one cannot), and keeps each request's body.
    final class HeaderStub: URLProtocol {
        struct Answer { var status: Int; var body: Data; var headers: [String: String] }
        static var handler: ((URLRequest) -> Answer)?
        static var seen: [(request: URLRequest, body: Data)] = []

        static func session() -> URLSession {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [HeaderStub.self]
            return URLSession(configuration: config)
        }

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            var data = request.httpBody ?? Data()
            if let stream = request.httpBodyStream {
                stream.open()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let read = stream.read(&buffer, maxLength: buffer.count)
                    if read <= 0 { break }
                    data.append(buffer, count: read)
                }
                stream.close()
            }
            HeaderStub.seen.append((request, data))
            let answer = HeaderStub.handler?(request) ?? Answer(status: 404, body: Data(), headers: [:])
            let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: "HTTP/1.1",
                                           headerFields: answer.headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: answer.body)
            client?.urlProtocolDidFinishLoading(self)
        }

        override func stopLoading() {}
    }

    private func makeClient() -> GufyServerClient {
        let defaults = UserDefaults(suiteName: "gufy-sync-tests-\(UUID().uuidString)")!
        let store = GufyAddressStore(defaults: defaults)
        store.home = home
        store.away = ""
        let session = HeaderStub.session()
        let picker = GufyAddressPicker(store: store, session: session, log: { _ in })
        return GufyServerClient(picker: picker, session: session, tokens: MemoryTokenStore(token: "r1"),
                                now: { Date(timeIntervalSince1970: 1_800_000_000) }, log: { _ in })
    }

    private let refreshJSON = """
    {"access_token":"tok","token_type":"Bearer","expires_in":900,"refresh_token":"r2",
     "user":{"id":"7b1d2f3a-0000-4000-8000-000000000001","username":"sam"}}
    """

    private func stub(status: Int, body: String = "", headers: [String: String] = [:]) {
        HeaderStub.seen = []
        HeaderStub.handler = { request in
            if request.url?.path == "/api/auth/refresh" {
                return .init(status: 200, body: Data(self.refreshJSON.utf8), headers: [:])
            }
            return .init(status: status, body: Data(body.utf8), headers: headers)
        }
    }

    private var syncCalls: [(request: URLRequest, body: Data)] {
        return HeaderStub.seen.filter { $0.request.url?.path.hasPrefix("/api/sync") == true }
    }

    func testReadReturnsBodyAndVersion() async throws {
        stub(status: 200, body: "{\"x\":1}", headers: ["x-gufy-version": "7"])
        let found = try await makeClient().syncRead(kind: "phone")
        XCTAssertEqual(found?.version, 7)
        XCTAssertEqual(found?.body, Data("{\"x\":1}".utf8))
        let call = try XCTUnwrap(syncCalls.first)
        XCTAssertEqual(call.request.httpMethod, "GET")
        XCTAssertEqual(call.request.url?.path, "/api/sync/phone")
        XCTAssertEqual(call.request.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
    }

    func testReadNotFoundIsNil() async throws {
        stub(status: 404)
        let found = try await makeClient().syncRead(kind: "phone")
        XCTAssertNil(found)
    }

    func testReadOtherFailureThrows() async {
        stub(status: 500)
        do {
            _ = try await makeClient().syncRead(kind: "phone")
            XCTFail("should throw")
        } catch {
            XCTAssertEqual(error as? GufyError, .server(500))
        }
    }

    func testWriteSavedSendsBaseAndBody() async throws {
        stub(status: 200, body: "{\"version\": 8}")
        let result = try await makeClient().syncWrite(kind: "phone", base: 7, body: Data("hello".utf8))
        XCTAssertEqual(result, .saved(version: 8))
        let call = try XCTUnwrap(syncCalls.first)
        XCTAssertEqual(call.request.httpMethod, "PUT")
        XCTAssertEqual(call.request.url?.path, "/api/sync/phone")
        XCTAssertEqual(call.request.url?.query, "base=7")
        XCTAssertEqual(call.body, Data("hello".utf8))
    }

    func testWriteConflictAndTooOld() async throws {
        stub(status: 409)
        let conflict = try await makeClient().syncWrite(kind: "phone", base: 1, body: Data())
        XCTAssertEqual(conflict, .conflict)
        stub(status: 404)
        let old = try await makeClient().syncWrite(kind: "phone", base: 0, body: Data())
        XCTAssertEqual(old, .serverTooOld)
    }

    func testWriteRateLimitedThrows() async {
        stub(status: 429)
        do {
            _ = try await makeClient().syncWrite(kind: "phone", base: 0, body: Data())
            XCTFail("should throw")
        } catch {
            XCTAssertEqual(error as? GufyError, .tooManyTries)
        }
    }

    // The fake store behaves like the server: base must match the version.
    func testFakeStoreVersions() async throws {
        let store = FakeSettingsStore()
        let none = try await store.read()
        XCTAssertNil(none)
        let wrong = try await store.write(base: 3, body: Data("a".utf8))
        XCTAssertEqual(wrong, .conflict)
        let first = try await store.write(base: 0, body: Data("a".utf8))
        XCTAssertEqual(first, .saved(version: 1))
        let second = try await store.write(base: 1, body: Data("b".utf8))
        XCTAssertEqual(second, .saved(version: 2))
        let read = try await store.read()
        XCTAssertEqual(read?.version, 2)
        XCTAssertEqual(read?.body, Data("b".utf8))
    }

    // The model: a backup writes, an unchanged second one does nothing, a restore brings a value back.
    @MainActor
    func testModelBackUpAndRestore() async throws {
        let defaults = UserDefaults(suiteName: "gufy-backup-model-\(UUID().uuidString)")!
        defaults.set(true, forKey: "look.flat")
        let fake = FakeSettingsStore()
        let model = SettingsBackupModel(client: nil, isSignedIn: { true }, isFake: false, store: fake, defaults: defaults)
        model.backUpNow()
        try await waitUntil { model.lastBackupAt != nil }
        XCTAssertEqual(defaults.integer(forKey: SettingsBackupModel.versionKey), 1)
        let stored = try await fake.read()
        let snapshot = try XCTUnwrap(SettingsBackup.decode(try XCTUnwrap(stored).body))
        XCTAssertEqual(snapshot.values["look.flat"], .bool(true))
        XCTAssertNil(snapshot.values["backup.version"], "the backup's own state is never carried")

        defaults.set(false, forKey: "look.flat")
        model.restore()
        try await waitUntil { model.message?.hasPrefix("Restored") == true }
        XCTAssertEqual(defaults.bool(forKey: "look.flat"), true)
        XCTAssertEqual(model.message, "Restored 1 settings. Some take effect after reopening the app.")
    }

    // A new phone (never backed up or restored) must not let an automatic backup wipe the backup on the server.
    @MainActor
    func testAutomaticBackupKeepsAnotherPhonesBackup() async throws {
        let fake = FakeSettingsStore()
        _ = try await fake.write(base: 0, body: Data("old phone".utf8))
        let defaults = UserDefaults(suiteName: "gufy-backup-model-\(UUID().uuidString)")!
        defaults.set(true, forKey: "look.flat")
        let model = SettingsBackupModel(client: nil, isSignedIn: { true }, isFake: false, store: fake, defaults: defaults)
        model.backUpIfChanged()
        try await waitUntil { model.message?.contains("another phone") == true }
        let kept = try await fake.read()
        XCTAssertEqual(kept?.version, 1)
        XCTAssertEqual(kept?.body, Data("old phone".utf8))
        XCTAssertEqual(defaults.integer(forKey: SettingsBackupModel.versionKey), 0)

        model.backUpNow()   // the button replaces it
        try await waitUntil { model.lastBackupAt != nil }
        let replaced = try await fake.read()
        XCTAssertEqual(replaced?.version, 2)
    }

    @MainActor
    func testModelSignedOutDoesNothing() async throws {
        let defaults = UserDefaults(suiteName: "gufy-backup-model-\(UUID().uuidString)")!
        let fake = FakeSettingsStore()
        let model = SettingsBackupModel(client: nil, isSignedIn: { false }, isFake: false, store: fake, defaults: defaults)
        XCTAssertFalse(model.canUse)
        model.backUpNow()
        try await Task.sleep(nanoseconds: 200_000_000)
        let stored = try await fake.read()
        XCTAssertNil(stored)
    }

    @MainActor
    private func waitUntil(_ done: @MainActor () -> Bool) async throws {
        for _ in 0..<100 {
            if done() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("timed out")
    }
}
