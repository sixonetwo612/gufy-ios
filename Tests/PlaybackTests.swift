import XCTest
@testable import GufyPlayer

// Addresses, quality choice and the song cache.
final class PlaybackTests: XCTestCase {
    private let server = PlexServer(name: "Home", uri: "https://music.example.invalid:32400",
                                    machine: "machine-a", remote: false, token: "fake-token")
    private var track: Track { FakeLibrary.big(count: 3).tracks[1] }

    // MARK: quality

    func testAutomaticQuality() {
        var wifi = NetworkState(); wifi.onWiFi = true
        var mobile = NetworkState(); mobile.isExpensive = true
        var lowData = NetworkState(); lowData.isConstrained = true
        XCTAssertEqual(PlaybackQuality.automatic.variant(on: wifi), .original)
        XCTAssertEqual(PlaybackQuality.automatic.variant(on: mobile), .transcode(kbps: 320))
        XCTAssertEqual(PlaybackQuality.automatic.variant(on: lowData), .transcode(kbps: 192))
        // Low Data Mode wins even on mobile data.
        var both = mobile; both.isConstrained = true
        XCTAssertEqual(PlaybackQuality.automatic.variant(on: both), .transcode(kbps: 192))
        XCTAssertEqual(PlaybackQuality.highKbps, 320)
    }

    func testFixedQualityIgnoresNetwork() {
        var mobile = NetworkState(); mobile.isExpensive = true
        XCTAssertEqual(PlaybackQuality.original.variant(on: mobile), .original)
        XCTAssertEqual(PlaybackQuality.smaller.variant(on: NetworkState()), .transcode(kbps: 192))
    }

    func testSavedQualityDefaultsToAutomatic() {
        let defaults = UserDefaults(suiteName: "playback-tests")!
        defaults.removePersistentDomain(forName: "playback-tests")
        XCTAssertEqual(PlaybackQuality.saved(defaults), .automatic)
        defaults.set("smaller", forKey: PlaybackQuality.storageKey)
        XCTAssertEqual(PlaybackQuality.saved(defaults), .smaller)
    }

    // MARK: addresses

    func testStreamURL() {
        let url = PlexClient.streamURL(server: server, part: "/library/parts/9/file.flac")
        XCTAssertEqual(url?.absoluteString,
                       "https://music.example.invalid:32400/library/parts/9/file.flac?X-Plex-Token=fake-token")
    }

    func testTranscodeURLHasTheRightPieces() throws {
        let metadata = "https://h.example.invalid:32400/library/metadata/4521?X-Plex-Token=tok"
        let url = try XCTUnwrap(PlexClient.transcodeURL(metadataURL: metadata, kbps: 192,
                                                         clientID: "abc-123", session: "sess1"))
        let text = url.absoluteString
        XCTAssertTrue(text.hasPrefix("https://h.example.invalid:32400/music/:/transcode/universal/start.mp3?"))
        XCTAssertTrue(text.contains("path=%2Flibrary%2Fmetadata%2F4521"))
        XCTAssertTrue(text.contains("musicBitrate=192"))
        XCTAssertTrue(text.contains("session=sess1"))
        XCTAssertTrue(text.contains("X-Plex-Token=tok"))
        XCTAssertTrue(text.contains("X-Plex-Client-Identifier=abc-123"))
    }

    func testTranscodeURLNeedsSongAndToken() {
        XCTAssertNil(PlexClient.transcodeURL(metadataURL: "https://h.example.invalid/library/parts/1?X-Plex-Token=t",
                                             kbps: 192, clientID: "c", session: "s"))
        XCTAssertNil(PlexClient.transcodeURL(metadataURL: "https://h.example.invalid/library/metadata/1",
                                             kbps: 192, clientID: "c", session: "s"))
    }

    func testSourceKeysDifferByVariantAndSong() throws {
        let tracks = FakeLibrary.big(count: 3).tracks
        let a = try XCTUnwrap(PlaybackSource.make(server: server, track: tracks[0], variant: .original, clientID: "c"))
        let b = try XCTUnwrap(PlaybackSource.make(server: server, track: tracks[1], variant: .original, clientID: "c"))
        let c = try XCTUnwrap(PlaybackSource.make(server: server, track: tracks[0], variant: .transcode(kbps: 192), clientID: "c"))
        XCTAssertEqual(Set([a.cacheKey, b.cacheKey, c.cacheKey]).count, 3)
        XCTAssertEqual(a.fileExtension, "flac")
        XCTAssertEqual(c.fileExtension, "mp3")
    }

    func testDownloadKeepsTokenOutOfTheAddress() throws {
        let source = try XCTUnwrap(PlaybackSource.make(server: server, track: track, variant: .original, clientID: "c"))
        XCTAssertFalse(source.request.url!.absoluteString.contains("fake-token"))
        XCTAssertEqual(source.request.value(forHTTPHeaderField: "X-Plex-Token"), "fake-token")
    }

    // MARK: song cache

    private func makeCache(limit: Int64 = SongCache.defaultLimit) -> (SongCache, URL) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("songcache-\(UUID().uuidString)", isDirectory: true)
        return (SongCache(folder: folder, session: StubURLProtocol.session(), limit: limit), folder)
    }

    func testFetchWritesFileAndSecondFetchUsesIt() async throws {
        StubURLProtocol.reset { _ in (200, "song-bytes") }
        let (cache, folder) = makeCache()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try XCTUnwrap(PlaybackSource.make(server: server, track: track, variant: .original, clientID: "c"))

        let file = try await cache.fetch(source)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "song-bytes")
        XCTAssertEqual(StubURLProtocol.requests.count, 1)

        let again = try await cache.fetch(source)
        XCTAssertEqual(again, file)
        XCTAssertEqual(StubURLProtocol.requests.count, 1)       // no second download
        XCTAssertNotNil(cache.existingFile(for: source))
    }

    func testFailedDownloadLeavesNoFile() async throws {
        StubURLProtocol.reset { _ in (404, "nope") }
        let (cache, folder) = makeCache()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try XCTUnwrap(PlaybackSource.make(server: server, track: track, variant: .original, clientID: "c"))
        do {
            _ = try await cache.fetch(source)
            XCTFail("a 404 should throw")
        } catch {
            XCTAssertNil(cache.existingFile(for: source))
        }
    }

    func testTrimDeletesOldestFirstAndKeepsProtected() throws {
        let (cache, folder) = makeCache(limit: 25)
        defer { try? FileManager.default.removeItem(at: folder) }
        // Three 10-byte files with clear ages: a oldest, c newest.
        for (name, age) in [("a", 300.0), ("b", 200.0), ("c", 100.0)] {
            let url = folder.appendingPathComponent("\(name).mp3")
            try Data(repeating: 1, count: 10).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age)],
                                                  ofItemAtPath: url.path)
        }
        cache.trim(protecting: [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("a.mp3").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("b.mp3").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("c.mp3").path))

        // With "b" protected and a tighter limit the next oldest goes, never "b".
        let (tight, tightFolder) = makeCache(limit: 10)
        defer { try? FileManager.default.removeItem(at: tightFolder) }
        for (name, age) in [("a", 300.0), ("b", 200.0), ("c", 100.0)] {
            let url = tightFolder.appendingPathComponent("\(name).mp3")
            try Data(repeating: 1, count: 10).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age)],
                                                  ofItemAtPath: url.path)
        }
        tight.trim(protecting: ["b"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: tightFolder.appendingPathComponent("b.mp3").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: tightFolder.appendingPathComponent("a.mp3").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: tightFolder.appendingPathComponent("c.mp3").path))
    }

    func testClearEmptiesTheFolder() async throws {
        StubURLProtocol.reset { _ in (200, "x") }
        let (cache, folder) = makeCache()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try XCTUnwrap(PlaybackSource.make(server: server, track: track, variant: .original, clientID: "c"))
        _ = try await cache.fetch(source)
        cache.clear()
        XCTAssertNil(cache.existingFile(for: source))
    }

    // MARK: fake tones

    func testFakeToneFileLengthFollowsTheSong() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tones-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try XCTUnwrap(FakeTone.file(for: track, in: folder))
        let size = try XCTUnwrap(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        let seconds = Double(track.durationMs ?? 0) / 1000.0
        XCTAssertEqual(Double(size), seconds * 8000 * 2 + 44, accuracy: 100)
    }

    // MARK: playing while downloading

    func testContentTypes() {
        XCTAssertEqual(SongStreamLoader.contentType(forExtension: "flac"), "org.xiph.flac")
        XCTAssertEqual(SongStreamLoader.contentType(forExtension: "MP3"), "public.mp3")
        XCTAssertEqual(SongStreamLoader.contentType(forExtension: "alac"), "com.apple.m4a-audio")
        XCTAssertEqual(SongStreamLoader.contentType(forExtension: "m4a"), "com.apple.m4a-audio")
        XCTAssertEqual(SongStreamLoader.contentType(forExtension: "wav"), "com.microsoft.waveform-audio")
    }

    func testStartDownloadIsSharedAndSkippedWhenOnDisk() async throws {
        StubURLProtocol.reset { _ in (200, "abc") }
        let (cache, folder) = makeCache()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try XCTUnwrap(PlaybackSource.make(server: server, track: track, variant: .original, clientID: "c"))
        let first = try XCTUnwrap(cache.startDownload(source))
        let second = cache.startDownload(source)
        XCTAssertTrue(second === first || second == nil)         // never a second download
        let file = try await first.waitForFile()
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "abc")
        XCTAssertNil(cache.startDownload(source))               // on disk now
        XCTAssertEqual(StubURLProtocol.requests.count, 1)
    }

    func testLogLineForHTTPErrorHasStatusOnly() {
        XCTAssertEqual(PlayerModel.describe(PlexError("song answered 404", status: 404)), "http status=404")
        XCTAssertTrue(PlayerModel.describe(URLError(.networkConnectionLost)).contains("code=-1005"))
    }
}
