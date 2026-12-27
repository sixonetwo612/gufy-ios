import XCTest
@testable import GufyPlayer

// Unfinished downloads go on when the library finishes loading (the demo "downloads" by writing tone files).
@MainActor
final class DownloadRestartTests: XCTestCase {
    private var folder: URL!
    private var offlineBefore: Any?

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("restart-\(UUID().uuidString)")
        offlineBefore = UserDefaults.standard.object(forKey: DownloadSettings.offlineKey)
        UserDefaults.standard.set(false, forKey: DownloadSettings.offlineKey)
    }

    override func tearDown() async throws {
        UserDefaults.standard.set(offlineBefore, forKey: DownloadSettings.offlineKey)
        try? FileManager.default.removeItem(at: folder)
    }

    private func waitUntil(_ done: () -> Bool) async throws {
        for _ in 0..<200 where !done() {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertTrue(done())
    }

    // Two songs asked for, but the library is not there yet.
    private func setUpUnfinished() async throws -> (AppModel, MusicLibrary, DownloadStore, DownloadsModel) {
        let app = AppModel(arguments: ["-FakePlex", "-FakeShortSongs"], cacheFolder: folder)
        let library = app.index.library
        app.index = LibraryIndex(library: MusicLibrary.empty)
        let store = DownloadStore(folder: folder.appendingPathComponent("Downloads", isDirectory: true))
        store.add(DownloadGroup(kind: .album, key: "a", title: "A", subtitle: "", thumb: nil,
                                trackKeys: library.tracks.prefix(2).map { $0.key }, addedAt: Date()))
        let downloads = DownloadsModel(app: app, store: store)
        try await waitUntil { !downloads.isDownloading }
        XCTAssertEqual(downloads.songsStarted, 0)
        return (app, library, store, downloads)
    }

    func testLoadingTheLibraryStartsEachSongOnce() async throws {
        let (app, library, store, downloads) = try await setUpUnfinished()
        await app.adopt(library).value
        await app.adopt(library).value   // a second load while the first fetch runs
        try await waitUntil { store.missing().isEmpty && !downloads.isDownloading }
        XCTAssertEqual(downloads.songsStarted, 2)
    }

    func testOfflineModeStartsNothing() async throws {
        let (app, library, store, downloads) = try await setUpUnfinished()
        UserDefaults.standard.set(true, forKey: DownloadSettings.offlineKey)
        await app.adopt(library).value
        XCTAssertNotNil(downloads.pause)
        XCTAssertFalse(downloads.isDownloading)
        XCTAssertEqual(downloads.songsStarted, 0)
        XCTAssertEqual(store.missing().count, 2)
    }
}
