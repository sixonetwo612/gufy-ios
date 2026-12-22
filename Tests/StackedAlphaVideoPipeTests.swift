import XCTest
import AVFoundation
import CoreImage
import Metal
@testable import GufyPlayer

// The production path with a real video frame: mp4 -> AVAssetReader pixel buffer -> picture(from:) -> draw.
final class StackedAlphaVideoPipeTests: XCTestCase {

    // 64 x 128 stacked. Colour half (rows 0-63): rows 0-15 red, the rest blue.
    // Mask half (rows 64-127): white, the last 16 rows black.
    private func makeVideo() async throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pipe-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("stacked.mp4")
        try await ArtFixtureMaker.writeVideo(to: url, width: 64, height: 128, frameCount: 3) { _, _, y in
            if y < 16 { return (255, 0, 0) }
            if y < 64 { return (0, 0, 255) }
            if y >= 112 { return (0, 0, 0) }
            return (255, 255, 255)
        }
        return url
    }

    private func firstFrame(of url: URL) async throws -> CVPixelBuffer {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let reader = try AVAssetReader(asset: asset)
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        reader.add(out)
        XCTAssertTrue(reader.startReading())
        let sample = try XCTUnwrap(out.copyNextSampleBuffer())
        return try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
    }

    func testVideoFrameDrawsUprightWithRightHalfAsColour() async throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw XCTSkip("No Metal device here")
        }
        let video = try await makeVideo()
        let buffer = try await firstFrame(of: video)
        let side = 64
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
        desc.usage = [.renderTarget, .shaderWrite, .shaderRead]
        desc.storageMode = .private
        let texture = try XCTUnwrap(device.makeTexture(descriptor: desc))
        let readBack = try XCTUnwrap(device.makeBuffer(length: side * side * 4, options: .storageModeShared))
        let cmd = try XCTUnwrap(queue.makeCommandBuffer())
        StackedAlphaUIView.draw(StackedAlphaUIView.picture(from: buffer), into: texture, commandBuffer: cmd, fit: true)
        let blit = try XCTUnwrap(cmd.makeBlitCommandEncoder())
        blit.copy(from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: side, height: side, depth: 1),
                  to: readBack, destinationOffset: 0, destinationBytesPerRow: side * 4,
                  destinationBytesPerImage: side * side * 4)
        blit.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()

        let p = readBack.contents().bindMemory(to: UInt8.self, capacity: side * side * 4)
        func px(_ row: Int) -> (r: Int, g: Int, b: Int, a: Int) {
            let i = (row * side + 32) * 4
            return (Int(p[i + 2]), Int(p[i + 1]), Int(p[i]), Int(p[i + 3]))
        }
        let top = px(8), middle = px(32), bottom = px(56)
        print("STACKEDPIPE top(row 8)=\(top) middle(row 32)=\(middle) bottom(row 56)=\(bottom)")
        XCTAssertGreaterThan(top.r, 215, "top should be red: \(top)")
        XCTAssertLessThan(top.b, 40, "top should be red: \(top)")
        XCTAssertGreaterThan(top.a, 215, "top should be opaque: \(top)")
        XCTAssertGreaterThan(middle.b, 215, "middle should be blue: \(middle)")
        XCTAssertLessThan(middle.r, 40, "middle should be blue: \(middle)")
        XCTAssertGreaterThan(middle.a, 215, "middle should be opaque: \(middle)")
        XCTAssertLessThan(bottom.a, 40, "bottom should be clear: \(bottom)")
    }
}
