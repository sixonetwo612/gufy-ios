import XCTest
import AVFoundation
@testable import GufyPlayer

final class TallCoverTests: XCTestCase {
    func testOffsetFollowsASlowSwing() {
        XCTAssertEqual(TallCoverPath.offset(t: 0, loop: 24), 0, accuracy: 1e-9)
        XCTAssertEqual(TallCoverPath.offset(t: 6, loop: 24), -1, accuracy: 1e-9)
        XCTAssertEqual(TallCoverPath.offset(t: 12, loop: 24), 0, accuracy: 1e-9)
        XCTAssertEqual(TallCoverPath.offset(t: 18, loop: 24), 1, accuracy: 1e-9)
        XCTAssertEqual(TallCoverPath.offset(t: 24, loop: 24), 0, accuracy: 1e-9)
    }

    private func assertFrame(_ r: CGRect, _ x: Double, _ y: Double, _ w: Double, _ h: Double,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(r.minX, x, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(r.minY, y, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(r.width, w, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(r.height, h, accuracy: 1e-6, file: file, line: line)
    }

    func testFrameFillsTheOutputAndPansSideways() {
        let out = CGSize(width: 300, height: 400)
        let square = CGSize(width: 1000, height: 1000)
        assertFrame(TallCoverPath.frame(image: square, out: out, offset: 0), -50, 0, 400, 400)
        assertFrame(TallCoverPath.frame(image: square, out: out, offset: -1), 0, 0, 400, 400)
        assertFrame(TallCoverPath.frame(image: square, out: out, offset: 1), -100, 0, 400, 400)
        assertFrame(TallCoverPath.frame(image: CGSize(width: 2000, height: 1000), out: out, offset: 0), -250, 0, 800, 400)
        // A picture taller than the output does not pan.
        let tall = CGSize(width: 1000, height: 2000)
        assertFrame(TallCoverPath.frame(image: tall, out: out, offset: 0.7), 0, -100, 300, 600)
        assertFrame(TallCoverPath.frame(image: tall, out: out, offset: -1), 0, -100, 300, 600)
    }

    func testClipIsMadeOnceAndReused() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tallcover-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let maker = TallCoverMaker(folder: dir, loop: 2, fps: 10)

        let still = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }

        guard let first = await maker.file(albumKey: "album-a", still: still, width: 120) else {
            return XCTFail("no clip was made")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
        XCTAssertEqual(maker.madeCount, 1)

        let asset = AVURLAsset(url: first)
        let track = try await asset.loadTracks(withMediaType: .video).first
        let size = try await XCTUnwrap(track).load(.naturalSize)
        XCTAssertEqual(size.width, 120, accuracy: 0.5)
        XCTAssertEqual(size.height, 160, accuracy: 0.5)
        let seconds = try await asset.load(.duration).seconds
        XCTAssertEqual(seconds, 2.0, accuracy: 0.15)

        let second = await maker.file(albumKey: "album-a", still: still, width: 120)
        XCTAssertEqual(second, first)
        XCTAssertEqual(maker.madeCount, 1)
    }
}
