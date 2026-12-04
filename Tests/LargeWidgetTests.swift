import XCTest
@testable import GufyPlayer

final class LargeWidgetTests: XCTestCase {
    // The large widget shows three recent songs and the first mix; the sample must have them.
    func testSampleFillsLargeWidget() {
        let sample = WidgetSnapshot.sample
        XCTAssertGreaterThanOrEqual(sample.recent.count, 3)
        XCTAssertNotNil(sample.topMixName)
        XCTAssertNotNil(sample.current)
    }

    // The snapshot never keeps more recent songs than the widget has room to think about.
    func testRecentStaysAtFour() {
        var snap = WidgetSnapshot.empty
        for number in 0..<10 {
            let song = WidgetSong(id: "s\(number)", title: "t", artist: "a", album: "b", coverFile: nil, tint: nil)
            snap = snap.startingSong(song, isPlaying: true)
        }
        XCTAssertEqual(snap.recent.count, 4)
        XCTAssertEqual(snap.recent.first?.id, "s8")
    }
}
