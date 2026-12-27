import XCTest
import CoreVideo
import Metal
@testable import GufyPlayer

// Leaving a screen with a moving cover drops the view while the GPU still holds its last frame.
// That frame is let go on Metal's own thread, into the texture cache the view's renderer made.
// These tests drop everything right after a commit, many times, a little later each time so that
// the drop also lands on the moment the GPU finishes. A crash here is a real one,
// but the moment is so short that the old bug got through these two loops when it was put back.
// testAFrameKeepsItsCacheAlive is the one that catches it every time.
// The caches are filled first, as after a second of video: freeing a full cache takes a while, and
// the crash (CI run 52024891219) was a frame coming back in the middle of that.
final class StackedAlphaDropTests: XCTestCase {

    private func spin(microseconds: Int) {
        let end = DispatchTime.now().uptimeNanoseconds + UInt64(microseconds) * 1000
        while DispatchTime.now().uptimeNanoseconds < end {}
    }

    // Played frames that the cache still holds on to.
    private func fill(_ renderer: StackedAlphaRenderer?, with buffers: [CVPixelBuffer]) {
        let frames = buffers.compactMap { renderer?.makeTexture(from: $0) }
        XCTAssertEqual(frames.count, buffers.count)
    }

    // The rule itself, without any timing: the cache lives until its last frame is gone.
    func testAFrameKeepsItsCacheAlive() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("No Metal device here") }
        let buffer = try StackedAlphaGPU.makeBuffer()
        weak var cache: CVMetalTextureCache?
        var frame: StackedAlphaRenderer.Frame?
        try autoreleasepool {
            let renderer = try XCTUnwrap(StackedAlphaRenderer(device: device, pixelFormat: .bgra8Unorm))
            frame = try XCTUnwrap(renderer.makeTexture(from: buffer))
            cache = renderer.cache
        }
        XCTAssertNotNil(frame)
        XCTAssertNotNil(cache, "the cache went before its last frame")
        autoreleasepool { frame = nil }
        XCTAssertNil(cache, "the cache should go with its last frame")
    }

    @MainActor
    func testDroppingTheViewRightAfterACommit() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No Metal device here") }
        let buffer = try StackedAlphaGPU.makeBuffer()
        let played = try (0..<24).map { _ in try StackedAlphaGPU.makeBuffer() }
        var drawn = 0, leaked = 0
        for i in 0..<300 {
            weak var gone: StackedAlphaUIView?
            autoreleasepool {
                let view = StackedAlphaUIView()
                view.frame = CGRect(x: 0, y: 0, width: 64, height: 64)
                view.layoutIfNeeded()
                fill(view.renderer, with: played)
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
        let played = try (0..<24).map { _ in try StackedAlphaGPU.makeBuffer() }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 64, height: 64, mipmapped: false)
        desc.usage = [.renderTarget]
        desc.storageMode = .private
        let target = try XCTUnwrap(device.makeTexture(descriptor: desc))
        for i in 0..<500 {
            try autoreleasepool {
                let renderer = try XCTUnwrap(StackedAlphaRenderer(device: device, pixelFormat: .bgra8Unorm))
                fill(renderer, with: played)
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
