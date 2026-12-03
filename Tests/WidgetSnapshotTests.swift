import XCTest
@testable import GufyPlayer

// The widget snapshot: saving, loading and how the "recent" list moves along.
final class WidgetSnapshotTests: XCTestCase {
    private func song(_ id: String) -> WidgetSong {
        WidgetSong(id: id, title: "T" + id, artist: "A", album: "B", coverFile: nil, tint: nil)
    }

    private func tempStore() -> WidgetStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("widget-test-" + UUID().uuidString)
        return WidgetStore(folder: folder)
    }

    func testEncodeDecodeRoundTrip() throws {
        let original = WidgetSnapshot.sample
        let decoded = WidgetSnapshot.decode(try original.encoded())
        XCTAssertEqual(decoded, original)
    }

    func testOldFileWithoutIsLikedStillDecodes() throws {
        var old = WidgetSnapshot.sample
        old.isLiked = true
        let data = try old.encoded()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "isLiked")
        let stripped = try JSONSerialization.data(withJSONObject: object)
        let decoded = WidgetSnapshot.decode(stripped)
        XCTAssertNotNil(decoded)
        XCTAssertNil(decoded?.isLiked)
    }

    func testIsLikedRoundTripsAndStartingSongClearsIt() throws {
        var snap = WidgetSnapshot.sample
        snap.isLiked = true
        XCTAssertEqual(WidgetSnapshot.decode(try snap.encoded())?.isLiked, true)
        let next = snap.startingSong(song("9"), isPlaying: true)
        XCTAssertNil(next.isLiked)
    }

    func testDecodeGarbageGivesNil() {
        XCTAssertNil(WidgetSnapshot.decode(Data("nope".utf8)))
    }

    func testStartingSongPushesOldOneToRecent() {
        var snap = WidgetSnapshot.empty.startingSong(song("1"), isPlaying: true)
        snap = snap.startingSong(song("2"), isPlaying: true)
        XCTAssertEqual(snap.current?.id, "2")
        XCTAssertEqual(snap.recent.map { $0.id }, ["1"])
    }

    func testRecentKeepsFourWithoutDoubles() {
        var snap = WidgetSnapshot.empty
        for id in ["1", "2", "3", "4", "5", "6"] { snap = snap.startingSong(song(id), isPlaying: true) }
        XCTAssertEqual(snap.recent.map { $0.id }, ["5", "4", "3", "2"])
        snap = snap.startingSong(song("4"), isPlaying: false)
        XCTAssertEqual(snap.current?.id, "4")
        XCTAssertEqual(snap.recent.map { $0.id }, ["6", "5", "3", "2"])
        XCTAssertFalse(snap.isPlaying)
    }

    func testStoreWritesAndReads() throws {
        let store = tempStore()
        XCTAssertNil(store.read())
        try store.write(WidgetSnapshot.sample)
        XCTAssertEqual(store.read(), WidgetSnapshot.sample)
        try? FileManager.default.removeItem(at: store.folder)
    }

    func testUnusedCoversAreRemoved() throws {
        let store = tempStore()
        try store.writeCover(Data([1]), name: "cover-keep.jpg")
        try store.writeCover(Data([2]), name: "cover-old.jpg")
        var snap = WidgetSnapshot.empty
        snap.current = WidgetSong(id: "1", title: "t", artist: "a", album: "b", coverFile: "cover-keep.jpg", tint: nil)
        store.removeCovers(keeping: snap)
        XCTAssertTrue(store.hasCover("cover-keep.jpg"))
        XCTAssertFalse(store.hasCover("cover-old.jpg"))
        try? FileManager.default.removeItem(at: store.folder)
    }

    func testWriterSkipsRepeatedWrites() async throws {
        let store = tempStore()
        let writer = WidgetSnapshotWriter(store: store, reloads: false)
        await writer.mixChanged(id: "m1", name: "Mix")
        let first = try Data(contentsOf: store.snapshotURL)
        try FileManager.default.removeItem(at: store.snapshotURL)
        await writer.mixChanged(id: "m1", name: "Mix")      // same again: no new file
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.snapshotURL.path))
        XCTAssertFalse(first.isEmpty)
        try? FileManager.default.removeItem(at: store.folder)
    }

    func testWriterRecordsASongWithoutAServer() async {
        let store = tempStore()
        let writer = WidgetSnapshotWriter(store: store, reloads: false)
        let info = WidgetSongInfo(key: "k1", title: "Song", artist: "Art", album: "Alb", thumb: nil, server: nil)
        _ = await writer.songStarted(info, isPlaying: true)
        let saved = store.read()
        XCTAssertEqual(saved?.current?.title, "Song")
        XCTAssertEqual(saved?.isPlaying, true)
        XCTAssertNotNil(saved?.current?.tint)
        try? FileManager.default.removeItem(at: store.folder)
    }
}
