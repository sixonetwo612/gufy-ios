import XCTest
@testable import GufyPlayer

final class MotionCacheTests: XCTestCase {
    // A clock the tests move by hand.
    private final class Clock {
        var date = Date(timeIntervalSince1970: 1_800_000_000)
    }

    private var folder: URL!
    private let clock = Clock()

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("motion-test-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func makeCache(maxBytes: Int = 300 * 1024 * 1024) -> MotionCache {
        let clock = self.clock
        return MotionCache(folder: folder, maxBytes: maxBytes, now: { clock.date })
    }

    @discardableResult
    private func put(_ cache: MotionCache, album: String, bytes: Int = 6, kind: MotionKind = .tall) -> URL? {
        let temp = cache.newTempFile()
        FileManager.default.createFile(atPath: temp.path, contents: Data(count: bytes))
        return cache.store(movedFrom: temp, albumKey: album, kind: kind)
    }

    func testUnknownThenStoredThenHit() {
        let cache = makeCache()
        XCTAssertEqual(cache.lookup(albumKey: "a", kind: .tall), .unknown)
        let url = put(cache, album: "a")
        XCTAssertNotNil(url)
        XCTAssertEqual(cache.lookup(albumKey: "a", kind: .tall), .file(url!))
        // The other shape of the same album is a separate entry.
        XCTAssertEqual(cache.lookup(albumKey: "a", kind: .square), .unknown)
    }

    func testNoneIsRememberedFor30DaysThenAskedAgain() {
        let cache = makeCache()
        cache.storeNone(albumKey: "a", kind: .tall)
        XCTAssertEqual(cache.lookup(albumKey: "a", kind: .tall), .noMotion)
        clock.date.addTimeInterval(29 * 24 * 3600)
        XCTAssertEqual(cache.lookup(albumKey: "a", kind: .tall), .noMotion)
        clock.date.addTimeInterval(2 * 24 * 3600)
        XCTAssertEqual(cache.lookup(albumKey: "a", kind: .tall), .unknown)
    }

    func testOldestVideosAreDeletedFirstAndAUsedOneIsKept() {
        let cache = makeCache(maxBytes: 14)
        put(cache, album: "a")
        clock.date.addTimeInterval(10)
        put(cache, album: "b")
        clock.date.addTimeInterval(10)
        // Using "a" makes it newer than "b".
        XCTAssertNotEqual(cache.lookup(albumKey: "a", kind: .tall), .unknown)
        clock.date.addTimeInterval(10)
        put(cache, album: "c")
        XCTAssertEqual(cache.lookup(albumKey: "b", kind: .tall), .unknown, "the least recently used one went")
        XCTAssertNotEqual(cache.lookup(albumKey: "a", kind: .tall), .unknown)
        XCTAssertNotEqual(cache.lookup(albumKey: "c", kind: .tall), .unknown)
        XCTAssertLessThanOrEqual(cache.totalBytes(), 14)
    }

    func testTheJustStoredVideoIsNeverTheOneEvicted() {
        let cache = makeCache(maxBytes: 4)
        let url = put(cache, album: "big", bytes: 6)
        XCTAssertNotNil(url)
        XCTAssertEqual(cache.lookup(albumKey: "big", kind: .tall), .file(url!))
    }

    func testHalfFinishedDownloadsAreRemovedAtStart() {
        let cache = makeCache()
        let leftover = cache.newTempFile()
        FileManager.default.createFile(atPath: leftover.path, contents: Data(count: 3))
        _ = makeCache()
        XCTAssertFalse(FileManager.default.fileExists(atPath: leftover.path))
    }

    func testNoneMarkersFromEarlierBuildsAreIgnoredAndRemoved() {
        let cache = makeCache()
        let old = folder.appendingPathComponent(cache.name(albumKey: "a", kind: .tall) + ".none")
        FileManager.default.createFile(atPath: old.path, contents: Data())
        let fresh = makeCache()
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertEqual(fresh.lookup(albumKey: "a", kind: .tall), .unknown)
    }
}
