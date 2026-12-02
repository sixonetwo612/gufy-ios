import XCTest
@testable import GufyPlayer

// Rules and store behaviour for moving covers kept with downloaded albums. No real names: keys are made-up letters.
final class DownloadMotionPlanTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("dm-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func group(_ key: String, kind: DownloadKind = .album, keys: [String] = ["1"], added: Double = 1) -> DownloadGroup {
        return DownloadGroup(kind: kind, key: key, title: "T-\(key)", subtitle: "A-\(key)", thumb: nil, trackKeys: keys,
                             addedAt: Date(timeIntervalSince1970: added))
    }

    private func makeStore() -> DownloadStore {
        return DownloadStore(folder: root.appendingPathComponent("Downloads", isDirectory: true))
    }

    private func video(_ text: String = "video") throws -> URL {
        let url = root.appendingPathComponent("src-\(UUID().uuidString).mp4")
        try Data(text.utf8).write(to: url)
        return url
    }

    private func motionFiles(_ store: DownloadStore) -> [String] {
        return ((try? FileManager.default.contentsOfDirectory(atPath: store.motionFolder.path)) ?? []).sorted()
    }

    // MARK: naming

    func testNamesAreHashesOnly() {
        let name = DownloadMotionPlan.videoName(albumKey: "secret-album-key", kind: .square)
        XCTAssertTrue(name.hasSuffix(".mp4"))
        XCTAssertEqual(name.count, 16 + 4)
        XCTAssertFalse(name.contains("secret"))
        XCTAssertEqual(DownloadMotionPlan.noneName(albumKey: "secret-album-key", kind: .square).count, 16 + 9)
    }

    func testNamesDifferByShapeAndAlbumAndAreStable() {
        let a = DownloadMotionPlan.videoName(albumKey: "a", kind: .square)
        XCTAssertEqual(a, DownloadMotionPlan.videoName(albumKey: "a", kind: .square))
        XCTAssertNotEqual(a, DownloadMotionPlan.videoName(albumKey: "a", kind: .tall))
        XCTAssertNotEqual(a, DownloadMotionPlan.videoName(albumKey: "b", kind: .square))
        // The video and its "none" note share one base name.
        XCTAssertEqual(DownloadMotionPlan.baseName(albumKey: "a", kind: .square) + ".mp4", a)
    }

    func testNoneExpiresAfterThirtyDays() {
        let marked = Date(timeIntervalSince1970: 1000)
        XCTAssertFalse(DownloadMotionPlan.noneExpired(markedAt: marked, now: marked.addingTimeInterval(29 * 24 * 3600)))
        XCTAssertTrue(DownloadMotionPlan.noneExpired(markedAt: marked, now: marked.addingTimeInterval(30 * 24 * 3600)))
    }

    // MARK: which groups need motion

    func testNextJobSkipsPlaylistsIncompleteKeptAndNone() {
        let groups = [group("p", kind: .playlist), group("inc"), group("kept"), group("none"), group("todo")]
        let job = DownloadMotionPlan.nextJob(
            groups: groups, kinds: [.square],
            isComplete: { $0.key != "inc" },
            state: { key, _ in key == "kept" ? .kept : (key == "none" ? .noneFound : .missing) },
            tried: [])
        XCTAssertEqual(job, MotionKeepJob(albumKey: "todo", artist: "A-todo", title: "T-todo", kind: .square))
    }

    func testNextJobGoesShapeByShapeAndHonoursTried() {
        let groups = [group("x")]
        let both: [MotionKind] = [.square, .tall]
        // Square is already kept, so tall is next.
        let tall = DownloadMotionPlan.nextJob(groups: groups, kinds: both, isComplete: { _ in true },
                                              state: { _, kind in kind == .square ? .kept : .missing }, tried: [])
        XCTAssertEqual(tall?.kind, .tall)
        // Tall was tried this run: nothing left.
        let none = DownloadMotionPlan.nextJob(groups: groups, kinds: both, isComplete: { _ in true },
                                              state: { _, kind in kind == .square ? .kept : .missing },
                                              tried: [DownloadMotionPlan.videoName(albumKey: "x", kind: .tall)])
        XCTAssertNil(none)
    }

    func testNextJobNilWhenNoGroups() {
        XCTAssertNil(DownloadMotionPlan.nextJob(groups: [], kinds: [.square, .tall], isComplete: { _ in true },
                                                state: { _, _ in .missing }, tried: []))
    }

    // MARK: which files to delete

    func testUnusedFilesKeepsWhatAnAlbumGroupStillWants() {
        let wanted = DownloadMotionPlan.videoName(albumKey: "a", kind: .square)
        let gone = DownloadMotionPlan.videoName(albumKey: "b", kind: .tall)
        let note = DownloadMotionPlan.noneName(albumKey: "b", kind: .square)
        let unused = DownloadMotionPlan.unusedFiles(onDisk: [wanted, gone, note, "x.part"], groups: [group("a")])
        XCTAssertEqual(Set(unused), [gone, note, "x.part"])
    }

    func testUnusedFilesTwoGroupsSameAlbumKeepsFilesUntilBothGone() {
        // Two groups naming one album (should not happen, but must not lose the video).
        let name = DownloadMotionPlan.videoName(albumKey: "a", kind: .square)
        let twin = DownloadGroup(kind: .album, key: "a", title: "x", subtitle: "y", thumb: nil, trackKeys: [], addedAt: Date())
        XCTAssertEqual(DownloadMotionPlan.unusedFiles(onDisk: [name], groups: [group("a"), twin]), [])
        XCTAssertEqual(DownloadMotionPlan.unusedFiles(onDisk: [name], groups: []), [name])
    }

    func testPlaylistGroupsWantNoMotionFiles() {
        XCTAssertTrue(DownloadMotionPlan.wantedNames(groups: [group("p", kind: .playlist)]).isEmpty)
    }

    // MARK: size

    func testTotalBytes() {
        XCTAssertEqual(DownloadMotionPlan.totalBytes([]), 0)
        XCTAssertEqual(DownloadMotionPlan.totalBytes([10, 20, 5]), 35)
    }

    // MARK: the store

    func testKeepAndFindVideo() throws {
        let store = makeStore()
        store.add(group("a"))
        XCTAssertEqual(store.motionState(albumKey: "a", kind: .square), .missing)
        XCTAssertNil(store.motionFile(albumKey: "a", kind: .square))
        XCTAssertTrue(store.keepMotion(albumKey: "a", kind: .square, copying: try video("12345")))
        XCTAssertEqual(store.motionState(albumKey: "a", kind: .square), .kept)
        let url = try XCTUnwrap(store.motionFile(albumKey: "a", kind: .square))
        XCTAssertEqual(try Data(contentsOf: url), Data("12345".utf8))
        XCTAssertNil(store.motionFile(albumKey: "a", kind: .tall))
        // The source is copied, not moved.
        XCTAssertEqual(motionFiles(store).count, 1)
    }

    func testKeepRefusedForAlbumNotDownloaded() throws {
        let store = makeStore()
        store.add(group("p", kind: .playlist))
        XCTAssertFalse(store.keepMotion(albumKey: "p", kind: .square, copying: try video()))
        XCTAssertFalse(store.keepMotion(albumKey: "zzz", kind: .square, copying: try video()))
        XCTAssertEqual(motionFiles(store), [])
    }

    func testNoneNoteAndExpiry() {
        let store = makeStore()
        store.add(group("a"))
        store.markNoMotion(albumKey: "a", kind: .tall)
        XCTAssertEqual(store.motionState(albumKey: "a", kind: .tall), .noneFound)
        XCTAssertEqual(store.motionState(albumKey: "a", kind: .square), .missing)
        let later = Date().addingTimeInterval(31 * 24 * 3600)
        XCTAssertEqual(store.motionState(albumKey: "a", kind: .tall, now: later), .missing)
        XCTAssertEqual(motionFiles(store), [])   // the old note was removed
    }

    func testRemovingGroupDeletesItsVideosOnly() throws {
        let store = makeStore()
        store.add(group("a", keys: ["1"]))
        store.add(group("b", keys: ["2"], added: 2))
        XCTAssertTrue(store.keepMotion(albumKey: "a", kind: .square, copying: try video()))
        XCTAssertTrue(store.keepMotion(albumKey: "b", kind: .square, copying: try video()))
        store.markNoMotion(albumKey: "a", kind: .tall)
        store.remove(kind: .album, key: "a")
        XCTAssertNil(store.motionFile(albumKey: "a", kind: .square))
        XCTAssertEqual(store.motionState(albumKey: "a", kind: .tall), .missing)
        XCTAssertNotNil(store.motionFile(albumKey: "b", kind: .square))
        XCTAssertEqual(motionFiles(store).count, 1)
    }

    func testRemoveAllEmptiesMotionFolder() throws {
        let store = makeStore()
        store.add(group("a"))
        XCTAssertTrue(store.keepMotion(albumKey: "a", kind: .tall, copying: try video()))
        store.removeAll()
        XCTAssertEqual(motionFiles(store), [])
        XCTAssertEqual(store.totalBytes, 0)
    }

    func testTotalBytesIncludesKeptVideos() throws {
        let store = makeStore()
        store.add(group("a"))
        XCTAssertEqual(store.totalBytes, 0)
        XCTAssertTrue(store.keepMotion(albumKey: "a", kind: .square, copying: try video("1234567")))
        XCTAssertEqual(store.totalBytes, 7)
    }

    func testLoadingDeletesLeftoversAndKeepsWantedVideos() throws {
        let folder = root.appendingPathComponent("Downloads", isDirectory: true)
        let first = DownloadStore(folder: folder)
        first.add(group("a"))
        XCTAssertTrue(first.keepMotion(albumKey: "a", kind: .square, copying: try video()))
        try Data("x".utf8).write(to: first.motionFolder.appendingPathComponent("left.part"))
        try Data("x".utf8).write(to: first.motionFolder.appendingPathComponent("stray.mp4"))
        let second = DownloadStore(folder: folder)
        XCTAssertNotNil(second.motionFile(albumKey: "a", kind: .square))
        XCTAssertEqual(motionFiles(second).count, 1)
    }
}
