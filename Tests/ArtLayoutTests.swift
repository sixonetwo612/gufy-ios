import XCTest
@testable import GufyPlayer

/// Where the banner figure and the name logo go (ART.md: nothing warps, logos never cut off).
final class ArtLayoutTests: XCTestCase {
    func testFigureSitsFlushRightAtZero() {
        let frame = ArtLayout.figureFrame(bannerSize: CGSize(width: 400, height: 200), figureAspect: 1, artRight: 0)
        XCTAssertEqual(frame.width, 200, accuracy: 0.01)
        XCTAssertEqual(frame.height, 200, accuracy: 0.01)
        XCTAssertEqual(frame.maxX, 400, accuracy: 0.01)
    }

    func testFigureInTheMiddleAtHalf() {
        let frame = ArtLayout.figureFrame(bannerSize: CGSize(width: 400, height: 200), figureAspect: 1, artRight: 0.5)
        XCTAssertEqual(frame.minX, 100, accuracy: 0.01)
    }

    func testFigureFlushLeftAtOne() {
        let frame = ArtLayout.figureFrame(bannerSize: CGSize(width: 400, height: 200), figureAspect: 1, artRight: 1)
        XCTAssertEqual(frame.minX, 0, accuracy: 0.01)
    }

    func testFigureOutOfRangeValueIsClamped() {
        XCTAssertEqual(ArtLayout.figureX(bannerWidth: 400, figureWidth: 200, artRight: 7), 0, accuracy: 0.01)
        XCTAssertEqual(ArtLayout.figureX(bannerWidth: 400, figureWidth: 200, artRight: -3), 200, accuracy: 0.01)
    }

    func testFigureWiderThanBannerShrinksToFit() {
        // A 4:1 figure in a 2:1 banner: limited by the width.
        let frame = ArtLayout.figureFrame(bannerSize: CGSize(width: 400, height: 200), figureAspect: 4, artRight: 0)
        XCTAssertEqual(frame.width, 400, accuracy: 0.01)
        XCTAssertEqual(frame.height, 100, accuracy: 0.01)
        XCTAssertEqual(frame.minY, 50, accuracy: 0.01)
    }

    func testFitNeverExceedsBoxAndKeepsAspect() {
        let boxes = [CGSize(width: 312, height: 90), CGSize(width: 90, height: 312), CGSize(width: 100, height: 100)]
        for aspect in [0.25, 1.0, 4.0, 9.5] {
            for box in boxes {
                let size = ArtLayout.fit(aspect: aspect, in: box)
                XCTAssertLessThanOrEqual(size.width, box.width + 0.001)
                XCTAssertLessThanOrEqual(size.height, box.height + 0.001)
                XCTAssertEqual(Double(size.width / size.height), aspect, accuracy: 0.001)
            }
        }
    }

    func testFitGivesZeroForBadInput() {
        XCTAssertEqual(ArtLayout.fit(aspect: 0, in: CGSize(width: 10, height: 10)), .zero)
        XCTAssertEqual(ArtLayout.fit(aspect: 2, in: .zero), .zero)
    }
}
