import XCTest
@testable import GufyPlayer

// Batch 5: the traits cache on disk, the 7-day rule, fake mode, and fetching from the server (stubbed).
@MainActor
final class TraitsStoreTests: XCTestCase {
    private let home = "http://192.168.1.10:6612"
    private let wifi = NetworkState(isOnline: true, isExpensive: false, isConstrained: false, onWiFi: true)

    private func tempFile() -> URL {
        return FileManager.default.temporaryDirectory.appendingPathComponent("traits-\(UUID().uuidString).json")
    }

    private func track(_ n: Int) -> Track {
        return Track(key: "k\(n)", title: "T\(n)", part: "/library/parts/\(n)/file.flac", file: "/music/\(n).flac")
    }

    private let sample = SongTraits(bpm: 124, key: 9, level: 0.2, low: 0.5, mid: 0.3, high: 0.2, zcr: 0.05, lufs: -10)

    // MARK: cache

    func testCacheRoundTrip() {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let when = Date(timeIntervalSince1970: 1_800_000_000)
        let cache = TraitsCache(traits: ["a": sample], asked: ["a": when, "b": when])
        cache.write(to: file)
        XCTAssertEqual(TraitsCache.read(file), cache)
    }

    func testMissingOrBrokenCacheIsEmpty() throws {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertEqual(TraitsCache.read(file), TraitsCache())
        try Data("not json".utf8).write(to: file)
        XCTAssertEqual(TraitsCache.read(file), TraitsCache())
    }

    func testSevenDayRule() {
        let asked = Date(timeIntervalSince1970: 1_800_000_000)
        let cache = TraitsCache(traits: ["known": sample], asked: ["known": asked, "unknown": asked])
        XCTAssertTrue(cache.isDue("never-asked", now: asked))
        XCTAssertFalse(cache.isDue("unknown", now: asked.addingTimeInterval(6 * 86_400 + 3_600)))
        XCTAssertTrue(cache.isDue("unknown", now: asked.addingTimeInterval(7 * 86_400)))
        XCTAssertFalse(cache.isDue("known", now: asked.addingTimeInterval(30 * 86_400)))   // known songs are never asked again
    }

    func testWifiRule() {
        XCTAssertTrue(TraitsStore.mayFetch(wifi))
        XCTAssertFalse(TraitsStore.mayFetch(NetworkState(isOnline: true, isExpensive: true, isConstrained: false, onWiFi: false)))
        XCTAssertFalse(TraitsStore.mayFetch(NetworkState(isOnline: true, isExpensive: true, isConstrained: false, onWiFi: true)))
        XCTAssertFalse(TraitsStore.mayFetch(NetworkState(isOnline: true, isExpensive: false, isConstrained: true, onWiFi: true)))
        XCTAssertFalse(TraitsStore.mayFetch(NetworkState(isOnline: false, isExpensive: false, isConstrained: false, onWiFi: true)))
    }

    // MARK: fake mode

    func testFakeModeGivesFakeTraitsAndNeverAsks() async {
        let store = TraitsStore(fake: true)
        let song = track(1)
        XCTAssertEqual(store.traits(for: song), SongTraits.fake(id: "k1"))
        await store.refresh(tracks: [song])
        XCTAssertEqual(store.known, 0)
        XCTAssertEqual(store.snapshot.traits(for: song), SongTraits.fake(id: "k1"))
    }

    // MARK: decoding

    func testAnswerDecodingKeepsReadableSongsOnly() throws {
        let json = """
        {"songs":[
         {"file":"/music/a.flac","sound":{"hash":"h1","bpm":124.5,"features":{"level":0.2,"low":0.5,"mid":0.3,"high":0.2,"zcr":0.05,"key":21,"lufs":-9.5,"peak":0.98}}},
         {"file":"/music/b.flac","sound":{"hash":"h2","bpm":null,"features":null}},
         {"file":"/music/c.flac","sound":{"hash":"h3","features":{"level":0,"low":0,"mid":0,"high":0,"zcr":0}}},
         {"file":"/music/d.flac"}
        ]}
        """
        let answer = try JSONDecoder().decode(FeatureTraitsAnswer.self, from: Data(json.utf8))
        XCTAssertEqual(answer.songs.count, 4)
        let first = try XCTUnwrap(answer.songs[0].traits)
        XCTAssertEqual(first.bpm, 124.5)
        XCTAssertEqual(first.key, 21)
        XCTAssertEqual(first.lufs, -9.5)
        XCTAssertNil(answer.songs[1].traits)
        XCTAssertNil(answer.songs[2].traits)       // level 0 = unreadable
        XCTAssertNil(answer.songs[3].traits)
    }

    // MARK: fetching

    private func makeClient() -> GufyServerClient {
        let defaults = UserDefaults(suiteName: "gufy-traits-tests-\(UUID().uuidString)")!
        let store = GufyAddressStore(defaults: defaults)
        store.home = home
        store.away = ""
        let session = StubURLProtocol.session()
        let picker = GufyAddressPicker(store: store, session: session, log: { _ in })
        return GufyServerClient(picker: picker, session: session, tokens: MemoryTokenStore(token: "r1"),
                                now: { Date(timeIntervalSince1970: 1_800_000_000) }, log: { _ in })
    }

    private let refreshJSON = """
    {"access_token":"tok","token_type":"Bearer","expires_in":900,"refresh_token":"r2",
     "user":{"id":"7b1d2f3a-0000-4000-8000-000000000001","username":"sam"}}
    """

    // Answers the refresh, and every features call with the traits of the files named in `analysed`.
    private func stub(analysed: Set<String>, status: Int = 200) {
        let refresh = refreshJSON
        StubURLProtocol.reset { request in
            if request.url?.path == "/api/auth/refresh" { return (200, refresh) }
            if status != 200 { return (status, #"{"message":"no"}"#) }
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
            let object = try? JSONSerialization.jsonObject(with: data ?? Data()) as? [String: Any]
            let files = (object?["files"] as? [String]) ?? []
            let songs = files.filter { analysed.contains($0) }.map {
                #"{"file":"\#($0)","sound":{"hash":"h","bpm":120,"features":{"level":0.2,"low":0.5,"mid":0.3,"high":0.2,"zcr":0.05,"key":9,"lufs":-10}}}"#
            }
            return (200, #"{"songs":[\#(songs.joined(separator: ","))]}"#)
        }
    }

    private func featureCalls() -> [URLRequest] {
        return StubURLProtocol.requests.filter { $0.url?.path == "/api/analysis/features" }
    }

    private func makeStore(file: URL, signedIn: Bool = true, network: NetworkState? = nil,
                           now: @escaping () -> Date = { Date(timeIntervalSince1970: 1_800_000_000) }) -> TraitsStore {
        let store = TraitsStore(fake: false, cacheFile: file, now: now)
        let state = network ?? wifi
        store.configure(client: makeClient(), isSignedIn: { signedIn }, network: { state })
        return store
    }

    func testRefreshFetchesKeepsAndSavesTraits() async {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file) }
        stub(analysed: ["/music/1.flac", "/music/2.flac"])
        let store = makeStore(file: file)
        let songs = [track(1), track(2), track(3)]
        await store.refresh(tracks: songs)
        XCTAssertEqual(featureCalls().count, 1)
        XCTAssertNotNil(store.traits(for: songs[0]))
        XCTAssertNotNil(store.traits(for: songs[1]))
        XCTAssertNil(store.traits(for: songs[2]))          // the server had not analysed it
        XCTAssertEqual(store.known, 2)
        // Saved: a new store reads it back and asks for nothing.
        let again = makeStore(file: file)
        await again.refresh(tracks: songs)
        XCTAssertEqual(again.known, 2)
        XCTAssertEqual(featureCalls().count, 1)
    }

    func testUnanalysedSongIsAskedAgainOnlyAfterSevenDays() async {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file) }
        stub(analysed: [])
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let store = makeStore(file: file, now: { clock })
        let songs = [track(1)]
        await store.refresh(tracks: songs)
        XCTAssertEqual(featureCalls().count, 1)
        clock = clock.addingTimeInterval(6 * 86_400)
        await store.refresh(tracks: songs)
        XCTAssertEqual(featureCalls().count, 1)
        clock = clock.addingTimeInterval(2 * 86_400)
        await store.refresh(tracks: songs)
        XCTAssertEqual(featureCalls().count, 2)
    }

    func testNothingIsAskedOffWifiOrSignedOut() async {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file) }
        stub(analysed: ["/music/1.flac"])
        let mobile = NetworkState(isOnline: true, isExpensive: true, isConstrained: false, onWiFi: false)
        await makeStore(file: file, network: mobile).refresh(tracks: [track(1)])
        await makeStore(file: file, signedIn: false).refresh(tracks: [track(1)])
        XCTAssertEqual(featureCalls().count, 0)
    }

    func testSongsAreSentInBurstsOf500() async {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file) }
        stub(analysed: [])
        let store = makeStore(file: file)
        await store.refresh(tracks: (1...1_200).map { track($0) })
        XCTAssertEqual(featureCalls().count, 3)
    }

    func testA403StopsUntilTheNextSignIn() async {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file) }
        stub(analysed: [], status: 403)
        let store = makeStore(file: file)
        await store.refresh(tracks: [track(1)])
        await store.refresh(tracks: [track(2)])
        XCTAssertEqual(featureCalls().count, 1)            // the second refresh did not even ask
    }

    func testSongsWithoutAFilePathAreNotAsked() async {
        let file = tempFile()
        defer { try? FileManager.default.removeItem(at: file) }
        stub(analysed: [])
        let store = makeStore(file: file)
        let old = Track(key: "k9", title: "Old", part: "/library/parts/9/file.flac")     // saved by an older app version
        await store.refresh(tracks: [old])
        XCTAssertEqual(featureCalls().count, 0)
    }
}
