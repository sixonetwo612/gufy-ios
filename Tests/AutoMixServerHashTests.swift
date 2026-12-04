import XCTest
@testable import GufyPlayer

// Counts how often the server is asked, and answers as told.
private final class FakeServer: @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [String] = []
    var answer: ServerHashAnswer
    var delayNs: UInt64 = 0
    init(_ answer: ServerHashAnswer) { self.answer = answer }
    var askCount: Int { lock.lock(); defer { lock.unlock() }; return asked.count }

    private func record(_ path: String) -> ServerHashAnswer {
        lock.lock()
        defer { lock.unlock() }
        asked.append(path)
        return answer
    }

    func lookup(path: String? = "/music/a.flac") -> ServerHashLookup {
        return ServerHashLookup(
            path: { path },
            ask: { [self] p in
                let reply = record(p)
                if delayNs > 0 { try? await Task.sleep(nanoseconds: delayNs) }
                return reply
            })
    }
}

final class AutoMixServerHashTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("hb-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func book() -> HashBook { HashBook(file: folder.appendingPathComponent("book.json")) }

    private func realFile(_ text: String) throws -> URL {
        let url = folder.appendingPathComponent(UUID().uuidString)
        try Data(text.utf8).write(to: url)
        return url
    }

    // MARK: decoding

    func testFeaturesAnswerDecodesHashesAndIgnoresTheRest() throws {
        let text = #"{"songs":[{"file":"/m/a.flac","sound":{"hash":"h1","bpm":120.5,"features":[1,2]}},{"file":"/m/b.flac","sound":{}},{"file":"/m/c.flac"}]}"#
        let answer = try JSONDecoder().decode(FeaturesAnswer.self, from: Data(text.utf8))
        XCTAssertEqual(answer.songs.count, 3)
        XCTAssertEqual(answer.songs[0], FeatureHash(file: "/m/a.flac", hash: "h1"))
        XCTAssertEqual(answer.songs[1].hash, "")
        XCTAssertEqual(answer.songs[2].hash, "")
    }

    func testEmptyAnswerDecodes() throws {
        let answer = try JSONDecoder().decode(FeaturesAnswer.self, from: Data(#"{"songs":[]}"#.utf8))
        XCTAssertTrue(answer.songs.isEmpty)
    }

    func testTrackReadsTheFilePathAndOldCachesStillLoad() throws {
        let item = try JSONSerialization.jsonObject(with: Data(
            #"{"ratingKey":"1","title":"A","Media":[{"Part":[{"key":"/k","file":"/m/a.flac"}]}]}"#.utf8))
        let track = try XCTUnwrap(PlexParse.track(item))
        XCTAssertEqual(track.file, "/m/a.flac")
        // A saved library from before the field existed has no "file" key.
        var saved = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(track)) as? [String: Any])
        saved.removeValue(forKey: "file")
        let old = try JSONDecoder().decode(Track.self, from: JSONSerialization.data(withJSONObject: saved))
        XCTAssertNil(old.file)
        XCTAssertEqual(old.key, "1")
    }

    func testFilePathFromMetadataPage() throws {
        let page = try JSONSerialization.jsonObject(with: Data(
            #"{"MediaContainer":{"Metadata":[{"ratingKey":"1","Media":[{"Part":[{"key":"/k","file":"/m/a.flac"}]}]}]}}"#.utf8))
        XCTAssertEqual(PlexParse.filePath(fromMetadata: page), "/m/a.flac")
        let none = try JSONSerialization.jsonObject(with: Data(#"{"MediaContainer":{"Metadata":[{"ratingKey":"1"}]}}"#.utf8))
        XCTAssertNil(PlexParse.filePath(fromMetadata: none))
    }

    // MARK: lookup order

    func testRememberedHashWinsAndNothingIsAsked() async {
        let hashes = book()
        hashes.remember("saved", for: "s")
        let server = FakeServer(.found("server"))
        let got = await hashes.hash(identity: "s", file: URL(fileURLWithPath: "/nope"), isOriginal: false, server: server.lookup())
        XCTAssertEqual(got, "saved")
        XCTAssertEqual(server.askCount, 0)
    }

    func testOriginalFileIsHashedLocallyBeforeAskingTheServer() async throws {
        let hashes = book()
        let file = try realFile("some audio bytes")
        let server = FakeServer(.found("server"))
        let got = await hashes.hash(identity: "o", file: file, isOriginal: true, server: server.lookup())
        XCTAssertEqual(got, try ContentHash.ofFile(at: file))
        XCTAssertEqual(server.askCount, 0)
    }

    func testTranscodeIsNeverHashedAndTheServerAnswerIsRemembered() async throws {
        let hashes = book()
        let file = try realFile("a transcode")
        let server = FakeServer(.found("server-hash"))
        let first = await hashes.hash(identity: "t", file: file, isOriginal: false, server: server.lookup())
        XCTAssertEqual(first, "server-hash")
        XCTAssertEqual(hashes.known(for: "t"), "server-hash")
        // The second time it is remembered, so the server is not asked again.
        let second = await hashes.hash(identity: "t", file: file, isOriginal: false, server: server.lookup())
        XCTAssertEqual(second, "server-hash")
        XCTAssertEqual(server.askCount, 1)
    }

    func testNoServerGivesNilForATranscode() async throws {
        let got = await book().hash(identity: "x", file: try realFile("t"), isOriginal: false)
        XCTAssertNil(got)
    }

    func testUnknownSongGivesNilAndIsNotAskedAgain() async throws {
        let hashes = book()
        let server = FakeServer(.unknown)
        let file = try realFile("t")
        let a = await hashes.hash(identity: "u", file: file, isOriginal: false, server: server.lookup())
        let b = await hashes.hash(identity: "u", file: file, isOriginal: false, server: server.lookup())
        XCTAssertNil(a)
        XCTAssertNil(b)
        XCTAssertEqual(server.askCount, 1)
        XCTAssertNil(hashes.known(for: "u"))
    }

    func testFailedAskGivesNilAndIsTriedAgainLater() async throws {
        let hashes = book()
        let server = FakeServer(.failed)
        let file = try realFile("t")
        let a = await hashes.hash(identity: "f", file: file, isOriginal: false, server: server.lookup())
        XCTAssertNil(a)
        server.answer = .found("late")
        let b = await hashes.hash(identity: "f", file: file, isOriginal: false, server: server.lookup())
        XCTAssertEqual(b, "late")
        XCTAssertEqual(server.askCount, 2)
    }

    func testMissingPathMeansNoAsk() async throws {
        let server = FakeServer(.found("x"))
        let got = await book().hash(identity: "p", file: try realFile("t"), isOriginal: false, server: server.lookup(path: nil))
        XCTAssertNil(got)
        XCTAssertEqual(server.askCount, 0)
    }

    func testTwoCallersAtOnceMakeOneAsk() async throws {
        let hashes = book()
        let server = FakeServer(.found("one"))
        server.delayNs = 300_000_000
        let file = try realFile("t")
        async let a = hashes.hash(identity: "c", file: file, isOriginal: false, server: server.lookup())
        async let b = hashes.hash(identity: "c", file: file, isOriginal: false, server: server.lookup())
        let results = await [a, b]
        XCTAssertEqual(results, ["one", "one"])
        XCTAssertEqual(server.askCount, 1)
    }

    // A failed original (unreadable file) falls through to the server.
    func testUnreadableOriginalFallsBackToTheServer() async {
        let server = FakeServer(.found("server"))
        let got = await book().hash(identity: "m", file: folder.appendingPathComponent("missing"), isOriginal: true, server: server.lookup())
        XCTAssertEqual(got, "server")
    }
}

// The client call itself.
final class AutoMixFeaturesClientTests: XCTestCase {
    private func makeClient() -> GufyServerClient {
        let defaults = UserDefaults(suiteName: "gufy-features-tests-\(UUID().uuidString)")!
        let store = GufyAddressStore(defaults: defaults)
        store.home = "http://192.168.1.10:6612"
        store.away = ""
        let session = StubURLProtocol.session()
        let picker = GufyAddressPicker(store: store, session: session, log: { _ in })
        return GufyServerClient(picker: picker, session: session, tokens: MemoryTokenStore(token: "r1"),
                                now: { Date(timeIntervalSince1970: 1_800_000_000) }, log: { _ in })
    }

    private func stub(_ status: Int, _ text: String) {
        StubURLProtocol.reset { request in
            if request.url?.path == "/api/auth/refresh" {
                return (200, #"{"access_token":"tok","token_type":"Bearer","expires_in":900,"refresh_token":"r2","user":{"id":"7b1d2f3a-0000-4000-8000-000000000001","username":"sam"}}"#)
            }
            return (status, text)
        }
    }

    func testFeaturesPostsThePathAndDecodes() async throws {
        stub(200, #"{"songs":[{"file":"/m/a.flac","sound":{"hash":"h1","bpm":100}}]}"#)
        let found = try await makeClient().featureHashes(files: ["/m/a.flac"])
        XCTAssertEqual(found, [FeatureHash(file: "/m/a.flac", hash: "h1")])
        let request = try XCTUnwrap(StubURLProtocol.requests.first { $0.url?.path == "/api/analysis/features" })
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
    }

    func testForbiddenAccountThrowsNotAllowed() async {
        stub(403, "{}")
        do {
            _ = try await makeClient().featureHashes(files: ["/m/a.flac"])
            XCTFail("should throw")
        } catch GufyError.notAllowed {
        } catch {
            XCTFail("wrong error \(error)")
        }
    }
}
