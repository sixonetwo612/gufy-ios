import UIKit
import XCTest
@testable import GufyPlayer

// The looks grow with the text size setting up to XXXL and no further.
final class SkinTextScaleTests: XCTestCase {
    func testGrowsUpToTheLimit() {
        let normal = SkinTextScale.scaled(16, category: .large)
        let biggest = SkinTextScale.scaled(16, category: .extraExtraExtraLarge)
        XCTAssertEqual(normal, 16, accuracy: 0.01)
        XCTAssertGreaterThan(biggest, normal)
    }

    func testAccessibilitySizesStayAtTheLimit() {
        let biggest = SkinTextScale.scaled(16, category: .extraExtraExtraLarge)
        for category: UIContentSizeCategory in [.accessibilityMedium, .accessibilityLarge, .accessibilityExtraLarge,
                                                .accessibilityExtraExtraLarge, .accessibilityExtraExtraExtraLarge] {
            XCTAssertEqual(SkinTextScale.scaled(16, category: category), biggest, accuracy: 0.01)
        }
    }

    func testSmallerSizesStillShrink() {
        XCTAssertLessThan(SkinTextScale.scaled(16, category: .extraSmall), 16)
    }
}
