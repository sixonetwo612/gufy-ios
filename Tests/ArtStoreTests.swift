import XCTest
import CryptoKit
@testable import GufyPlayer

@MainActor
final class ArtStoreTests: XCTestCase {
    private var root: URL!
    private var defaults: UserDefaults!
    private var network = NetworkState(isOnline: true, isExpensive: false, isConstrained: false, onWiFi: true)

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("art-store-\(UUID().uuidString)")
        defaults = UserDefaults(suiteName: "art-store-tests-\(UUID().uuidString)")!
        network = NetworkState(isOnline: true, isExpensive: false, isConstrained: false, onWiFi: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: helpers

    private func sha(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func makeClient() -> GufyServerClient {
        let d = UserDefaults(suiteName: "art-client-\(UUID().uuidString)")!
        let addresses = GufyAddressStore(defaults: d)
        addresses.home = "http://192.168.1.10:6612"
        addresses.away = ""
        let session = StubURLProtocol.session()
        let picker = GufyAddressPicker(store: addresses, session: session, log: { _ in })
        return GufyServerClient(picker: picker, session: session, tokens: MemoryTokenStore(token: "r1"),
                                now: { Date(timeIntervalSince1970: 1_800_000_000) }, log: { _ in })
    }

    private func makeStore(signedIn: Bool = true, limit: Int64 = ArtSettings.cacheLimitBytes, fake: Bool = false) -> ArtStore {
        ArtStore(client: makeClient(), isSignedIn: { signedIn }, network: { [unowned self] in self.network },
                 supportFolder: root.appendingPathComponent("support"),
                 cacheFolder: root.appendingPathComponent("cache"),
                 defaults: defaults, cacheLimit: limit, fake: fake)
    }

    // Answers the token refresh, then hands everything else to `answer`.
    private func stub(headers: [String: String] = [:], _ answer: @escaping (URLRequest) -> (Int, String)) {
        StubURLProtocol.reset(headers: headers) { request in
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
        StubURLProtocol.requests.filter { $0.url?.path != "/api/auth/refresh" }
    }

    // The keys hold a control character, so the JSON is built with JSONSerialization (it escapes it).
    private func manifestJSON(version: Int = 1, album: String = "Abbey Road", blob: String? = nil) -> String {
        var entry: [String: Any] = [
            "artist": "The Beatles", "album": album,
            "keys": [ArtKey.key(album: album, artist: "The Beatles")],
            "base": ArtKey.base(album: album, artist: "The Beatles"),
        ]
        if let blob { entry["covers"] = [["sha256": blob, "type": "png", "w": 100, "h": 100] as [String: Any]] }
        let root: [String: Any] = ["version": version, "albums": [entry]]
        let data = try! JSONSerialization.data(withJSONObject: root)
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: the manifest

    func testFirstAnswerSavesAndPublishes() async throws {
        stub(headers: ["ETag": "\"v1\""]) { _ in (200, self.manifestJSON()) }
        let store = makeStore()
        await store.refresh()
        XCTAssertEqual(store.manifest?.albums.count, 1)
        XCTAssertNotNil(store.album(album: "Abbey Road", artist: "The Beatles"))
        let saved = root.appendingPathComponent("support/manifest.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: saved.path))
    }

    func testSecondRefreshSendsEtagAnd304KeepsTheManifest() async throws {
        stub(headers: ["ETag": "\"v1\""]) { _ in (200, self.manifestJSON()) }
        let store = makeStore()
        await store.refresh()
        stub { _ in (304, "") }
        await store.refresh()
        XCTAssertEqual(calls().first?.value(forHTTPHeaderField: "If-None-Match"), "\"v1\"")
        XCTAssertEqual(store.manifest?.albums.count, 1)
    }

    func test404ClearsTheManifestAndTheSavedFile() async throws {
        stub { _ in (200, self.manifestJSON()) }
        let store = makeStore()
        await store.refresh()
        stub { _ in (404, "") }
        await store.refresh()
        XCTAssertNil(store.manifest)
        let saved = root.appendingPathComponent("support/manifest.json")
        XCTAssertFalse(FileManager.default.fileExists(atPath: saved.path))
    }

    func testBadJsonKeepsTheOldManifest() async throws {
        stub { _ in (200, self.manifestJSON()) }
        let store = makeStore()
        await store.refresh()
        stub { _ in (200, "this is not json") }
        await store.refresh()
        XCTAssertEqual(store.manifest?.albums.count, 1)
    }

    func testVersion2KeepsTheOldManifest() async throws {
        stub { _ in (200, self.manifestJSON()) }
        let store = makeStore()
        await store.refresh()
        stub { _ in (200, self.manifestJSON(version: 2, album: "Revolver")) }
        await store.refresh()
        XCTAssertEqual(store.manifest?.albums.first?.album, "Abbey Road")
    }

    func testServerErrorKeepsTheOldManifest() async throws {
        stub { _ in (200, self.manifestJSON()) }
        let store = makeStore()
        await store.refresh()
        stub { _ in (-1, "") }
        await store.refresh()
        XCTAssertEqual(store.manifest?.albums.count, 1)
    }

    func testSavedManifestLoadsInANewStore() async throws {
        stub(headers: ["ETag": "\"v1\""]) { _ in (200, self.manifestJSON()) }
        await makeStore().refresh()
        let second = makeStore()
        await second.loaded()
        XCTAssertEqual(second.manifest?.albums.first?.album, "Abbey Road")
        // The saved ETag is sent too.
        stub { _ in (304, "") }
        await second.refresh()
        XCTAssertEqual(calls().first?.value(forHTTPHeaderField: "If-None-Match"), "\"v1\"")
    }

    func testNotSignedInMakesNoRequest() async throws {
        stub { _ in (200, self.manifestJSON()) }
        let store = makeStore(signedIn: false)
        await store.refresh()
        XCTAssertNil(store.manifest)
        XCTAssertTrue(StubURLProtocol.requests.isEmpty)
    }

    func testFakeModeNeverTouchesTheNetwork() async throws {
        stub { _ in (200, self.manifestJSON()) }
        let store = makeStore(fake: true)
        await store.refresh()
        let hash = sha("abcd")
        let result = await store.file(sha256: hash, type: .png)
        XCTAssertNil(result)
        XCTAssertTrue(StubURLProtocol.requests.isEmpty)
    }

    func testArtOffGivesNilAndMakesNoRequest() async throws {
        stub { _ in (200, self.manifestJSON()) }
        let store = makeStore()
        await store.refresh()
        defaults.set(false, forKey: ArtSettings.enabledKey)
        XCTAssertNil(store.album(album: "Abbey Road", artist: "The Beatles"))
        XCTAssertFalse(store.videoAllowed)
        let before = StubURLProtocol.requests.count
        let result = await store.file(sha256: sha("abcd"), type: .png)
        XCTAssertNil(result)
        XCTAssertEqual(StubURLProtocol.requests.count, before)
    }

    // MARK: the files

    func testBlobWithTheWrongHashIsRejectedAndNotCached() async throws {
        let name = sha("the real bytes")
        stub { _ in (200, "other bytes") }
        let store = makeStore()
        let result = await store.file(sha256: name, type: .png)
        XCTAssertNil(result)
        XCTAssertNil(store.cachedFile(sha256: name, type: .png))
        let left = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("cache").path)) ?? []
        XCTAssertTrue(left.isEmpty)
    }

    func testGoodBlobIsCachedAndTheSecondCallMakesNoRequest() async throws {
        let name = sha("picture bytes")
        stub { _ in (200, "picture bytes") }
        let store = makeStore()
        XCTAssertNil(store.cachedFile(sha256: name, type: .png))
        let first = await store.file(sha256: name, type: .png)
        XCTAssertNotNil(first)
        XCTAssertEqual(first, store.cachedFile(sha256: name, type: .png))
        let requests = calls().count
        XCTAssertEqual(requests, 1)
        let second = await store.file(sha256: name, type: .png)
        XCTAssertEqual(second, first)
        XCTAssertEqual(calls().count, requests)
    }

    func testEvictionRemovesTheOldestUsedFirstAndKeepsTheNewFile() throws {
        let folder = root.appendingPathComponent("evict")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let names = ["a.png", "b.png", "c.png", "d.png"]
        for (i, name) in names.enumerated() {
            let url = folder.appendingPathComponent(name)
            try Data(repeating: 1, count: 10).write(to: url)
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSince1970: 1_000 + Double(i))], ofItemAtPath: url.path)
        }
        // 40 bytes, limit 25: the two oldest go.
        ArtStore.evict(folder: folder, limit: 25, keeping: "d.png")
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        XCTAssertEqual(left, ["c.png", "d.png"])
        // Even over the limit, the kept file stays.
        ArtStore.evict(folder: folder, limit: 1, keeping: "d.png")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["d.png"])
    }

    func testDownloadsStayUnderTheLimit() async throws {
        // Each blob is 8 bytes, the limit holds two. The blob names are the hashes, so map hash -> body.
        let bodies = ["aaaaaaaa", "bbbbbbbb", "cccccccc"]
        let byHash = Dictionary(uniqueKeysWithValues: bodies.map { (sha($0), $0) })
        stub { request in (200, byHash[request.url?.lastPathComponent ?? ""] ?? "") }
        let store = makeStore(limit: 16)
        var urls: [URL] = []
        for body in bodies {
            let url = await store.file(sha256: sha(body), type: .png)
            urls.append(try XCTUnwrap(url))
            // Make sure the next file looks newer.
            try await Task.sleep(nanoseconds: 1_100_000_000)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: urls[0].path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: urls[1].path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: urls[2].path))
    }

    func testClearAllRemovesEverything() async throws {
        let name = sha("picture bytes")
        stub { _ in (200, "picture bytes") }
        let store = makeStore()
        await store.refresh()
        _ = await store.file(sha256: name, type: .png)
        await store.clearAll()
        XCTAssertNil(store.manifest)
        XCTAssertNil(store.cachedFile(sha256: name, type: .png))
    }

    func testInstallFixtureSetsTheManifestAndCopiesTheFiles() async throws {
        let name = sha("fixture")
        let source = root.appendingPathComponent("source.png")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("fixture".utf8).write(to: source)
        let manifest = try JSONDecoder().decode(ArtManifest.self, from: Data(manifestJSON(blob: name).utf8))
        let store = makeStore(fake: true)
        store.installFixture(manifest: manifest, files: [name: source])
        XCTAssertNotNil(store.album(album: "Abbey Road", artist: "The Beatles"))
        XCTAssertNotNil(store.cachedFile(sha256: name, type: .png))
    }

    // MARK: the network rule

    func testNetworkRule() {
        func ok(_ kind: ArtAsset.Kind, online: Bool = true, wifi: Bool, expensive: Bool = false,
                constrained: Bool = false, cellular: Bool = false, art: Bool = true) -> Bool {
            ArtStore.mayDownload(
                kind: kind,
                network: NetworkState(isOnline: online, isExpensive: expensive, isConstrained: constrained, onWiFi: wifi),
                cellularSetting: cellular, artEnabled: art)
        }
        // Stills on cellular: yes.
        XCTAssertTrue(ok(.png, wifi: false, expensive: true))
        XCTAssertTrue(ok(.jpg, wifi: false, expensive: true))
        // mp4 on cellular: no, unless the setting is on.
        XCTAssertFalse(ok(.mp4, wifi: false, expensive: true))
        XCTAssertTrue(ok(.mp4, wifi: false, expensive: true, cellular: true))
        // mp4 on Wi-Fi: yes; on a hotspot or Low Data Mode Wi-Fi: no.
        XCTAssertTrue(ok(.mp4, wifi: true))
        XCTAssertFalse(ok(.mp4, wifi: true, expensive: true))
        XCTAssertFalse(ok(.mp4, wifi: true, constrained: true))
        // Offline: nothing. Art off: nothing.
        XCTAssertFalse(ok(.png, online: false, wifi: false))
        XCTAssertFalse(ok(.mp4, online: false, wifi: true, cellular: true))
        XCTAssertFalse(ok(.png, wifi: true, art: false))
    }
}
