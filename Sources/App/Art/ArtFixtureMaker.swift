import Foundation
import AVFoundation
import CoreGraphics
import CoreVideo
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

// Makes tiny art files with known pixels, for tests and for the -FakeArt mode.
// Every file is named <sha256>.<type> inside the folder you give, like the real cache.
enum ArtFixtureMaker {
    struct RGB: Equatable {
        var r: UInt8, g: UInt8, b: UInt8
        static let red = RGB(r: 255, g: 0, b: 0)
        static let green = RGB(r: 0, g: 255, b: 0)
        static let blue = RGB(r: 0, g: 0, b: 255)
    }

    // The grey mask of a stacked frame (255 = opaque).
    enum Mask: Equatable {
        case solid(UInt8)
        case leftRight(left: UInt8, right: UInt8)

        // The grey value at column x of a picture w wide.
        func grey(x: Int, w: Int) -> UInt8 {
            switch self {
            case .solid(let g): return g
            case .leftRight(let l, let r): return x < w / 2 ? l : r
            }
        }
    }

    // A made file with its manifest entry. `posterURL`/`posterAsset` are nil for stills.
    struct Made {
        let url: URL
        let asset: ArtAsset
        let posterURL: URL?
        let posterAsset: ArtAsset?
    }

    enum FixtureError: Error { case failed(String) }

    // MARK: stills

    // A PNG: solid colour, or a left-to-right fade from the colour to its darker self.
    // `alpha` < 1 makes the whole picture see-through.
    static func still(in folder: URL, w: Int, h: Int, color: RGB, alpha: Double = 1, gradient: Bool = false) throws -> Made {
        let png = try pngData(w: w, h: h) { x, _ in
            let f = gradient ? 1 - 0.5 * Double(x) / Double(max(1, w - 1)) : 1
            return (UInt8(Double(color.r) * f), UInt8(Double(color.g) * f), UInt8(Double(color.b) * f), UInt8((alpha * 255).rounded()))
        }
        let (url, sha) = try store(png, type: .png, in: folder)
        let asset = ArtAsset(sha256: sha, type: .png, w: w, h: h, bytes: png.count)
        return Made(url: url, asset: asset, posterURL: nil, posterAsset: nil)
    }

    // A pendant: a transparent PNG (w x 1.5w) with a silver ring at the top, a short stem and a teal diamond
    // charm hanging from it. Clearly jewellery, not a cover; everything else is see-through.
    static func pendant(in folder: URL, w: Int, charm: RGB = RGB(r: 30, g: 190, b: 200)) throws -> Made {
        let h = w * 3 / 2
        let cx = Double(w) / 2
        let ringY = Double(w) * 0.32, outer = Double(w) * 0.22, inner = Double(w) * 0.15
        let stemTop = ringY + outer - 2, stemBottom = Double(h) * 0.66
        let charmY = Double(h) * 0.78, charmHalf = Double(w) * 0.26
        let png = try pngData(w: w, h: h) { x, y in
            let px = Double(x) + 0.5, py = Double(y) + 0.5
            let dist = ((px - cx) * (px - cx) + (py - ringY) * (py - ringY)).squareRoot()
            if dist <= outer && dist >= inner { return (200, 205, 215, 255) }               // the ring: silver
            if abs(px - cx) <= 2 && py >= stemTop && py <= stemBottom { return (200, 205, 215, 255) }   // the stem
            if abs(px - cx) + abs(py - charmY) <= charmHalf { return (charm.r, charm.g, charm.b, 255) }  // the charm: a diamond
            return (0, 0, 0, 0)
        }
        let (url, sha) = try store(png, type: .png, in: folder)
        let asset = ArtAsset(sha256: sha, type: .png, w: w, h: h, bytes: png.count)
        return Made(url: url, asset: asset, posterURL: nil, posterAsset: nil)
    }

    // MARK: plain video

    // An H.264 MP4 (yuv420p, even size, no audio, 40 ms per frame), one solid colour per frame,
    // plus a PNG poster of the first frame.
    static func plainVideo(in folder: URL, w: Int, h: Int, frames: Int, colors: [RGB]) async throws -> Made {
        precondition(w % 2 == 0 && h % 2 == 0 && !colors.isEmpty)
        let list = (0..<frames).map { colors[$0 % colors.count] }
        let tmp = folder.appendingPathComponent("tmp-\(UUID().uuidString).mp4")
        try await writeVideo(to: tmp, width: w, height: h, frameCount: frames) { i, x, _ in
            let c = list[i]
            return (c.r, c.g, c.b)
        }
        return try finish(video: tmp, in: folder, w: w, h: h, alpha: .none, posterOf: list[0], mask: .solid(255))
    }

    // MARK: stacked-alpha video

    // A stacked-alpha MP4: each frame is w wide and 2h tall (colour on top, grey mask below),
    // plus a PNG poster of the first frame with real alpha. The asset reports h (the half height).
    static func stackedVideo(in folder: URL, w: Int, h: Int, frames: [(color: RGB, mask: Mask)]) async throws -> Made {
        precondition(w % 2 == 0 && h % 2 == 0 && !frames.isEmpty)
        let tmp = folder.appendingPathComponent("tmp-\(UUID().uuidString).mp4")
        try await writeVideo(to: tmp, width: w, height: 2 * h, frameCount: frames.count) { i, x, y in
            // y counts from the top of the picture: the top h rows are colour, the rest the mask.
            if y < h {
                let c = frames[i].color
                return (c.r, c.g, c.b)
            }
            let g = frames[i].mask.grey(x: x, w: w)
            return (g, g, g)
        }
        return try finish(video: tmp, in: folder, w: w, h: h, alpha: .stacked,
                          posterOf: frames[0].color, mask: frames[0].mask)
    }

    // MARK: helpers

    private static func finish(video tmp: URL, in folder: URL, w: Int, h: Int, alpha: ArtAsset.Alpha,
                               posterOf color: RGB, mask: Mask) throws -> Made {
        let poster = try pngData(w: w, h: h) { x, _ in
            (color.r, color.g, color.b, alpha == .stacked ? mask.grey(x: x, w: w) : 255)
        }
        let (posterURL, posterSha) = try store(poster, type: .png, in: folder)
        let posterAsset = ArtAsset(sha256: posterSha, type: .png, w: w, h: h, bytes: poster.count)

        let data = try Data(contentsOf: tmp)
        try? FileManager.default.removeItem(at: tmp)
        let (url, sha) = try store(data, type: .mp4, in: folder)
        let asset = ArtAsset(sha256: sha, type: .mp4, w: w, h: h, alpha: alpha,
                             frameMs: 40, bytes: data.count, poster: posterSha)
        return Made(url: url, asset: asset, posterURL: posterURL, posterAsset: posterAsset)
    }

    // Writes the bytes to <folder>/<sha256>.<type>.
    private static func store(_ data: Data, type: ArtAsset.Kind, in folder: URL) throws -> (URL, String) {
        let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(sha).\(type.rawValue)")
        try data.write(to: url, options: .atomic)
        return (url, sha)
    }

    // A PNG with an alpha channel. `pixel` gives (r, g, b, alpha) for column x, row y (from the top);
    // colours are given NOT premultiplied.
    private static func pngData(w: Int, h: Int, pixel: (Int, Int) -> (UInt8, UInt8, UInt8, UInt8)) throws -> Data {
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let (r, g, b, a) = pixel(x, y)
                let i = (y * w + x) * 4
                // The context wants premultiplied colour.
                bytes[i] = UInt8((Int(r) * Int(a) + 127) / 255)
                bytes[i + 1] = UInt8((Int(g) * Int(a) + 127) / 255)
                bytes[i + 2] = UInt8((Int(b) * Int(a) + 127) / 255)
                bytes[i + 3] = a
            }
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let image: CGImage? = bytes.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            return ctx.makeImage()
        }
        let out = NSMutableData()
        guard let image = image,
              let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else {
            throw FixtureError.failed("png")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw FixtureError.failed("png finalize") }
        return out as Data
    }

    // Writes an H.264 MP4. `pixel(frame, x, y)` gives the RGB of each pixel (y from the top).
    private static func writeVideo(to url: URL, width: Int, height: Int, frameCount: Int,
                                   pixel: (Int, Int, Int) -> (UInt8, UInt8, UInt8)) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 4_000_000,
                AVVideoMaxKeyFrameIntervalKey: 1,       // every frame is a key frame: exact seeking
            ],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        guard writer.canAdd(input) else { throw FixtureError.failed("writer input") }
        writer.add(input)
        guard writer.startWriting() else { throw FixtureError.failed(writer.error?.localizedDescription ?? "start") }
        writer.startSession(atSourceTime: .zero)

        for i in 0..<frameCount {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &buffer)
            guard let pb = buffer else { throw FixtureError.failed("pixel buffer") }
            CVPixelBufferLockBaseAddress(pb, [])
            let base = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
            let stride = CVPixelBufferGetBytesPerRow(pb)
            for y in 0..<height {
                for x in 0..<width {
                    let (r, g, b) = pixel(i, x, y)
                    let p = base + y * stride + x * 4      // memory row 0 is the picture's top
                    p[0] = b; p[1] = g; p[2] = r; p[3] = 255
                }
            }
            CVPixelBufferUnlockBaseAddress(pb, [])
            let time = CMTime(value: Int64(i) * 40, timescale: 1000)
            guard adaptor.append(pb, withPresentationTime: time) else {
                throw FixtureError.failed(writer.error?.localizedDescription ?? "append")
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { throw FixtureError.failed(writer.error?.localizedDescription ?? "finish") }
    }
}
