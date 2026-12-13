import XCTest
import AVFoundation
import CryptoKit
import ImageIO
@testable import GufyPlayer

// A fake file source: files are whatever the test puts in the dictionaries.
@MainActor
private final class FakeArtSource: ArtFileSource {
    var cached: [String: URL] = [:]          // sha -> file already on disk
    var downloadable: [String: URL] = [:]    // sha -> file that file(...) can fetch
    var videoAllowed = true
    func album(album: String, artist: String) -> ArtAlbum? { nil }
    func cachedFile(sha256: String, type: ArtAsset.Kind) -> URL? { cached[sha256] }
    func file(sha256: String, type: ArtAsset.Kind) async -> URL? { cached[sha256] ?? downloadable[sha256] }
}

final class ArtVideoTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("artvideo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    // Reads a picture as premultiplied RGBA bytes (row 0 = top). Returns bytes, width, height.
    private func rgba(_ image: CGImage) -> (bytes: [UInt8], w: Int, h: Int) {
        let w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        bytes.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return (bytes, w, h)
    }

    private func pixel(_ p: (bytes: [UInt8], w: Int, h: Int), _ x: Int, _ y: Int) -> [Int] {
        let i = (y * p.w + x) * 4
        return (0..<4).map { Int(p.bytes[i + $0]) }
    }

    // A stacked picture w x 2h: top half red, bottom half = grey columns given (top-down rows).
    private func stackedImage(w: Int, h: Int, greyOfColumn: (Int) -> UInt8) -> CGImage {
        var bytes = [UInt8](repeating: 255, count: w * 2 * h * 4)
        for y in 0..<(2 * h) {
            for x in 0..<w {
                let i = (y * w + x) * 4
                if y < h { bytes[i] = 255; bytes[i + 1] = 0; bytes[i + 2] = 0 }
                else { let g = greyOfColumn(x); bytes[i] = g; bytes[i + 1] = g; bytes[i + 2] = g }
                bytes[i + 3] = 255
            }
        }
        let ctx = bytes.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: w, height: 2 * h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        }
        return ctx.makeImage()!
    }

    // MARK: StackedAlpha

    // 4 x 8 stacked: top half red; bottom half columns white, 128 grey, 128 grey, black.
    // We read the result back premultiplied: opaque red = (255,0,0,255); half = (~128,0,0,~128); clear = 0.
    func testStackedAlphaSyntheticPixels() throws {
        let grey: [UInt8] = [255, 128, 128, 0]
        let input = stackedImage(w: 4, h: 4) { grey[$0] }
        let out = try XCTUnwrap(StackedAlpha.apply(to: input))
        XCTAssertEqual(out.width, 4)
        XCTAssertEqual(out.height, 4)
        let p = rgba(out)
        for y in 0..<4 {
            XCTAssertEqual(pixel(p, 0, y), [255, 0, 0, 255], "opaque column, row \(y)")
            XCTAssertEqual(pixel(p, 3, y), [0, 0, 0, 0], "clear column, row \(y)")
            let mid = pixel(p, 1, y)
            XCTAssertEqual(mid[3], 128, accuracy: 2, "half alpha")
            XCTAssertEqual(mid[0], 128, accuracy: 3, "premultiplied red follows alpha")
            XCTAssertEqual(mid[1], 0, accuracy: 1)
            XCTAssertEqual(mid[2], 0, accuracy: 1)
        }
    }

    // The colour must come from the TOP half: make the top blue and the bottom white.
    func testStackedAlphaTakesColourFromTopHalf() throws {
        let w = 2, h = 2
        var bytes = [UInt8](repeating: 255, count: w * 2 * h * 4)
        for y in 0..<(2 * h) {
            for x in 0..<w {
                let i = (y * w + x) * 4
                if y < h { bytes[i] = 0; bytes[i + 1] = 0; bytes[i + 2] = 255 }   // blue on top
            }
        }
        let ctx = bytes.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: w, height: 2 * h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        }
        let out = try XCTUnwrap(StackedAlpha.apply(to: ctx.makeImage()!))
        XCTAssertEqual(pixel(rgba(out), 0, 0), [0, 0, 255, 255])
    }

    // MARK: fixtures

    func testFixtureSanity() async throws {
        let still = try ArtFixtureMaker.still(in: folder, w: 8, h: 6, color: .green, alpha: 0.5)
        XCTAssertEqual(still.asset.type, .png)
        XCTAssertEqual(still.asset.w, 8)
        XCTAssertEqual(still.asset.h, 6)
        XCTAssertEqual(try sha(still.url), still.asset.sha256)

        let stacked = try await ArtFixtureMaker.stackedVideo(in: folder, w: 32, h: 16, frames: [
            (.red, .solid(255)), (.blue, .solid(0)),
        ])
        XCTAssertEqual(stacked.asset.type, .mp4)
        XCTAssertEqual(stacked.asset.alpha, .stacked)
        XCTAssertEqual(stacked.asset.w, 32)
        XCTAssertEqual(stacked.asset.h, 16)
        XCTAssertEqual(try sha(stacked.url), stacked.asset.sha256)
        // The video file really is w x 2h.
        let track = try await AVURLAsset(url: stacked.url).loadTracks(withMediaType: .video).first
        let size = try await XCTUnwrap(track).load(.naturalSize)
        XCTAssertEqual(Int(size.width), 32)
        XCTAssertEqual(Int(size.height), 32)
        // The poster is a PNG with alpha.
        let posterURL = try XCTUnwrap(stacked.posterURL)
        let posterAsset = try XCTUnwrap(stacked.posterAsset)
        XCTAssertEqual(stacked.asset.poster, posterAsset.sha256)
        XCTAssertEqual(try sha(posterURL), posterAsset.sha256)
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(posterURL as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetType(src) as String?, "public.png")
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        XCTAssertEqual(props?[kCGImagePropertyHasAlpha] as? Bool, true)
        XCTAssertEqual(props?[kCGImagePropertyPixelWidth] as? Int, 32)
        XCTAssertEqual(props?[kCGImagePropertyPixelHeight] as? Int, 16)

        let plain = try await ArtFixtureMaker.plainVideo(in: folder, w: 16, h: 16, frames: 2, colors: [.red, .blue])
        XCTAssertEqual(plain.asset.alpha, .none)
        XCTAssertEqual(plain.asset.h, 16)
        XCTAssertEqual(try sha(plain.url), plain.asset.sha256)
    }

    private func sha(_ url: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
    }

    // A 2-frame stacked MP4 with known pixels, read back and run through StackedAlpha.
    // Frame 0: red, fully opaque. Frame 1: blue, left half clear, right half opaque.
    // H.264 is lossy, so we compare the middle of each block within +-16.
    func testTwoFrameStackedVideoKnownPixels() async throws {
        let made = try await ArtFixtureMaker.stackedVideo(in: folder, w: 64, h: 64, frames: [
            (.red, .solid(255)),
            (.blue, .leftRight(left: 0, right: 255)),
        ])
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: made.url))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.appliesPreferredTrackTransform = true

        let frame0 = try generator.copyCGImage(at: .zero, actualTime: nil)
        let frame1 = try generator.copyCGImage(at: CMTime(value: 40, timescale: 1000), actualTime: nil)
        XCTAssertEqual(frame0.height, 128)

        let a = rgba(try XCTUnwrap(StackedAlpha.apply(to: frame0)))
        XCTAssertEqual(a.h, 64)
        for (x, y) in [(16, 32), (48, 32), (32, 16)] {
            let p = pixel(a, x, y)
            XCTAssertEqual(p[0], 255, accuracy: 16, "frame 0 red at \(x),\(y)")
            XCTAssertEqual(p[1], 0, accuracy: 16)
            XCTAssertEqual(p[2], 0, accuracy: 16)
            XCTAssertEqual(p[3], 255, accuracy: 16, "frame 0 opaque")
        }

        let b = rgba(try XCTUnwrap(StackedAlpha.apply(to: frame1)))
        let left = pixel(b, 16, 32), right = pixel(b, 48, 32)
        XCTAssertEqual(left[3], 0, accuracy: 16, "frame 1 left is clear")
        XCTAssertEqual(right[3], 255, accuracy: 16, "frame 1 right is opaque")
        XCTAssertEqual(right[0], 0, accuracy: 16)
        XCTAssertEqual(right[1], 0, accuracy: 16)
        XCTAssertEqual(right[2], 255, accuracy: 16, "frame 1 right is blue")
    }

    // MARK: ArtAssetModel (which picture shows when)

    @MainActor
    func testModelShowsCachedPosterAndNoVideoWhenNotAllowed() async throws {
        let made = try await ArtFixtureMaker.plainVideo(in: folder, w: 16, h: 16, frames: 2, colors: [.red])
        let source = FakeArtSource()
        source.cached[made.posterAsset!.sha256] = made.posterURL
        source.cached[made.asset.sha256] = made.url
        source.videoAllowed = false
        let model = ArtAssetModel()
        XCTAssertTrue(model.isFallback)
        await model.load(asset: made.asset, source: source, maxPixels: 64)
        XCTAssertFalse(model.isFallback)
        XCTAssertEqual(model.imageFile, made.posterURL)
        XCTAssertNil(model.videoFile)
        model.unload()
    }

    @MainActor
    func testModelLoadsPosterThenVideoWhenAllowed() async throws {
        let made = try await ArtFixtureMaker.plainVideo(in: folder, w: 16, h: 16, frames: 2, colors: [.red])
        let source = FakeArtSource()
        source.downloadable[made.posterAsset!.sha256] = made.posterURL
        source.downloadable[made.asset.sha256] = made.url
        let model = ArtAssetModel()
        await model.load(asset: made.asset, source: source, maxPixels: 64)
        XCTAssertEqual(model.imageFile, made.posterURL)
        XCTAssertEqual(model.videoFile, made.url)
        model.unload()
    }

    @MainActor
    func testModelFallsBackWhenNothingAvailable() async throws {
        let made = try await ArtFixtureMaker.plainVideo(in: folder, w: 16, h: 16, frames: 2, colors: [.red])
        let model = ArtAssetModel()
        await model.load(asset: made.asset, source: FakeArtSource(), maxPixels: 64)
        XCTAssertTrue(model.isFallback)
        XCTAssertNil(model.videoFile)
    }

    @MainActor
    func testModelShowsStillItself() async throws {
        let made = try ArtFixtureMaker.still(in: folder, w: 8, h: 8, color: .red)
        let source = FakeArtSource()
        source.cached[made.asset.sha256] = made.url
        let model = ArtAssetModel()
        await model.load(asset: made.asset, source: source, maxPixels: 64)
        XCTAssertEqual(model.imageFile, made.url)
        XCTAssertNil(model.videoFile)
    }
}
