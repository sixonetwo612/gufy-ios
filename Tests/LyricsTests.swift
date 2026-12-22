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

    // MARK: the Gufy server as first source (word lyrics)

    private static let wordLRC = "[00:01.00]<00:01.00>hello <00:01.50>world\n[00:05.00]<00:05.00>second <00:05.60>line"
    private static let lineLRC = "[00:01.00]hello world\n[00:05.00]second line"

    private func answer(_ lyrics: String, synced: Bool = true, words: Bool = false) -> ServerSongLyrics {
        ServerSongLyrics(key: "k", source: "file", synced: synced, words: words, verdict: words ? "good" : nil, lyrics: lyrics)
    }

    // A fake Gufy server: counts questions, answers, fails, or is slow.
    private final class StubServer: ServerLyricsFetching, @unchecked Sendable {
        private let lock = NSLock()
        private var asked = 0
        var result: ServerSongLyrics?
        var failure: Error?
        var delay: TimeInterval = 0
        var calls: Int { lock.lock(); defer { lock.unlock() }; return asked }
        func songLyrics(key: String) async throws -> ServerSongLyrics? {
            lock.lock(); asked += 1; lock.unlock()
            if delay > 0 { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            if let failure = failure { throw failure }
            return result
        }
    }

    private final class Clock: @unchecked Sendable {
        var date = Date(timeIntervalSince1970: 1_800_000_000)
    }

    private func serverLoader(_ stub: StubServer, plex: StubPlex = StubPlex(), clock: Clock = Clock(), timeout: TimeInterval = 5) -> LyricsLoader {
        var made = LyricsLoader(store: LyricsStore(folder: folder), plex: plex,
                                lrclib: LRCLibClient(session: StubURLProtocol.session()),
                                now: { clock.date }, gufy: stub)
        made.serverTimeout = timeout
        return made
    }

    private let plexTimed = StubPlex(streams: [PlexLyricStream(key: "/s/1", format: "lrc")], texts: ["/s/1": "[00:01.00]From Plex"])

    // P1
    func testP1WordTimedServerAnswerWinsAndPlexAndLRCLibAreNotAsked() async throws {
        StubURLProtocol.reset { _ in (200, #"{"syncedLyrics": "[00:02.00]Online"}"#) }
        let stub = StubServer()
        stub.result = answer(Self.wordLRC, words: true)
        let outcome = await serverLoader(stub, plex: plexTimed).lyrics(for: try sampleTrack(), server: server, online: true)
        guard case .found(let doc) = outcome else { return XCTFail("expected lyrics") }
        XCTAssertEqual(doc.source, "gufy")
        XCTAssertEqual(doc.words, true)
        XCTAssertNotNil(doc.checkedAt)
        XCTAssertEqual(doc.lines.first?.words?.count, 2)
        XCTAssertTrue(StubURLProtocol.requests.isEmpty)
    }

    // P2: 404, error, timeout and "not signed in" all give today's outcome, and nothing is remembered about the server error.
    func testP2ServerNoAnswerGivesTodaysOutcome() async throws {
        let track = try sampleTrack()
        // 404 (nil) with Plex timed lyrics: Plex's text, exactly.
        StubURLProtocol.reset { _ in (404, "{}") }
        let missing = StubServer()
        guard case .found(let viaPlex) = await serverLoader(missing, plex: plexTimed).lyrics(for: track, server: server, online: true)
        else { return XCTFail("expected lyrics") }
        XCTAssertEqual(viaPlex.source, "plex")
        XCTAssertEqual(viaPlex.text, "[00:01.00]From Plex")
        XCTAssertNotNil(viaPlex.checkedAt)          // a 404 is an answer

        // Errors of every kind with nothing elsewhere: .failed when the others fail, and no "none" saved for a server error alone.
        for failing in [ServerLyricsError.notSignedIn, ServerLyricsError.timedOut, GufyError.server(500)] as [Error] {
            let other = FileManager.default.temporaryDirectory.appendingPathComponent("lyrics-test-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: other) }
            StubURLProtocol.reset { _ in (-1, "") }
            let stub = StubServer()
            stub.failure = failing
            let loader = LyricsLoader(store: LyricsStore(folder: other), plex: StubPlex(),
                                      lrclib: LRCLibClient(session: StubURLProtocol.session()), gufy: stub)
            let outcome = await loader.lyrics(for: track, server: server, online: true)
            XCTAssertEqual(outcome, LyricsOutcome.failed)
            XCTAssertNil(LyricsStore(folder: other).load(trackKey: track.key))
        }

        // An error with Plex timed lyrics: Plex's document, with no checkedAt.
        try? FileManager.default.removeItem(at: folder)          // forget the 404 case's saved copy
        let broken = StubServer()
        broken.failure = GufyError.server(500)
        guard case .found(let after) = await serverLoader(broken, plex: plexTimed).lyrics(for: track, server: server, online: true)
        else { return XCTFail("expected lyrics") }
        XCTAssertEqual(after.text, "[00:01.00]From Plex")
        XCTAssertNil(after.checkedAt)
    }

    // P2: the 5 second bound (tiny here): a slow server is an error, and the old behaviour follows.
    func testP2SlowServerTimesOut() async throws {
        StubURLProtocol.reset { _ in (404, "{}") }
        let stub = StubServer()
        stub.result = answer(Self.wordLRC, words: true)
        stub.delay = 3
        let started = Date()
        let outcome = await serverLoader(stub, plex: plexTimed, timeout: 0.05).lyrics(for: try sampleTrack(), server: server, online: true)
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
        guard case .found(let doc) = outcome else { return XCTFail("expected lyrics") }
        XCTAssertEqual(doc.source, "plex")
    }

    // P3
    func testP3CachedWordDocumentMakesNoCallsAtAll() async throws {
        StubURLProtocol.reset { _ in (200, "{}") }
        let track = try sampleTrack()
        let stub = StubServer()
        stub.result = answer(Self.wordLRC, words: true)
        let clock = Clock()
        let loader = serverLoader(stub, plex: plexTimed, clock: clock)
        _ = await loader.lyrics(for: track, server: server, online: true)
        XCTAssertEqual(stub.calls, 1)
        clock.date.addTimeInterval(10 * 24 * 3600)
        let again = await loader.lyrics(for: track, server: server, online: true)
        guard case .found(let doc) = again else { return XCTFail("expected lyrics") }
        XCTAssertEqual(doc.words, true)
        XCTAssertEqual(stub.calls, 1)
        XCTAssertTrue(StubURLProtocol.requests.isEmpty)
    }

    // P4
    func testP4CachedLineTimedSongAsksOncePerDayAndOnlyWordsChangeTheText() async throws {
        StubURLProtocol.reset { _ in (200, "{}") }
        let track = try sampleTrack()
        let stub = StubServer()
        stub.result = answer("[00:01.00]something else entirely", words: false)   // line-timed, no words
        let clock = Clock()
        let store = LyricsStore(folder: folder)
        store.save(LyricsDocument(kind: .synced, text: Self.lineLRC, source: "plex", savedAt: clock.date), trackKey: track.key)
        let loader = serverLoader(stub, clock: clock)

        var outcome = await loader.lyrics(for: track, server: server, online: true)
        XCTAssertEqual(stub.calls, 1)
        guard case .found(let first) = outcome else { return XCTFail("expected lyrics") }
        XCTAssertEqual(first.text, Self.lineLRC)             // kept byte for byte
        XCTAssertEqual(first.source, "plex")
        XCTAssertEqual(first.checkedAt, clock.date)

        clock.date.addTimeInterval(23 * 3600)                // within a day: no question
        _ = await loader.lyrics(for: track, server: server, online: true)
        XCTAssertEqual(stub.calls, 1)

        clock.date.addTimeInterval(2 * 3600)                 // past a day: asks again, still no words
        outcome = await loader.lyrics(for: track, server: server, online: true)
        XCTAssertEqual(stub.calls, 2)
        guard case .found(let second) = outcome else { return XCTFail("expected lyrics") }
        XCTAssertEqual(second.text, Self.lineLRC)

        stub.result = answer(Self.wordLRC, words: true)      // now the server has words
        clock.date.addTimeInterval(25 * 3600)
        outcome = await loader.lyrics(for: track, server: server, online: true)
        guard case .found(let third) = outcome else { return XCTFail("expected lyrics") }
        XCTAssertEqual(third.text, Self.wordLRC)
        XCTAssertEqual(third.source, "gufy")
        XCTAssertEqual(store.load(trackKey: track.key)?.words, true)
    }

    func testP4ServerErrorChangesNothingAndAsksAgainNextTime() async throws {
        StubURLProtocol.reset { _ in (200, "{}") }
        let track = try sampleTrack()
        let stub = StubServer()
        stub.failure = GufyError.server(500)
        let store = LyricsStore(folder: folder)
        let saved = LyricsDocument(kind: .synced, text: Self.lineLRC, source: "plex", savedAt: Date(timeIntervalSince1970: 1_700_000_000))
        store.save(saved, trackKey: track.key)
        let loader = serverLoader(stub)
        _ = await loader.lyrics(for: track, server: server, online: true)
        _ = await loader.lyrics(for: track, server: server, online: true)
        XCTAssertEqual(stub.calls, 2)
        XCTAssertEqual(store.load(trackKey: track.key), saved)
    }

    // A cached "none" marker is replaced by server lyrics, even plain ones.
    func testCachedNoneIsReplacedByServerLyrics() async throws {
        StubURLProtocol.reset { _ in (404, "{}") }
        let track = try sampleTrack()
        let store = LyricsStore(folder: folder)
        store.save(LyricsDocument(kind: .none, text: "", source: "plex+lrclib", savedAt: Date(timeIntervalSince1970: 1_799_999_000)), trackKey: track.key)
        let stub = StubServer()
        stub.result = answer("just plain words", synced: false)
        guard case .found(let doc) = await serverLoader(stub).lyrics(for: track, server: server, online: true)
        else { return XCTFail("expected lyrics") }
        XCTAssertEqual(doc.kind, .plain)
        XCTAssertEqual(doc.text, "just plain words")
        XCTAssertEqual(doc.source, "gufy")
        XCTAssertEqual(store.load(trackKey: track.key)?.text, "just plain words")
    }

    // A plain server answer is only a fallback: Plex's timed lyrics win.
    func testPlainServerAnswerLosesToPlexTimedLyrics() async throws {
        StubURLProtocol.reset { _ in (404, "{}") }
        let stub = StubServer()
        stub.result = answer("just plain words", synced: false)
        guard case .found(let doc) = await serverLoader(stub, plex: plexTimed).lyrics(for: try sampleTrack(), server: server, online: true)
        else { return XCTFail("expected lyrics") }
        XCTAssertEqual(doc.source, "plex")
        XCTAssertEqual(doc.kind, .synced)
    }

    // The plain server answer is used when nothing timed turns up anywhere.
    func testPlainServerAnswerIsUsedWhenNothingTimedExists() async throws {
        StubURLProtocol.reset { _ in (404, "{}") }
        let stub = StubServer()
        stub.result = answer("just plain words", synced: false)
        guard case .found(let doc) = await serverLoader(stub).lyrics(for: try sampleTrack(), server: server, online: true)
        else { return XCTFail("expected lyrics") }
        XCTAssertEqual(doc.source, "gufy")
        XCTAssertEqual(doc.kind, .plain)
    }

    // P5: a cache file from before this change still loads.
    func testP5OldCacheFileWithoutNewFieldsStillLoads() throws {
        let json = #"{"kind":"synced","text":"[00:01.00]old line","source":"plex","savedAt":700000000}"#
        let doc = try JSONDecoder().decode(LyricsDocument.self, from: Data(json.utf8))
        XCTAssertEqual(doc.kind, .synced)
        XCTAssertEqual(doc.text, "[00:01.00]old line")
        XCTAssertNil(doc.words)
        XCTAssertNil(doc.checkedAt)
    }

    // P7: a song the server is unsure about (words false) shows exactly its line-timed lyrics.
    func testP7UnsureSongIsShownAsLineTimedLyrics() async throws {
        StubURLProtocol.reset { _ in (404, "{}") }
        let stub = StubServer()
        stub.result = answer(Self.lineLRC, words: false)
        guard case .found(let doc) = await serverLoader(stub).lyrics(for: try sampleTrack(), server: server, online: true)
        else { return XCTFail("expected lyrics") }
        XCTAssertEqual(doc.kind, .synced)
        XCTAssertEqual(doc.text, Self.lineLRC)
        XCTAssertNotEqual(doc.words, true)
        XCTAssertNil(doc.lines.first?.words)
        XCTAssertEqual(doc.lines.map { $0.text }, ["hello world", "second line"])
    }

    // P8: the search index sees line text with no word stamps.
    func testP8IndexOfAWordStampedDocumentHasNoStamps() {
        let store = LyricsStore(folder: folder)
        _ = store.searchIndex(rebuildFor: [])              // make an index so saves update it
        store.save(LyricsDocument(kind: .synced, text: Self.wordLRC, source: "gufy", savedAt: Date(), words: true), trackKey: "9")
        let index = store.searchIndex(rebuildFor: [])
        let hits = index.search("hello world")
        XCTAssertEqual(hits.map { $0.trackKey }, ["9"])
        XCTAssertEqual(hits.first?.line, "hello world")
        XCTAssertFalse(hits.contains { $0.line.contains("<") })
        XCTAssertTrue(index.search("<00:01").isEmpty)
    }
}
