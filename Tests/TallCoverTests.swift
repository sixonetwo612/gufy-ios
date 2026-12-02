import XCTest
import AVFoundation
@testable import GufyPlayer

final class TallCoverTests: XCTestCase {
    func testCentrePoseBreathes() {
        func zoom(_ t: Double) -> Double { TallCoverPath.pose(style: .centre, t: t, loop: 24).zoom }
        XCTAssertEqual(zoom(0), 1.0, accuracy: 1e-9)
        XCTAssertEqual(zoom(6), 1.03, accuracy: 1e-9)
        XCTAssertEqual(zoom(12), 1.06, accuracy: 1e-9)
        XCTAssertEqual(zoom(24), 1.0, accuracy: 1e-9)
        XCTAssertEqual(TallCoverPath.pose(style: .centre, t: 0, loop: 24).offsetX, 0, accuracy: 1e-9)
    }

    func testLeftAndRightLean() {
        func x(_ s: TallCoverStyle, _ t: Double) -> Double { TallCoverPath.pose(style: s, t: t, loop: 24).offsetX }
        XCTAssertEqual(x(.left, 12), -0.2, accuracy: 1e-9)
        XCTAssertEqual(x(.right, 12), 0.2, accuracy: 1e-9)
        XCTAssertEqual(x(.left, 6), -0.1, accuracy: 1e-9)
        XCTAssertEqual(x(.right, 6), 0.1, accuracy: 1e-9)
    }

    func testStartsStill() {
        for style in TallCoverStyle.allCases {
            let p = TallCoverPath.pose(style: style, t: 1.0 / 30, loop: 24)
            XCTAssertLessThan(abs(p.zoom - 1), 1e-4)
            XCTAssertLessThan(abs(p.offsetX), 1e-4)
        }
    }

    func testStyleIsStableAndSpreadOut() {
        // Expected values worked out with a separate FNV-1a 64-bit script.
        XCTAssertEqual(TallCoverPath.style(albumKey: "alpha-test-1"), .centre)
        XCTAssertEqual(TallCoverPath.style(albumKey: "beta-test-2"), .left)
        XCTAssertEqual(TallCoverPath.style(albumKey: "gamma-test-3"), .centre)
        let seen = Set((0..<30).map { TallCoverPath.style(albumKey: "key-\($0)") })
        XCTAssertEqual(seen.count, 3)
    }

    private func assertFrame(_ r: CGRect, _ x: Double, _ y: Double, _ w: Double, _ h: Double,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(r.minX, x, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(r.minY, y, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(r.width, w, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(r.height, h, accuracy: 1e-6, file: file, line: line)
    }

    func testFrameZoomsAndLeans() {
        let out = CGSize(width: 750, height: 1000)
        let square = CGSize(width: 1000, height: 1000)
        func pose(_ z: Double, _ x: Double) -> TallCoverPath.Pose { .init(zoom: z, offsetX: x, offsetY: 0) }
        assertFrame(TallCoverPath.frame(image: square, out: out, pose: pose(1, 0)), -125, 0, 1000, 1000)
        assertFrame(TallCoverPath.frame(image: square, out: out, pose: pose(1.06, 0)), -155, -30, 1060, 1060)
        XCTAssertEqual(TallCoverPath.frame(image: square, out: out, pose: pose(1.06, -1)).minX, 0, accuracy: 1e-9)
        let right = TallCoverPath.frame(image: square, out: out, pose: pose(1.06, 1))
        XCTAssertEqual(right.minX, -310, accuracy: 1e-9)
        XCTAssertEqual(right.minY, -30, accuracy: 1e-9)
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
