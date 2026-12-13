import XCTest
@testable import GufyPlayer

final class DownloadStoreTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("dl-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeStore() -> DownloadStore {
        return DownloadStore(folder: root.appendingPathComponent("Downloads", isDirectory: true))
    }

    private func group(_ key: String, _ keys: [String], added: Double = 1, title: String = "T",
                       thumb: String? = nil, kind: DownloadKind = .album) -> DownloadGroup {
        return DownloadGroup(kind: kind, key: key, title: title, subtitle: "", thumb: thumb, trackKeys: keys,
                             addedAt: Date(timeIntervalSince1970: added))
    }

    // A source file outside the store with the given bytes.
    private func source(_ text: String) throws -> URL {
        let url = root.appendingPathComponent("src-\(UUID().uuidString).tmp")
        try Data(text.utf8).write(to: url)
        return url
    }

    private func songFiles(_ store: DownloadStore) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: store.songsFolder.path)) ?? []
        return names.sorted()
    }

    func testAddStoreFileAndProgress() throws {
        let store = makeStore()
        let g = group("a", ["1", "2"])
        store.add(g)
        XCTAssertEqual(store.groups, [g])
        XCTAssertEqual(store.group(kind: .album, key: "a"), g)
        XCTAssertNil(store.group(kind: .playlist, key: "a"))
        XCTAssertEqual(store.progress(of: g), DownloadProgress(done: 0, total: 2, bytes: 0))

        let src = try source("hello")
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: src))
        let file = try XCTUnwrap(store.file(forTrack: "1"))
        XCTAssertEqual(try Data(contentsOf: file), Data("hello".utf8))
        XCTAssertEqual(file.lastPathComponent, Format.fnv1a64Hex("1|o") + ".m4a")
        XCTAssertEqual(store.songs["1"]?.bytes, 5)
        XCTAssertNil(store.file(forTrack: "2"))
        XCTAssertEqual(store.progress(of: g), DownloadProgress(done: 1, total: 2, bytes: 5))
        XCTAssertEqual(store.missing(), ["2"])
    }

    func testStoreRefusesUnlistedKeyAndLeavesSource() throws {
        let store = makeStore()
        store.add(group("a", ["1"]))
        let src = try source("data")
        XCTAssertFalse(store.store(trackKey: "99", variantTag: "o", fileExtension: "m4a", from: src))
        XCTAssertTrue(FileManager.default.fileExists(atPath: src.path))
        XCTAssertTrue(store.songs.isEmpty)
        XCTAssertEqual(songFiles(store), [])
    }

    func testStoreFailsWhenSourceIsMissing() {
        let store = makeStore()
        store.add(group("a", ["1"]))
        let gone = root.appendingPathComponent("nope.tmp")
        XCTAssertFalse(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: gone))
        XCTAssertTrue(store.songs.isEmpty)
    }

    func testKeepSourceCopiesAndDefaultMoves() throws {
        let store = makeStore()
        store.add(group("a", ["1", "2"]))
        let copySrc = try source("copy")
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: copySrc, keepSource: true))
        XCTAssertTrue(FileManager.default.fileExists(atPath: copySrc.path))
        let moveSrc = try source("move")
        XCTAssertTrue(store.store(trackKey: "2", variantTag: "o", fileExtension: "m4a", from: moveSrc))
        XCTAssertFalse(FileManager.default.fileExists(atPath: moveSrc.path))
        XCTAssertNotNil(store.file(forTrack: "1"))
        XCTAssertNotNil(store.file(forTrack: "2"))
    }

    func testStoringAnotherTagReplacesOldFile() throws {
        let store = makeStore()
        store.add(group("a", ["1"]))
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: try source("old")))
        let oldFile = try XCTUnwrap(store.file(forTrack: "1"))
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "t192", fileExtension: "mp3", from: try source("newer")))
        let newFile = try XCTUnwrap(store.file(forTrack: "1"))
        XCTAssertNotEqual(oldFile, newFile)
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldFile.path))
        XCTAssertEqual(songFiles(store), [newFile.lastPathComponent])
        XCTAssertEqual(store.songs["1"]?.variantTag, "t192")
        XCTAssertEqual(store.songs["1"]?.bytes, 5)
    }

    func testStoringSameNameAgainReplacesFile() throws {
        let store = makeStore()
        store.add(group("a", ["1"]))
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: try source("one")))
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: try source("three")))
        XCTAssertEqual(songFiles(store).count, 1)
        XCTAssertEqual(store.songs["1"]?.bytes, 5)
    }

    func testRemoveDeletesOnlyFilesNoOtherGroupLists() throws {
        let store = makeStore()
        store.add(group("a", ["1", "2"], added: 1))
        store.add(group("p", ["2", "3"], added: 2, kind: .playlist))
        for key in ["1", "2", "3"] {
            XCTAssertTrue(store.store(trackKey: key, variantTag: "o", fileExtension: "m4a", from: try source("x" + key)))
        }
        XCTAssertEqual(store.remove(kind: .album, key: "a"), 1)
        XCTAssertNil(store.file(forTrack: "1"))
        XCTAssertNotNil(store.file(forTrack: "2"))
        XCTAssertNotNil(store.file(forTrack: "3"))
        XCTAssertEqual(songFiles(store).count, 2)
        XCTAssertEqual(store.groups.map { $0.key }, ["p"])
        XCTAssertEqual(store.remove(kind: .album, key: "a"), 0)
        XCTAssertEqual(store.remove(kind: .playlist, key: "p"), 2)
        XCTAssertEqual(songFiles(store), [])
    }

    func testAddingAgainKeepsAddedAtAndOrderAndDeletesDroppedSongs() throws {
        let store = makeStore()
        store.add(group("a", ["1", "2"], added: 1, title: "Old"))
        store.add(group("b", ["3"], added: 2))
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: try source("a")))
        XCTAssertTrue(store.store(trackKey: "2", variantTag: "o", fileExtension: "m4a", from: try source("b")))
        let dropped = try XCTUnwrap(store.file(forTrack: "2"))

        store.add(group("a", ["1", "4"], added: 99, title: "New", thumb: "/t/1"))
        XCTAssertEqual(store.groups.map { $0.key }, ["a", "b"])
        let updated = try XCTUnwrap(store.group(kind: .album, key: "a"))
        XCTAssertEqual(updated.title, "New")
        XCTAssertEqual(updated.thumb, "/t/1")
        XCTAssertEqual(updated.trackKeys, ["1", "4"])
        XCTAssertEqual(updated.addedAt, Date(timeIntervalSince1970: 1))
        XCTAssertNil(store.file(forTrack: "2"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dropped.path))
        XCTAssertNotNil(store.file(forTrack: "1"))
    }

    func testReloadKeepsGroupsAndSongs() throws {
        let store = makeStore()
        let g = group("a", ["1"], added: 7, title: "Kept")
        store.add(g)
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: try source("abc")))
        let again = makeStore()
        XCTAssertEqual(again.groups, [g])
        XCTAssertEqual(again.songs, store.songs)
        XCTAssertNotNil(again.file(forTrack: "1"))
    }

    func testSongWhoseFileIsGoneIsDroppedOnReload() throws {
        let store = makeStore()
        store.add(group("a", ["1", "2"]))
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: try source("abc")))
        XCTAssertTrue(store.store(trackKey: "2", variantTag: "o", fileExtension: "m4a", from: try source("def")))
        let gone = try XCTUnwrap(store.file(forTrack: "1"))
        try FileManager.default.removeItem(at: gone)
        XCTAssertNil(store.file(forTrack: "1"))
        let again = makeStore()
        XCTAssertNil(again.songs["1"])
        XCTAssertNotNil(again.songs["2"])
        XCTAssertEqual(again.missing(), ["1"])
        // The drop is saved: a third load agrees.
        XCTAssertEqual(makeStore().songs.keys.sorted(), ["2"])
    }

    func testStrayFileInSongsIsDeletedOnReload() throws {
        let store = makeStore()
        store.add(group("a", ["1"]))
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: try source("abc")))
        let stray = store.songsFolder.appendingPathComponent("stray.m4a")
        try Data("junk".utf8).write(to: stray)
        let again = makeStore()
        XCTAssertFalse(FileManager.default.fileExists(atPath: stray.path))
        XCTAssertNotNil(again.file(forTrack: "1"))
        XCTAssertEqual(songFiles(again).count, 1)
    }

    func testMissingOverTheStore() throws {
        let store = makeStore()
        store.add(group("a", ["1", "2"], added: 1))
        store.add(group("b", ["2", "3"], added: 2))
        XCTAssertEqual(store.missing(), ["1", "2", "3"])
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: try source("x")))
        XCTAssertEqual(store.missing(), ["2", "3"])
    }

    func testCoverRoundTrip() throws {
        let store = makeStore()
        XCTAssertNil(store.coverFile(thumb: "/cover/1"))
        store.storeCover(thumb: "/cover/1", data: Data("jpegbytes".utf8))
        let file = try XCTUnwrap(store.coverFile(thumb: "/cover/1"))
        XCTAssertEqual(try Data(contentsOf: file), Data("jpegbytes".utf8))
        XCTAssertEqual(file.lastPathComponent, Format.fnv1a64Hex("/cover/1") + ".jpg")
        XCTAssertNil(store.coverFile(thumb: "/cover/2"))
        store.storeCover(thumb: "/cover/1", data: Data("xy".utf8))
        XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(store.coverFile(thumb: "/cover/1"))), Data("xy".utf8))
    }

    func testTotalBytesCountsSongsAndCovers() throws {
        let store = makeStore()
        XCTAssertEqual(store.totalBytes, 0)
        store.add(group("a", ["1"]))
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: try source("12345")))
        store.storeCover(thumb: "/c", data: Data("1234567".utf8))
        XCTAssertEqual(store.totalBytes, 12)
    }

    func testRemoveAllLeavesNothing() throws {
        let store = makeStore()
        store.add(group("a", ["1"], thumb: "/c"))
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: try source("abc")))
        store.storeCover(thumb: "/c", data: Data("cover".utf8))
        store.removeAll()
        XCTAssertTrue(store.groups.isEmpty)
        XCTAssertTrue(store.songs.isEmpty)
        XCTAssertEqual(store.totalBytes, 0)
        XCTAssertNil(store.coverFile(thumb: "/c"))
        XCTAssertEqual(songFiles(store), [])
        XCTAssertTrue(makeStore().groups.isEmpty)
    }

    func testUnreadableIndexLoadsEmpty() throws {
        let folder = root.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: folder.appendingPathComponent("index.json"))
        let store = DownloadStore(folder: folder)
        XCTAssertTrue(store.groups.isEmpty)
        XCTAssertTrue(store.songs.isEmpty)
    }

    func testIsOriginalOnlyForOriginalOnDisk() throws {
        let store = makeStore()
        store.add(group("a", ["1", "2"]))
        XCTAssertTrue(store.store(trackKey: "1", variantTag: PlaybackVariant.original.tag, fileExtension: "m4a", from: try source("x")))
        XCTAssertTrue(store.store(trackKey: "2", variantTag: PlaybackVariant.transcode(kbps: 320).tag, fileExtension: "m4a", from: try source("y")))
        XCTAssertTrue(store.isOriginal(forTrack: "1"))
        XCTAssertFalse(store.isOriginal(forTrack: "2"))
        XCTAssertFalse(store.isOriginal(forTrack: "99"))
        try FileManager.default.removeItem(at: try XCTUnwrap(store.file(forTrack: "1")))
        XCTAssertFalse(store.isOriginal(forTrack: "1"))
    }

    // MARK: kept stem mixer masks

    private func maskFiles(_ store: DownloadStore) -> [String] {
        return ((try? FileManager.default.contentsOfDirectory(atPath: store.masksFolder.path)) ?? []).sorted()
    }

    func testKeepingAMaskGrowsTheSizeByItsBytes() throws {
        let store = makeStore()
        store.add(group("a", ["1"]))
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: try source("abc")))
        let before = store.totalBytes
        XCTAssertEqual(store.maskState(trackKey: "1"), .missing)
        XCTAssertTrue(store.keepMask(trackKey: "1", hash: "abc123", rate: 44100, data: Data(count: 100)))
        XCTAssertEqual(store.totalBytes, before + 100)
        XCTAssertEqual(store.maskState(trackKey: "1"), .kept)
        XCTAssertEqual(maskFiles(store), ["abc123-44100.gmb"])
        // Survives a reload.
        XCTAssertEqual(makeStore().maskState(trackKey: "1"), .kept)
    }

    func testMaskForASongThatIsNotDownloadedIsRefused() {
        let store = makeStore()
        XCTAssertFalse(store.keepMask(trackKey: "9", hash: "abc", rate: 44100, data: Data(count: 5)))
        XCTAssertFalse(store.keepMask(trackKey: "9", hash: "../x", rate: 44100, data: Data(count: 5)))
        XCTAssertEqual(maskFiles(store), [])
    }

    func testRemovingTheOnlyGroupDeletesTheMask() throws {
        let store = makeStore()
        store.add(group("a", ["1"]))
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: try source("abc")))
        XCTAssertTrue(store.keepMask(trackKey: "1", hash: "abc123", rate: 48000, data: Data(count: 10)))
        store.remove(kind: .album, key: "a")
        XCTAssertEqual(maskFiles(store), [])
        XCTAssertEqual(store.maskState(trackKey: "1"), .missing)
    }

    func testMaskStaysWhileAnotherGroupListsTheSong() throws {
        let store = makeStore()
        store.add(group("a", ["1"], added: 1))
        store.add(group("p", ["1"], added: 2, kind: .playlist))
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: try source("abc")))
        XCTAssertTrue(store.keepMask(trackKey: "1", hash: "abc123", rate: 48000, data: Data(count: 10)))
        store.remove(kind: .album, key: "a")
        XCTAssertEqual(maskFiles(store), ["abc123-48000.gmb"])
        XCTAssertEqual(store.maskState(trackKey: "1"), .kept)
        store.remove(kind: .playlist, key: "p")
        XCTAssertEqual(maskFiles(store), [])
    }

    func testRemoveAllEmptiesTheMasksFolder() throws {
        let store = makeStore()
        store.add(group("a", ["1"]))
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: try source("abc")))
        XCTAssertTrue(store.keepMask(trackKey: "1", hash: "abc123", rate: 44100, data: Data(count: 10)))
        store.removeAll()
        XCTAssertEqual(maskFiles(store), [])
        XCTAssertEqual(store.totalBytes, 0)
    }

    func testNotReadyNoteLastsADay() throws {
        let store = makeStore()
        store.add(group("a", ["1"]))
        XCTAssertTrue(store.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: try source("abc")))
        let start = Date(timeIntervalSince1970: 1_000_000)
        store.markMaskNotReady(trackKey: "1", now: start)
        XCTAssertEqual(store.maskState(trackKey: "1", now: start.addingTimeInterval(23 * 3600)), .notReadyRecent)
        XCTAssertEqual(store.maskState(trackKey: "1", now: start.addingTimeInterval(24 * 3600)), .missing)
    }

    func testOldIndexWithoutMasksFieldStillLoads() throws {
        let folder = root.appendingPathComponent("Downloads", isDirectory: true)
        let first = DownloadStore(folder: folder)
        first.add(group("a", ["1"]))
        XCTAssertTrue(first.store(trackKey: "1", variantTag: "o", fileExtension: "m4a", from: try source("abc")))
        // Rewrite index.json the way an older app wrote it: no "masks" (and no "auto") field.
        let file = folder.appendingPathComponent("index.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        json["masks"] = nil
        json["auto"] = nil
        try JSONSerialization.data(withJSONObject: json).write(to: file)
        let again = DownloadStore(folder: folder)
        XCTAssertEqual(again.groups.map { $0.key }, ["a"])
        XCTAssertNotNil(again.file(forTrack: "1"))
        XCTAssertEqual(again.maskState(trackKey: "1"), .missing)
    }
}
