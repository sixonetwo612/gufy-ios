import XCTest
@testable import GufyPlayer

// Batch 9d: MomentMath.window, bar and MomentList are written in the contract and run now.
final class MomentMathTests: XCTestCase {
    func testWindow() {
        func w(_ p: Double, _ d: Double) -> [Double]? { MomentMath.window(position: p, duration: d).map { [$0.start, $0.length] } }
        XCTAssertEqual(w(60, 200), [48, 15])
        XCTAssertEqual(w(5, 200), [0, 15])
        XCTAssertEqual(w(199, 200), [185, 15])
        XCTAssertEqual(w(8, 10), [0, 10])
        XCTAssertEqual(w(60.04, 200), [48, 15])
        XCTAssertEqual(w(60.06, 200), [48.1, 15])
        XCTAssertNil(w(1, 2))
        XCTAssertNil(w(10, .nan))
        XCTAssertNil(w(10, .infinity))
    }

    func testBar() {
        XCTAssertEqual(MomentMath.bar(forHz: 60), 0)
        XCTAssertEqual(MomentMath.bar(forHz: 30), 0)
        XCTAssertEqual(MomentMath.bar(forHz: 1000), 12)
        XCTAssertEqual(MomentMath.bar(forHz: 12_000), 23)
        XCTAssertEqual(MomentMath.bar(forHz: 20_000), 23)
    }

    private func moment(_ id: String, _ track: String, _ start: Double) -> Moment {
        Moment(id: id, trackKey: track, title: "T", artist: "A", album: "B", albumKey: "b", start: start, length: 15, created: 0)
    }

    func testListNewestFirstAndNearDuplicatesReplaced() {
        var list = MomentList()
        list.add(moment("1", "s", 10))
        list.add(moment("2", "t", 10))
        list.add(moment("3", "s", 12.5))   // same song, within 3 s of "1": replaces it
        XCTAssertEqual(list.items.map(\.id), ["3", "2"])
        list.add(moment("4", "s", 40))
        XCTAssertEqual(list.items.map(\.id), ["4", "3", "2"])
        list.remove(id: "3")
        XCTAssertEqual(list.items.map(\.id), ["4", "2"])
    }

    func testListCap() {
        var list = MomentList()
        for i in 0..<(MomentList.cap + 5) { list.add(moment("\(i)", "s", Double(i) * 10)) }
        XCTAssertEqual(list.items.count, MomentList.cap)
        XCTAssertEqual(list.items.first?.id, "\(MomentList.cap + 4)")
        XCTAssertEqual(list.items.last?.id, "5")
    }

    func testListDecodes() throws {
        var list = MomentList()
        list.add(moment("1", "s", 10))
        let back = try JSONDecoder().decode(MomentList.self, from: JSONEncoder().encode(list))
        XCTAssertEqual(back, list)
    }
}

// Batch 9d, B3: pins MomentMath.levels. Skipped until B3 builds it (remove the skip line in setUpWithError).
final class MomentLevelsTests: XCTestCase {
    override func setUpWithError() throws {
        throw XCTSkip("9d B3: MomentMath.levels not built yet")
    }

    private func sine(hz: Double, seconds: Double, rate: Double = 44_100, amp: Float = 1) -> [Float] {
        (0..<Int(seconds * rate)).map { amp * Float(sin(2 * Double.pi * hz * Double($0) / rate)) }
    }

    func testFrameCount() {
        XCTAssertEqual(MomentMath.levels(samples: [Float](repeating: 0, count: 44_100), sampleRate: 44_100).count, 30)
        XCTAssertEqual(MomentMath.levels(samples: [Float](repeating: 0, count: 44_099), sampleRate: 44_100).count, 29)
        XCTAssertEqual(MomentMath.levels(samples: [Float](repeating: 0, count: 1000), sampleRate: 44_100).count, 0)
        XCTAssertEqual(MomentMath.levels(samples: [Float](repeating: 0, count: 1000), sampleRate: 0).count, 0)
        XCTAssertEqual(MomentMath.levels(samples: [Float](repeating: 0, count: 48_000 * 2), sampleRate: 48_000).count, 60)
    }

    func testSilenceIsFlat() {
        let rows = MomentMath.levels(samples: [Float](repeating: 0, count: 44_100), sampleRate: 44_100)
        XCTAssertTrue(rows.allSatisfy { $0.count == MomentMath.bars && $0.allSatisfy { $0 == 0 } })
    }

    func testSineLightsItsBar() {
        let rows = MomentMath.levels(samples: sine(hz: 1000, seconds: 1), sampleRate: 44_100)
        let expected = MomentMath.bar(forHz: 1000)
        for row in rows {
            let top = row.indices.max { row[$0] < row[$1] }
            XCTAssertEqual(top, expected)
            XCTAssertGreaterThan(row[expected], 0.8)
        }
    }

    func testValuesInRangeAndBarsFall() {
        var samples = sine(hz: 200, seconds: 0.5)
        samples += [Float](repeating: 0, count: 22_050)
        let rows = MomentMath.levels(samples: samples, sampleRate: 44_100, fps: 30, bars: 16)
        XCTAssertEqual(rows.count, 30)
        XCTAssertTrue(rows.allSatisfy { $0.count == 16 && $0.allSatisfy { (0...1).contains($0) } })
        let b = MomentMath.bar(forHz: 200, bars: 16)
        // After the sound stops, the bar falls by at most 15% a frame (never jumps to 0).
        for f in 17..<30 { XCTAssertGreaterThanOrEqual(rows[f][b], rows[f - 1][b] * MomentMath.fallPerFrame - 1e-6) }
        XCTAssertLessThan(rows[29][b], rows[15][b])
    }
}
