import XCTest
import CoreVideo
import Metal
@testable import GufyPlayer

// Leaving a screen with a moving cover drops the view while the GPU still holds its last frame.
// That frame is let go on Metal's own thread, into the texture cache the view's renderer made.
// These tests drop everything right after a commit, many times, a little later each time so that
// the drop also lands on the moment the GPU finishes. A mistake here crashes the test app.
final class StackedAlphaDropTests: XCTestCase {

    private func spin(microseconds: Int) {
        let end = DispatchTime.now().uptimeNanoseconds + UInt64(microseconds) * 1000
        while DispatchTime.now().uptimeNanoseconds < end {}
    }

    @MainActor
    func testDroppingTheViewRightAfterACommit() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No Metal device here") }
        let buffer = try StackedAlphaGPU.makeBuffer()
        var drawn = 0, leaked = 0
        for i in 0..<300 {
            weak var gone: StackedAlphaUIView?
            autoreleasepool {
                let view = StackedAlphaUIView()
                view.frame = CGRect(x: 0, y: 0, width: 64, height: 64)
                view.layoutIfNeeded()
                if view.show(buffer) { drawn += 1 }
                gone = view
                spin(microseconds: (i % 60) * 50)     // 0 to 3 ms
            }
            if gone != nil { leaked += 1 }
        }
        print("STACKEDDROP view drawn=\(drawn) leaked=\(leaked)")
        XCTAssertEqual(drawn, 300, "every view should have sent its frame to the GPU")
        XCTAssertEqual(leaked, 0, "every view should be gone right after its frame")
    }

    func testDroppingTheRendererWithFramesInFlight() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw XCTSkip("No Metal device here")
        }
        let buffers = try (0..<3).map { _ in try StackedAlphaGPU.makeBuffer() }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 64, height: 64, mipmapped: false)
        desc.usage = [.renderTarget]
        desc.storageMode = .private
        let target = try XCTUnwrap(device.makeTexture(descriptor: desc))
        for i in 0..<500 {
            try autoreleasepool {
                let renderer = try XCTUnwrap(StackedAlphaRenderer(device: device, pixelFormat: .bgra8Unorm))
                for buffer in buffers {
                    let cmd = try XCTUnwrap(queue.makeCommandBuffer())
                    let frame = try XCTUnwrap(renderer.makeTexture(from: buffer))
                    renderer.draw(frame, shown: CGSize(width: 64, height: 64), into: target, commandBuffer: cmd, fit: true)
                    cmd.commit()
                }
                spin(microseconds: (i % 60) * 50)
            }
        }
        // Everything still in flight finishes here, so a late crash belongs to this test.
        let last = try XCTUnwrap(queue.makeCommandBuffer())
        last.commit()
        last.waitUntilCompleted()
        XCTAssertNil(last.error)
    }
}
