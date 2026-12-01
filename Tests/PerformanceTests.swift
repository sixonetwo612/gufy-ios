import XCTest
@testable import GufyPlayer

// Speed checks on a made-up library of 20,000 songs. They print timings to the log, and
// fail only when something is wildly slow (so a slow runner does not cause false alarms).
final class PerformanceTests: XCTestCase {
    private let library = FakeLibrary.big(count: 20_000)

    func testBuildingTheIndex() {
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            _ = LibraryIndex(library: library)
        }
    }

    func testSearch() {
        let index = LibraryIndex(library: library)
        measure(metrics: [XCTClockMetric(), XCTCPUMetric()]) {
            let results = index.search("song 19")
            XCTAssertFalse(results.tracks.isEmpty)
        }
    }

    func testStartingQueueAndShuffle() {
        let tracks = library.tracks
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            var queue = PlayQueue.start(tracks: tracks, from: 10_000, shuffle: false)
            queue.setShuffle(true)
            queue.next()
            XCTAssertEqual(queue.items.count, 20_000)
        }
    }

    func testSkippingThroughTheQueue() {
        var queue = PlayQueue.start(tracks: library.tracks, from: 0, shuffle: false)
        measure {
            for _ in 0..<1_000 {
                queue.next()
                _ = queue.songsToFetch(count: 2)
            }
        }
    }

    func testSpeedLimitsAreSane() {
        let started = Date()
        let index = LibraryIndex(library: library)
        _ = index.search("song 19")
        var queue = PlayQueue.start(tracks: library.tracks, from: 5, shuffle: true)
        queue.next()
        let seconds = Date().timeIntervalSince(started)
        Log.shared.write("perf: index+search+queue on 20000 songs took \(Int(seconds * 1000)) ms")
        XCTAssertLessThan(seconds, 15)
    }
}
