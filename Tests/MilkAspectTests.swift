import XCTest
@testable import GufyPlayer

// Milk on tall and wide screens: circles stay round and the "distance from the middle" reaches 1 in the corners
// whatever the picture's shape.
final class MilkAspectTests: XCTestCase {
    private let tol: Float = 1e-4

    // The most a disc reaches across and up, measured in the picture's own units (height = 2).
    private func reach(aspect: Float) -> (across: Float, up: Float) {
        let f = MilkFrame()
        f.aspect = aspect
        let white = SIMD3<Float>(1, 1, 1)
        f.disc(0, 0, 0.5, 64, 0, white, 1, white, 1, true)
        var across: Float = 0
        var up: Float = 0
        for v in f.draw.additive {
            across = max(across, abs(v.pos.x) * aspect)
            up = max(up, abs(v.pos.y))
        }
        return (across, up)
    }

    func testDiscIsRoundOnATallScreen() {
        let r = reach(aspect: 0.46)
        XCTAssertEqual(r.across, 0.5, accuracy: tol)
        XCTAssertEqual(r.up, 0.5, accuracy: tol)
    }

    func testDiscIsRoundOnAWideScreen() {
        let r = reach(aspect: 16.0 / 9.0)
        XCTAssertEqual(r.across, 0.5, accuracy: tol)
        XCTAssertEqual(r.up, 0.5, accuracy: tol)
    }

    func testShapeIsRatioOfAspectNumbers() {
        // The engine sends aspect x = 1 and aspect y = height / width.
        XCTAssertEqual(MilkAspect.shape(aspectX: 1, aspectY: 9.0 / 16.0), 16.0 / 9.0, accuracy: tol)
        XCTAssertEqual(MilkAspect.shape(aspectX: 1, aspectY: 2.0), 0.5, accuracy: tol)
    }

    func testWarpRadiusIsOneInTheCornersForAnyShape() {
        for aspect: Float in [0.46, 1, 16.0 / 9.0] {
            XCTAssertEqual(MilkAspect.warpRadius(x: aspect, y: 1, aspect: aspect), 1, accuracy: tol, "corner at \(aspect)")
            XCTAssertEqual(MilkAspect.warpRadius(x: 0, y: 0, aspect: aspect), 0, accuracy: tol)
        }
        // At 16:9 it is the same number the shader used before: 1 / sqrt(16/9 squared + 1) per unit up.
        XCTAssertEqual(MilkAspect.warpRadius(x: 0, y: 1, aspect: 16.0 / 9.0), 0.49614, accuracy: 1e-4)
    }

    func testPictureSizeFollowsTheShape() {
        let medium = MilkQuality.medium
        XCTAssertEqual(medium.size(aspect: 9.0 / 16.0).width, 360)
        XCTAssertEqual(medium.size(aspect: 9.0 / 16.0).height, 640)
        XCTAssertEqual(medium.size(aspect: 16.0 / 9.0).width, 640)
        XCTAssertEqual(medium.size(aspect: 16.0 / 9.0).height, 360)
        XCTAssertEqual(MilkQuality.low.size(aspect: 1).width, 480)
    }
}
