import XCTest
@testable import GufyPlayer

final class NowPlayingLookTests: XCTestCase {
    func testBackgroundSettingNames() {
        XCTAssertEqual(NowPlayingBackground.resolve("black"), .black)
        XCTAssertEqual(NowPlayingBackground.resolve("blur"), .blur)
        XCTAssertEqual(NowPlayingBackground.resolve(""), .blur)
        XCTAssertEqual(NowPlayingBackground.resolve("pink"), .blur)
    }

    func testBarsAverageTheNumbersTheyCover() {
        // 4 numbers into 2 bars: (0 + 1) / 2 and (0.5 + 0.5) / 2.
        XCTAssertEqual(SongShape.bars(energy: [0, 1, 0.5, 0.5], count: 2), [0.5, 0.5])
    }

    func testBarsStretchWhenThereAreFewerNumbersThanBars() {
        XCTAssertEqual(SongShape.bars(energy: [0.2, 0.8], count: 4), [0.2, 0.2, 0.8, 0.8])
    }

    func testBarsCleanUpBadNumbers() {
        XCTAssertEqual(SongShape.bars(energy: [2, -1, .nan, 0.5], count: 4), [1, 0, 0, 0.5])
        XCTAssertEqual(SongShape.bars(energy: [], count: 3), [0, 0, 0])
        XCTAssertEqual(SongShape.bars(energy: [0.5], count: 0), [])
    }

    func testLevelsNeedAMapForThisSongOfTheRightLength() {
        let map = SongMap(duration: 200, energy: [0.1, 0.9])
        XCTAssertEqual(SongShape.levels(map: map, mapIsForThisSong: true, playerDuration: 201), [0.1, 0.9])
        XCTAssertNil(SongShape.levels(map: map, mapIsForThisSong: false, playerDuration: 200))
        XCTAssertNil(SongShape.levels(map: map, mapIsForThisSong: true, playerDuration: 230))
        XCTAssertNil(SongShape.levels(map: nil, mapIsForThisSong: true, playerDuration: 200))
        XCTAssertNil(SongShape.levels(map: SongMap(duration: 200), mapIsForThisSong: true, playerDuration: 200))
    }
}
