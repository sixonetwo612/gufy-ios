import XCTest
@testable import GufyPlayer

// When the library list is sent to the server and when it is not.
@MainActor
final class LibraryUploaderTests: XCTestCase {
    private let wifi = NetworkState(isOnline: true, isExpensive: false, isConstrained: false, onWiFi: true)

    private func tracks() -> [Track] {
        [Track(key: "1", title: "One", artist: "Ann", album: "Alb", albumKey: "9"),
         Track(key: "2", title: "Two", artist: "Ann", album: "Alb", albumKey: "9")]
    }

    private func makeUploader(network: NetworkState? = nil) -> LibraryUploader {
        let defaults = UserDefaults(suiteName: "gufy-uploader-tests-\(UUID().uuidString)")!
        let state = network ?? wifi
        return LibraryUploader(defaults: defaults, isFake: false, network: { state })
    }

    private func puts() -> [URLRequest] {
        StubURLProtocol.requests.filter { $0.httpMethod == "PUT" }
    }

    func testSendsEveryTrackAsSnakeCaseJson() async throws {
        ServerLyricsClientTests.serve { _ in (200, "{\"songs\":2,\"skipped\":0}") }
        let ok = await makeUploader().uploadIfNeeded(tracks: tracks(), client: ServerLyricsClientTests.makeClient(), scope: "s")
        XCTAssertTrue(ok)
        let put = try XCTUnwrap(puts().first)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: ServerLyricsClientTests.bodyData(put)) as? [String: Any])
        let songs = try XCTUnwrap(json["songs"] as? [[String: Any]])
        XCTAssertEqual(songs.map { $0["key"] as? String }, ["1", "2"])
        XCTAssertEqual(songs.first?["title"] as? String, "One")
    }

    func testSameFingerprintTwiceUploadsOnce() async {
        ServerLyricsClientTests.serve { request in
            request.url?.path == "/api/library/songs/count" ? (200, "{\"songs\":2,\"skipped\":0}") : (200, "{\"songs\":2,\"skipped\":0}")
        }
        let uploader = makeUploader()
        let client = ServerLyricsClientTests.makeClient()
        let first = await uploader.uploadIfNeeded(tracks: tracks(), client: client, scope: "s")
        let second = await uploader.uploadIfNeeded(tracks: tracks(), client: client, scope: "s")
        XCTAssertTrue(first)
        XCTAssertTrue(second)
        XCTAssertEqual(puts().count, 1)
    }

    func testEmptyServerCountUploadsAgainWithTheSameFingerprint() async {
        // The count route answers 0 (the server lost the list), so the second call sends again.
        ServerLyricsClientTests.serve { request in
            request.url?.path == "/api/library/songs/count" ? (200, "{\"songs\":0,\"skipped\":0}") : (200, "{\"songs\":2,\"skipped\":0}")
        }
        let uploader = makeUploader()
        let client = ServerLyricsClientTests.makeClient()
        _ = await uploader.uploadIfNeeded(tracks: tracks(), client: client, scope: "s")
        _ = await uploader.uploadIfNeeded(tracks: tracks(), client: client, scope: "s")
        XCTAssertEqual(puts().count, 2)
    }

    func test404StopsFurtherTries() async {
        ServerLyricsClientTests.serve { _ in (404, "") }
        let uploader = makeUploader()
        let client = ServerLyricsClientTests.makeClient()
        let first = await uploader.uploadIfNeeded(tracks: tracks(), client: client, scope: "s")
        let second = await uploader.uploadIfNeeded(tracks: tracks(), client: client, scope: "s")
        XCTAssertFalse(first)
        XCTAssertFalse(second)
        XCTAssertEqual(puts().count, 1)
    }

    func testRoutineSendWaitsForWiFiButForceDoesNot() async {
        ServerLyricsClientTests.serve { _ in (200, "{\"songs\":2,\"skipped\":0}") }
        let mobile = NetworkState(isOnline: true, isExpensive: true, isConstrained: false, onWiFi: false)
        let uploader = makeUploader(network: mobile)
        let client = ServerLyricsClientTests.makeClient()
        let routine = await uploader.uploadIfNeeded(tracks: tracks(), client: client, scope: "s")
        XCTAssertFalse(routine)
        XCTAssertEqual(puts().count, 0)
        let forced = await uploader.uploadIfNeeded(tracks: tracks(), client: client, scope: "s", force: true)
        XCTAssertTrue(forced)
        XCTAssertEqual(puts().count, 1)
    }

    func testLowDataModeBlocksARoutineSend() async {
        ServerLyricsClientTests.serve { _ in (200, "{\"songs\":2,\"skipped\":0}") }
        let low = NetworkState(isOnline: true, isExpensive: false, isConstrained: true, onWiFi: true)
        let ok = await makeUploader(network: low).uploadIfNeeded(tracks: tracks(), client: ServerLyricsClientTests.makeClient(), scope: "s")
        XCTAssertFalse(ok)
        XCTAssertEqual(puts().count, 0)
    }

    func testFakeRunsNeverUpload() async {
        ServerLyricsClientTests.serve { _ in (200, "{\"songs\":2,\"skipped\":0}") }
        let defaults = UserDefaults(suiteName: "gufy-uploader-tests-\(UUID().uuidString)")!
        let fake = LibraryUploader(defaults: defaults, isFake: true, network: { self.wifi })
        let ok = await fake.uploadIfNeeded(tracks: tracks(), client: ServerLyricsClientTests.makeClient(), scope: "s", force: true)
        XCTAssertFalse(ok)
        XCTAssertEqual(StubURLProtocol.requests.count, 0)
    }

    func testAForcedCallWaitsForTheUploadAlreadyRunning() async throws {
        ServerLyricsClientTests.serve { _ in (200, "{\"songs\":2,\"skipped\":0}") }
        let state = wifi
        let defaults = UserDefaults(suiteName: "gufy-uploader-tests-\(UUID().uuidString)")!
        // The network check takes a moment, so the first upload is still running when the forced call comes.
        let uploader = LibraryUploader(defaults: defaults, isFake: false, network: {
            try? await Task.sleep(nanoseconds: 200_000_000)
            return state
        })
        let client = ServerLyricsClientTests.makeClient()
        let first = Task { await uploader.uploadIfNeeded(tracks: tracks(), client: client, scope: "s") }
        try await Task.sleep(nanoseconds: 50_000_000)
        let forced = await uploader.uploadIfNeeded(tracks: tracks(), client: client, scope: "s", force: true)
        let firstDone = await first.value
        XCTAssertTrue(forced)
        XCTAssertTrue(firstDone)
        XCTAssertEqual(puts().count, 1)
    }

    func testTheFingerprintIsKeptPerAccount() async {
        ServerLyricsClientTests.serve { request in
            request.url?.path == "/api/library/songs/count" ? (200, "{\"songs\":2,\"skipped\":0}") : (200, "{\"songs\":2,\"skipped\":0}")
        }
        let uploader = makeUploader()
        let client = ServerLyricsClientTests.makeClient()
        _ = await uploader.uploadIfNeeded(tracks: tracks(), client: client, scope: "home|ann")
        _ = await uploader.uploadIfNeeded(tracks: tracks(), client: client, scope: "home|bob")
        XCTAssertEqual(puts().count, 2)     // another account sends its own copy
    }
}
