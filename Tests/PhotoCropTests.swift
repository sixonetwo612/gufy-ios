import XCTest
@testable import GufyPlayer

// A touch on the scaled-to-fill photo, turned into a spot in the whole photo.
final class PhotoCropTests: XCTestCase {
    private func check(_ x: CGFloat, _ y: CGFloat, view: CGSize, image: CGSize, is want: CGPoint,
                       file: StaticString = #filePath, line: UInt = #line) {
        let got = PhotoCrop.unit(CGPoint(x: x, y: y), view: view, image: image)
        XCTAssertEqual(got.x, want.x, accuracy: 0.0001, file: file, line: line)
        XCTAssertEqual(got.y, want.y, accuracy: 0.0001, file: file, line: line)
    }

    // A tall picture in a wide box: 400x400 view, 100x200 photo, drawn 400x800 with 200 cut off top and bottom.
    func testCutTopAndBottom() {
        let view = CGSize(width: 400, height: 400), image = CGSize(width: 100, height: 200)
        check(0, 0, view: view, image: image, is: CGPoint(x: 0, y: 0.25))
        check(200, 200, view: view, image: image, is: CGPoint(x: 0.5, y: 0.5))
        check(400, 400, view: view, image: image, is: CGPoint(x: 1, y: 0.75))
    }

    // A wide picture: 200x100 view, 400x100 photo, drawn 400x100 with 100 cut off each side.
    func testCutLeftAndRight() {
        let view = CGSize(width: 200, height: 100), image = CGSize(width: 400, height: 100)
        check(0, 0, view: view, image: image, is: CGPoint(x: 0.25, y: 0))
        check(200, 100, view: view, image: image, is: CGPoint(x: 0.75, y: 1))
    }

    func testOutsideAndEmptyStayInside() {
        let view = CGSize(width: 100, height: 100)
        check(-50, 500, view: view, image: view, is: CGPoint(x: 0, y: 1))
        check(10, 10, view: view, image: .zero, is: CGPoint(x: 0.5, y: 0.5))
    }

    func testRingGoesBackToTheTouch() {
        let view = CGSize(width: 390, height: 300), image = CGSize(width: 1200, height: 1600)
        let back = PhotoCrop.point(PhotoCrop.unit(CGPoint(x: 70, y: 40), view: view, image: image),
                                   view: view, image: image)
        XCTAssertEqual(back.x, 70, accuracy: 0.0001)
        XCTAssertEqual(back.y, 40, accuracy: 0.0001)
    }

    // The bytes read from a picture run from the top left, 64 wide.
    func testPixelsRunFromTheTop() throws {
        let size = CGSize(width: 64, height: 32)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 16))
        }
        let buffer = try XCTUnwrap(PhotoSound.pixels(try XCTUnwrap(image.cgImage)))
        XCTAssertEqual([buffer.width, buffer.height, buffer.rgba.count], [64, 32, 64 * 32 * 4])
        XCTAssertGreaterThan(buffer.rgba[0], 240)
        XCTAssertLessThan(buffer.rgba[31 * 64 * 4], 15)
    }
}
