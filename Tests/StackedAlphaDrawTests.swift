import XCTest
import CoreImage
import Metal
@testable import GufyPlayer

// Pins which way up the see-through art video is drawn (it once came out upside down), and where
// `place` puts the picture.
final class StackedAlphaDrawTests: XCTestCase {

    // A stacked picture 4 wide, 8 tall: the top half is colour (its top row red, the other rows blue),
    // the bottom half is the mask (all white = fully opaque). Row 0 of the bytes is the top.
    private func stackedFixture() -> CGImage {
        let w = 4, h = 8
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<4 {
            for x in 0..<w {
                let i = (y * w + x) * 4
                bytes[i] = y == 0 ? 255 : 0        // red
                bytes[i + 1] = 0
                bytes[i + 2] = y == 0 ? 0 : 255    // blue
                bytes[i + 3] = 255
            }
        }
        let data = Data(bytes) as CFData
        let provider = CGDataProvider(data: data)!
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    func testDrawKeepsPictureTheRightWayUp() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw XCTSkip("No Metal device here")
        }
        let side = 4
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
        desc.usage = [.renderTarget, .shaderWrite, .shaderRead]
        desc.storageMode = .private
        let texture = try XCTUnwrap(device.makeTexture(descriptor: desc))
        let readBack = try XCTUnwrap(device.makeBuffer(length: side * side * 4, options: .storageModeShared))
        let cmd = try XCTUnwrap(queue.makeCommandBuffer())

        let picture = StackedAlpha.composite(CIImage(cgImage: stackedFixture()))
        StackedAlphaUIView.draw(picture, into: texture, commandBuffer: cmd, fit: true)
        let blit = try XCTUnwrap(cmd.makeBlitCommandEncoder())
        blit.copy(from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: side, height: side, depth: 1),
                  to: readBack, destinationOffset: 0, destinationBytesPerRow: side * 4,
                  destinationBytesPerImage: side * side * 4)
        blit.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()

        let p = readBack.contents().bindMemory(to: UInt8.self, capacity: side * side * 4)
        // BGRA: byte 0 is blue, byte 2 is red. Check the middle pixel of the first and the last row.
        func pixel(row: Int) -> (r: Int, b: Int) { let i = (row * side + 1) * 4; return (Int(p[i + 2]), Int(p[i])) }
        let top = pixel(row: 0), bottom = pixel(row: side - 1)
        XCTAssertGreaterThan(top.r, 200, "top row should be red: \(top)")
        XCTAssertLessThan(top.b, 60, "top row should be red: \(top)")
        XCTAssertGreaterThan(bottom.b, 200, "bottom row should be blue: \(bottom)")
        XCTAssertLessThan(bottom.r, 60, "bottom row should be blue: \(bottom)")
    }

    func testPlaceFitCentresWithoutFlipping() {
        let picture = CIImage(color: CIColor(red: 1, green: 0, blue: 0, alpha: 1)).cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        let placed = StackedAlphaUIView.place(picture, in: CGSize(width: 8, height: 4), fit: true)
        // The result covers the whole target.
        XCTAssertEqual(placed.extent, CGRect(x: 0, y: 0, width: 8, height: 4))
        // A red 4x4 square in the middle of an 8x4 target: left band clear, middle red.
        let ctx = CIContext()
        var px = [UInt8](repeating: 0, count: 4)
        ctx.render(placed, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 4, y: 2, width: 1, height: 1),
                   format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        XCTAssertGreaterThan(px[0], 200)
        XCTAssertGreaterThan(px[3], 200)
        ctx.render(placed, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 2, width: 1, height: 1),
                   format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        XCTAssertEqual(px[3], 0)
    }
}
