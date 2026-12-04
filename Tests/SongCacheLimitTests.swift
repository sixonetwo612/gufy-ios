import XCTest
@testable import GufyPlayer

final class SongCacheLimitTests: XCTestCase {
    private var folder: URL!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("songcache-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    // Writes a 600-byte file whose modification date is `age` seconds ago.
    private func write(_ name: String, age: TimeInterval) {
        let url = folder.appendingPathComponent(name)
        try? Data(repeating: 1, count: 600).write(to: url)
        try? FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: url.path)
    }

    private func names() -> Set<String> {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return Set(files)
    }

    func testTrimKeepsNewestThenBiggerLimitDeletesNothing() {
        let cache = SongCache(folder: folder, limit: 1000)
        write("a.mp3", age: 300)
        write("b.mp3", age: 200)
        write("c.mp3", age: 100)
        XCTAssertEqual(cache.trim(protecting: []), 600)
        XCTAssertEqual(names(), ["c.mp3"])

        cache.limit = 5000
        XCTAssertEqual(cache.limit, 5000)
        write("d.mp3", age: 50)
        write("e.mp3", age: 40)
        XCTAssertEqual(cache.trim(protecting: []), 1800)
        XCTAssertEqual(names().count, 3)
    }

    func testProtectedKeyIsNeverDeleted() {
        let cache = SongCache(folder: folder, limit: 1000)
        write("old.mp3", age: 300)   // the oldest, but protected
        write("mid.mp3", age: 200)
        write("new.mp3", age: 100)
        let size = cache.trim(protecting: ["old"])
        XCTAssertEqual(size, 600)
        XCTAssertTrue(names().contains("old.mp3"))
        XCTAssertEqual(names().count, 1)
    }
}
