import XCTest
import CoreVideo
import Metal
@testable import GufyPlayer

// Helpers shared by the stacked-alpha GPU tests.
enum StackedAlphaGPU {
    struct Px { let r: Int, g: Int, b: Int, a: Int }

    // Draws a stacked frame into a fresh target and returns a pixel reader (column, row), row 0 = top.
    static func render(_ buffer: CVPixelBuffer, shown: CGSize, width: Int, height: Int, fit: Bool) throws -> (Int, Int) -> Px {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw XCTSkip("No Metal device here")
        }
        let renderer = try XCTUnwrap(StackedAlphaRenderer(device: device, pixelFormat: .bgra8Unorm))
        let frame = try XCTUnwrap(renderer.makeTexture(from: buffer))
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .private
        let target = try XCTUnwrap(device.makeTexture(descriptor: desc))
        let size = width * height * 4
        let readBack = try XCTUnwrap(device.makeBuffer(length: size, options: .storageModeShared))
        let cmd = try XCTUnwrap(queue.makeCommandBuffer())
        renderer.draw(source: frame.texture, shown: shown, into: target, commandBuffer: cmd, fit: fit)
        let blit = try XCTUnwrap(cmd.makeBlitCommandEncoder())
        blit.copy(from: target, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: width, height: height, depth: 1),
                  to: readBack, destinationOffset: 0, destinationBytesPerRow: width * 4,
                  destinationBytesPerImage: size)
        blit.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        let bytes = Array(UnsafeBufferPointer(start: readBack.contents().bindMemory(to: UInt8.self, capacity: size), count: size))
        withExtendedLifetime(frame) {}
        return { col, row in
            let i = (row * width + col) * 4     // BGRA
            return Px(r: Int(bytes[i + 2]), g: Int(bytes[i + 1]), b: Int(bytes[i]), a: Int(bytes[i + 3]))
        }
    }

    // 64 x 128 stacked frame with known bytes. Row 0 of the buffer is the top.
    static func makeBuffer() throws -> CVPixelBuffer {
        let attrs: [String: Any] = [
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ]
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 128, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &made)
        let buffer = try XCTUnwrap(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<128 {
            for x in 0..<64 {
                let c: (UInt8, UInt8, UInt8)      // r, g, b
                if y < 16 { c = (255, 0, 0) }
                else if y < 64 { c = (0, 0, 255) }
                else if y >= 112 { c = (0, 0, 0) }
                else { c = (255, 255, 255) }
                let i = y * stride + x * 4
                base[i] = c.2; base[i + 1] = c.1; base[i + 2] = c.0; base[i + 3] = 255
            }
        }
        return buffer
    }
}

// Pins which way up the see-through art video is drawn (it once came out upside down on a phone)
// and where the picture is placed, using our own Metal shader.
final class StackedAlphaDrawTests: XCTestCase {
    private let shown = CGSize(width: 64, height: 64)

    private func near(_ v: Int, _ want: Int, _ tol: Int = 3) -> Bool { abs(v - want) <= tol }

    func testDrawKeepsPictureTheRightWayUp() throws {
        let px = try StackedAlphaGPU.render(try StackedAlphaGPU.makeBuffer(), shown: shown, width: 64, height: 64, fit: true)
        let top = px(32, 8), mid = px(32, 32), bottom = px(32, 56)
        print("STACKEDDRAW top=\(top) mid=\(mid) bottom=\(bottom)")
        XCTAssertTrue(near(top.r, 255) && near(top.b, 0) && near(top.a, 255), "top should be red: \(top)")
        XCTAssertTrue(near(mid.b, 255) && near(mid.r, 0) && near(mid.a, 255), "middle should be blue: \(mid)")
        XCTAssertTrue(near(bottom.a, 0), "bottom should be clear: \(bottom)")
    }

    func testFitLeavesLetterboxBandsClear() throws {
        let px = try StackedAlphaGPU.render(try StackedAlphaGPU.makeBuffer(), shown: shown, width: 128, height: 64, fit: true)
        for col in [0, 10, 31, 96, 110, 127] {
            XCTAssertEqual(px(col, 8).a, 0, "column \(col) should be letterbox")
        }
        let c = px(64, 8)
        print("STACKEDDRAW fit col64 row8=\(c)")
        XCTAssertTrue(near(c.r, 255) && near(c.b, 0) && near(c.a, 255), "should be red: \(c)")
    }

    func testFillCropsAndCentres() throws {
        let px = try StackedAlphaGPU.render(try StackedAlphaGPU.makeBuffer(), shown: shown, width: 64, height: 128, fit: false)
        let red = px(32, 16), blue = px(32, 64)
        print("STACKEDDRAW fill col32 row16=\(red) row64=\(blue) row124=\(px(32, 124))")
        XCTAssertTrue(near(red.r, 255) && near(red.b, 0) && near(red.a, 255), "should be red: \(red)")
        XCTAssertTrue(near(blue.b, 255) && near(blue.a, 255), "should be blue: \(blue)")
        XCTAssertTrue(near(px(32, 124).a, 0), "last rows should be clear")
    }
}
