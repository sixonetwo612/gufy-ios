import XCTest
@testable import GufyPlayer

// Batch 9e: BeatGrid is written in the contract and runs now.
final class BeatGridTests: XCTestCase {
    // Beats every 0.5 s from 0.5 to 10.0 (20 beats), bar lines every 2 s from 0.5.
    private let grid = BeatGrid(beats: (0..<20).map { 0.5 + 0.5 * Double($0) }, downbeats: [0.5, 2.5, 4.5, 6.5, 8.5])

    func testBeatIndexAndNext() {
        XCTAssertNil(grid.beatIndex(at: 0.4))
        XCTAssertEqual(grid.beatIndex(at: 0.5), 0)
        XCTAssertEqual(grid.beatIndex(at: 1.74), 2)
        XCTAssertEqual(grid.beatIndex(at: 50), 19)
        XCTAssertNil(grid.beatIndex(at: .nan))
        XCTAssertEqual(grid.nextBeat(after: 1.5), 2.0)
        XCTAssertEqual(grid.nextBeat(after: 1.49), 1.5)
        XCTAssertNil(grid.nextBeat(after: 10.0))
        XCTAssertEqual(grid.nextDownbeat(after: 2.5), 4.5)
        XCTAssertNil(grid.nextDownbeat(after: 8.5))
        XCTAssertTrue(grid.isUsable)
        XCTAssertFalse(BeatGrid(beats: [1, 2, 3], downbeats: [1, 3]).isUsable)
    }

    func testBar() {
        XCTAssertNil(grid.bar(at: 0.2))
        XCTAssertEqual(grid.bar(at: 3.0)?.start, 2.5)
        XCTAssertEqual(grid.bar(at: 3.0)?.end, 4.5)
        XCTAssertEqual(grid.bar(at: 2.5)?.start, 2.5)
        XCTAssertEqual(grid.bar(at: 9.0)?.start, 8.5)
        XCTAssertEqual(grid.bar(at: 9.0)?.end, 10.5)   // last bar: median bar length 2.0
        XCTAssertNil(BeatGrid(beats: [1, 2], downbeats: [1]).bar(at: 1.5))
    }

    func testJumpKeepsPlaceInBeat() {
        XCTAssertEqual(grid.jump(from: 1.6, beats: 1)!, 2.1, accuracy: 1e-9)
        XCTAssertEqual(grid.jump(from: 1.6, beats: -1)!, 1.1, accuracy: 1e-9)
        XCTAssertEqual(grid.jump(from: 1.6, beats: 0)!, 1.6, accuracy: 1e-9)
        XCTAssertNil(grid.jump(from: 0.6, beats: -2))
        XCTAssertNil(grid.jump(from: 0.2, beats: 1))
        XCTAssertNil(grid.jump(from: 9.0, beats: 5))
        XCTAssertEqual(grid.jump(from: 9.9, beats: 1)!, 10.4, accuracy: 1e-9)   // last beat: median 0.5
    }

    func testJumpBars() {
        XCTAssertEqual(grid.jump(from: 3.0, bars: 1)!, 5.0, accuracy: 1e-9)
        XCTAssertEqual(grid.jump(from: 3.0, bars: -1)!, 1.0, accuracy: 1e-9)
        XCTAssertNil(grid.jump(from: 3.0, bars: -2))
        XCTAssertNil(grid.jump(from: 3.0, bars: 4))
    }

    func testSanitized() {
        let g = BeatGrid(beats: [1.0, .nan, 0.5, 0.5, -1, .infinity], downbeats: [2, 1, 1]).sanitized()
        XCTAssertEqual(g.beats, [0.5, 1.0])
        XCTAssertEqual(g.downbeats, [1, 2])
    }

    func testFromMap() {
        let map = SongMap(duration: 7.0, tempo: .init(bpm: 120, steady: 0.9), energy: [0.2, 0.5, 1.0], energyStarts: [0.5, 2.5, 4.5])
        let g = BeatGrid.fromMap(map)!
        XCTAssertEqual(g.beats, [0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0, 4.5, 5.0, 5.5, 6.0])
        XCTAssertEqual(g.downbeats, [0.5, 2.5, 4.5])
        let short = SongMap(duration: 5.2, energy: [0.2, 0.5, 1.0], energyStarts: [0.5, 2.5, 4.5])
        XCTAssertEqual(BeatGrid.fromMap(short)!.beats.count, 10)
        XCTAssertNil(BeatGrid.fromMap(SongMap(duration: 7, energy: [0.2, 0.5])))
        XCTAssertNil(BeatGrid.fromMap(SongMap(duration: 7, energy: [0.2], energyStarts: [0.5])))
    }

    func testEven() {
        let g = BeatGrid.even(bpm: 120, duration: 3, offset: 0.5)
        XCTAssertEqual(g.beats, [0.5, 1.0, 1.5, 2.0, 2.5])
        XCTAssertEqual(g.downbeats, [0.5, 2.5])
        XCTAssertEqual(BeatGrid.even(bpm: 0, duration: 3).beats, [])
    }

    func testDecodesServerBeatsFile() throws {
        let g = try JSONDecoder().decode(BeatGrid.self, from: Data(#"{"beats":[0.5,1.0],"downbeats":[0.5]}"#.utf8))
        XCTAssertEqual(g.beats, [0.5, 1.0])
        XCTAssertEqual(g.downbeats, [0.5])
    }

    func testTakeListNewestFirstAndCapped() {
        func take(_ id: String) -> Take {
            Take(id: id, trackKey: "t", title: "T", artist: "A", songStart: 0, length: 10, offset: 0.02, created: 0)
        }
        var list = TakeList()
        XCTAssertEqual(list.add(take("1")), [])
        list.add(take("2"))
        list.add(take("1"))    // same id again: moves to the front, no copy
        XCTAssertEqual(list.items.map(\.id), ["1", "2"])
        for i in 3...51 { list.add(take("\(i)")) }
        XCTAssertEqual(list.items.count, 50)
        XCTAssertEqual(list.add(take("52")), ["1"])   // "2" already went when 51 came
        XCTAssertEqual(list.items.first?.id, "52")
        list.remove(id: "52")
        XCTAssertEqual(list.items.first?.id, "51")
    }
}
