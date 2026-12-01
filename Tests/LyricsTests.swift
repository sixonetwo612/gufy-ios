import XCTest
@testable import GufyPlayer

// Lyrics storage, the LRCLIB address and the order the loader looks in. No real network:
// Plex is a stub and LRCLIB goes through StubURLProtocol.
final class LyricsTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lyrics-test-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func sampleTrack() throws -> Track {
        return try XCTUnwrap(PlexParse.track(try PlexParse.object(from: Data(Fixtures.track.utf8))))
    }

    private let server = PlexServer(name: "Home", uri: "https://music.example.invalid:32400",
                                    machine: "m", remote: false, token: "fake-token")

    // MARK: LRCLIB address

    func testLRCLibAddress() {
        let url = LRCLibClient.getURL(artist: "Some Artist", title: "Gold Fronts", album: "Second Album", durationSeconds: 184)
        XCTAssertEqual(url?.absoluteString,
                       "https://lrclib.net/api/get?artist_name=Some%20Artist&track_name=Gold%20Fronts&album_name=Second%20Album&duration=184")
    }

    func testLRCLibAddressEscapesSpecialCharacters() {
        let url = LRCLibClient.getURL(artist: "A&B", title: "1+1=2", album: "x", durationSeconds: 60)
        XCTAssertEqual(url?.absoluteString,
                       "https://lrclib.net/api/get?artist_name=A%26B&track_name=1%2B1%3D2&album_name=x&duration=60")
    }

    func testLRCLibAnswerPrefersTimedLyrics() throws {
        let json = #"{"plainLyrics": "words", "syncedLyrics": "[00:01.00]words", "instrumental": false}"#
        let doc = try XCTUnwrap(LRCLibClient.document(from: Data(json.utf8)))
        XCTAssertEqual(doc.kind, .synced)
        XCTAssertEqual(doc.source, "lrclib")
    }

    func testLRCLibAnswerFallsBackToPlainAndHandlesInstrumental() throws {
        let plain = #"{"plainLyrics": "just words", "syncedLyrics": null}"#
        XCTAssertEqual(LRCLibClient.document(from: Data(plain.utf8))?.kind, .plain)
        let instrumental = #"{"plainLyrics": null, "syncedLyrics": null, "instrumental": true}"#
        XCTAssertNil(LRCLibClient.document(from: Data(instrumental.utf8)))
    }

    // MARK: Plex stream parsing

    func testPlexLyricStreamsTimedFirst() throws {
        let json = #"""
        {"MediaContainer": {"Metadata": [{"Media": [{"Part": [{"Stream": [
          {"streamType": 1, "codec": "flac"},
          {"streamType": 4, "format": "txt", "key": "/library/streams/11"},
          {"streamType": 4, "format": "lrc", "key": "/library/streams/12"}
        ]}]}]}]}}
        """#
        let streams = PlexParse.lyricStreams(try PlexParse.object(from: Data(json.utf8)))
        XCTAssertEqual(streams.map(\.key), ["/library/streams/12", "/library/streams/11"])
        XCTAssertEqual(streams.map(\.format), ["lrc", "txt"])
    }

    // MARK: disk cache

    func testSavedLyricsComeBack() throws {
        let store = LyricsStore(folder: folder)
        let doc = LyricsDocument(kind: .synced, text: "[00:01.00]Hi", source: "plex", savedAt: Date())
        store.save(doc, trackKey: "7")
        XCTAssertEqual(store.load(trackKey: "7")?.text, "[00:01.00]Hi")
        XCTAssertNil(store.load(trackKey: "8"))
    }

    func testNoneMarkerLastsThirtyDays() {
        var clock = Date(timeIntervalSince1970: 1_000_000)
        let store = LyricsStore(folder: folder, now: { clock })
        store.save(LyricsDocument(kind: .none, text: "", source: "plex", savedAt: clock), trackKey: "7")
        clock = clock.addingTimeInterval(29 * 24 * 3600)
        XCTAssertNotNil(store.load(trackKey: "7"))
        clock = clock.addingTimeInterval(2 * 24 * 3600)      // now 31 days old
        XCTAssertNil(store.load(trackKey: "7"))
    }

    func testTranslationIsKeptPerSongAndLanguage() {
        let store = LyricsStore(folder: folder)
        store.saveTranslation(["a", "", "c"], trackKey: "7", language: "en")
        XCTAssertEqual(store.loadTranslation(trackKey: "7", language: "en"), ["a", "", "c"])
        XCTAssertNil(store.loadTranslation(trackKey: "7", language: "de"))
        XCTAssertNil(store.loadTranslation(trackKey: "8", language: "en"))
    }

    // MARK: the loader

    private struct StubPlex: PlexLyricsFetching {
        var streams: [PlexLyricStream] = []
        var texts: [String: String] = [:]
        func lyricStreams(server: PlexServer, trackKey: String) async throws -> [PlexLyricStream] { streams }
        func lyricText(server: PlexServer, streamKey: String) async throws -> String { texts[streamKey] ?? "" }
    }

    private func loader(plex: StubPlex = StubPlex()) -> LyricsLoader {
        return LyricsLoader(store: LyricsStore(folder: folder), plex: plex,
                            lrclib: LRCLibClient(session: StubURLProtocol.session()))
    }

    func testPlexTimedLyricsWinAndLRCLibIsNotAsked() async throws {
        StubURLProtocol.reset { _ in (200, "{}") }
        let plex = StubPlex(streams: [PlexLyricStream(key: "/s/1", format: "lrc")],
                            texts: ["/s/1": "[00:01.00]From Plex"])
        let outcome = await loader(plex: plex).lyrics(for: try sampleTrack(), server: server, online: true)
        guard case .found(let doc) = outcome else { return XCTFail("expected lyrics") }
        XCTAssertEqual(doc.source, "plex")
        XCTAssertEqual(doc.kind, .synced)
        XCTAssertTrue(StubURLProtocol.requests.isEmpty)
    }

    func testLRCLibIsUsedWhenPlexHasNothingAndSendsOnlySongFields() async throws {
        StubURLProtocol.reset { _ in (200, #"{"syncedLyrics": "[00:02.00]Online"}"#) }
        let outcome = await loader().lyrics(for: try sampleTrack(), server: server, online: true)
        guard case .found(let doc) = outcome else { return XCTFail("expected lyrics") }
        XCTAssertEqual(doc.source, "lrclib")
        let request = try XCTUnwrap(StubURLProtocol.requests.first)
        XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "Gufy/1.0")
        XCTAssertEqual(request.url?.host, "lrclib.net")
        XCTAssertNil(request.value(forHTTPHeaderField: "X-Plex-Token"))
        XCTAssertFalse(request.url?.absoluteString.contains("fake-token") ?? true)
    }

    func testOnlineLookupOffNeverAsksLRCLib() async throws {
        StubURLProtocol.reset { _ in (200, #"{"syncedLyrics": "[00:02.00]Online"}"#) }
        let outcome = await loader().lyrics(for: try sampleTrack(), server: server, online: false)
        XCTAssertEqual(outcome, LyricsOutcome.none)
        XCTAssertTrue(StubURLProtocol.requests.isEmpty)
    }

    func testSecondOpenComesFromTheCache() async throws {
        StubURLProtocol.reset { _ in (200, #"{"syncedLyrics": "[00:02.00]Online"}"#) }
        let track = try sampleTrack()
        let theLoader = loader()
        _ = await theLoader.lyrics(for: track, server: server, online: true)
        XCTAssertEqual(StubURLProtocol.requests.count, 1)
        _ = await theLoader.lyrics(for: track, server: server, online: true)
        XCTAssertEqual(StubURLProtocol.requests.count, 1)
    }

    func test404MeansNoneAndIsRemembered() async throws {
        StubURLProtocol.reset { _ in (404, "{}") }
        let track = try sampleTrack()
        let theLoader = loader()
        let first = await theLoader.lyrics(for: track, server: server, online: true)
        XCTAssertEqual(first, LyricsOutcome.none)
        let second = await theLoader.lyrics(for: track, server: server, online: true)
        XCTAssertEqual(second, LyricsOutcome.none)
        XCTAssertEqual(StubURLProtocol.requests.count, 1)
    }

    func testNetworkTroubleIsNotRemembered() async throws {
        StubURLProtocol.reset { _ in (-1, "") }
        let track = try sampleTrack()
        let theLoader = loader()
        let outcome = await theLoader.lyrics(for: track, server: server, online: true)
        XCTAssertEqual(outcome, LyricsOutcome.failed)
        XCTAssertNil(LyricsStore(folder: folder).load(trackKey: track.key))
    }

    func testNoneFoundWhileOfflineIsLookedUpAgainOnceOnlineIsAllowed() async throws {
        StubURLProtocol.reset { _ in (200, #"{"plainLyrics": "words here"}"#) }
        let track = try sampleTrack()
        let theLoader = loader()
        let offline = await theLoader.lyrics(for: track, server: server, online: false)
        XCTAssertEqual(offline, LyricsOutcome.none)
        let online = await theLoader.lyrics(for: track, server: server, online: true)
        guard case .found(let doc) = online else { return XCTFail("expected lyrics") }
        XCTAssertEqual(doc.kind, .plain)
    }
}
