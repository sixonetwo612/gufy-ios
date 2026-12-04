import XCTest
@testable import GufyPlayer

// How many songs are kept ready, and when the cache may grow.
final class SongsAheadTests: XCTestCase {
    func testCount() {
        XCTAssertEqual(SongsAhead.count(stored: 25, constrained: true), 2)
        XCTAssertEqual(SongsAhead.count(stored: 7, constrained: false), 5)
        XCTAssertEqual(SongsAhead.count(stored: nil, constrained: false), 5)
        XCTAssertEqual(SongsAhead.count(stored: 10, constrained: false), 10)
        XCTAssertEqual(SongsAhead.count(stored: 2, constrained: false), 2)
        XCTAssertEqual(SongsAhead.count(stored: nil, constrained: true), 2)
    }

    func testCacheLimit() {
        XCTAssertEqual(SongsAhead.cacheLimit(count: 25), 2_000_000_000)
        XCTAssertEqual(SongsAhead.cacheLimit(count: 2), 1_000_000_000)
        XCTAssertEqual(SongsAhead.cacheLimit(count: 5), 1_000_000_000)
        XCTAssertEqual(SongsAhead.cacheLimit(count: 10), 1_000_000_000)
    }

    func testMayFetch() {
        XCTAssertTrue(SongsAhead.mayFetch(position: 0, cacheBytes: 5_000_000_000, limit: 1_000_000_000, freeBytes: 0))
        XCTAssertTrue(SongsAhead.mayFetch(position: 3, cacheBytes: 500_000_000, limit: 1_000_000_000, freeBytes: 3_000_000_000))
        XCTAssertFalse(SongsAhead.mayFetch(position: 3, cacheBytes: 1_000_000_000, limit: 1_000_000_000, freeBytes: 3_000_000_000))
        XCTAssertFalse(SongsAhead.mayFetch(position: 3, cacheBytes: 0, limit: 1_000_000_000, freeBytes: 1_999_999_999))
        XCTAssertTrue(SongsAhead.mayFetch(position: 2, cacheBytes: 5_000_000_000, limit: 1_000_000_000, freeBytes: 0))
    }

    func testStopReason() {
        XCTAssertEqual(SongsAhead.stopReason(cacheBytes: 1_000_000_000, limit: 1_000_000_000), "cache full")
        XCTAssertEqual(SongsAhead.stopReason(cacheBytes: 500, limit: 1_000_000_000), "disk low")
    }
}
