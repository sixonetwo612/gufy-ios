import XCTest
@testable import GufyPlayer

// The rules of LibrarySaver and AppModel.adopt: the newest library wins in memory and on disk, a playlist change is
// never lost, and a sign-out leaves nothing behind.
@MainActor
final class LibrarySaverTests: XCTestCase {
    private var folder: URL!
    private var cache: LibraryCache!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("gufy-saver-\(UUID().uuidString)")
        cache = LibraryCache(folder: folder)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    // MARK: the saver

    func testTheNewestSaveWins() async {
        let saver = LibrarySaver(cache: cache)
        saver.save(SpeedLibrary.make(albums: 400))
        for albums in 1...5 { saver.save(SpeedLibrary.make(albums: albums)) }
        await saver.finish()
        XCTAssertEqual(cache.loadLibrary()?.tracks, SpeedLibrary.make(albums: 5).tracks)
    }

    func testClearLeavesNothingAndNoWaitingSaveComesBack() async {
        let saver = LibrarySaver(cache: cache)
        // Several rounds, so `clear` meets the save before, while and after it encodes.
        for round in 0..<20 {
            saver.save(SpeedLibrary.make(albums: 60))
            try? await Task.sleep(nanoseconds: UInt64(round) * 2_000_000)
            saver.clear()
            XCTAssertNil(cache.loadLibrary(), "round \(round), right after clear")
            await saver.finish()
            XCTAssertNil(cache.loadLibrary(), "round \(round), after the waiting save")
        }
        saver.save(SpeedLibrary.make(albums: 2))
        await saver.finish()
        XCTAssertNotNil(cache.loadLibrary(), "saving works again after a clear")
    }

    // MARK: the app model

    private func model() -> AppModel { AppModel(arguments: ["-FakePlex"], cacheFolder: folder) }

    func testASlowOldLibraryNeverReplacesANewerOne() async {
        let model = model()
        let big = model.adopt(SpeedLibrary.make(albums: 1500))
        let smallLibrary = SpeedLibrary.make(albums: 3)
        let small = model.adopt(smallLibrary)
        await small.value
        XCTAssertEqual(model.index.tracks.count, smallLibrary.tracks.count)
        await big.value
        XCTAssertEqual(model.index.tracks.count, smallLibrary.tracks.count)
        await model.saver.finish()
        XCTAssertEqual(cache.loadLibrary()?.tracks.count, smallLibrary.tracks.count)
    }

    func testAPlaylistMadeWhileSortingIsKept() async throws {
        let model = model()
        let library = SpeedLibrary.make(albums: 300)
        let sorting = model.adopt(library)
        let key = try await model.createPlaylist(title: "Made meanwhile", tracks: [])
        await sorting.value
        XCTAssertEqual(model.index.tracks.count, library.tracks.count)
        XCTAssertTrue(model.index.playlists.contains { $0.key == key })
        await model.saver.finish()
        XCTAssertEqual(cache.loadLibrary()?.playlists.contains { $0.key == key }, true)
    }

    // `editsSeen` older than the last change: the answer from Plex was asked for before that change.
    func testAnAnswerOlderThanAnEditKeepsTheEdit() async throws {
        let model = model()
        let key = try await model.createPlaylist(title: "Newer than the answer", tracks: [])
        await model.adopt(SpeedLibrary.make(albums: 3), editsSeen: 0).value
        XCTAssertTrue(model.index.playlists.contains { $0.key == key })
        // An answer that is newer than the change replaces it.
        let fresh = SpeedLibrary.make(albums: 3)
        await model.adopt(fresh).value
        XCTAssertEqual(model.index.playlists, fresh.playlists)
    }

    func testSignOutWhileSortingLeavesNothing() async {
        let model = model()
        let sorting = model.adopt(SpeedLibrary.make(albums: 300))
        model.signOut()
        await sorting.value
        await model.saver.finish()
        XCTAssertTrue(model.index.tracks.isEmpty)
        XCTAssertNil(cache.loadLibrary())
        XCTAssertEqual(model.phase, .signedOut)
    }
}
