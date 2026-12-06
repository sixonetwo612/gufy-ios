import Foundation
import UIKit
import AVFoundation
import CoreImage
import CryptoKit

// Makes a tall (3:4) moving cover from a still picture: a slow "Breathe" zoom. iOS 26 fills the whole
// lock screen only with a tall video, so this is the fallback when Apple has none for the album.
// Made once per album, kept on disk. The logs never contain names, keys or hashes.
final class TallCoverMaker: @unchecked Sendable {
    // In the fake test mode a short, light clip is made: the test simulator draws every frame on
    // its CPU, and a full 24-second clip there slows the whole app down while the tests run.
    static let shared = ProcessInfo.processInfo.arguments.contains("-FakePlex")
        ? TallCoverMaker(loop: 2, fps: 10) : TallCoverMaker()

    private let folder: URL
    private let loop: Double
    private let fps: Int
    private let maxFiles = 40

    // How many clips were really made (not served from disk). For tests.
    private let lock = NSLock()
    private var made = 0
    var madeCount: Int { lock.withLock { made } }
    // The last job; the next one waits for it, so only one clip is made at a time.
    private var tail: Task<URL?, Never>?

    init(folder: URL? = nil, loop: Double = 24, fps: Int = 30) {
        self.folder = folder ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TallCovers", isDirectory: true)
        self.loop = loop
        self.fps = fps
    }

    // Deletes the made clips (they are made again when needed).
    func clearAll() {
        let manager = FileManager.default
        for file in (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            try? manager.removeItem(at: file)
        }
    }

    // The clip for this album: from disk when we have it, otherwise made now. Nil = none.
    func file(albumKey: String, still: UIImage, width: Int) async -> URL? {
        let job: Task<URL?, Never> = lock.withLock {
            let previous = tail
            let next = Task(priority: .utility) { [self] () -> URL? in
                _ = await previous?.value
                return await run(albumKey: albumKey, still: still, width: width)
            }
            tail = next
            return next
        }
        return await job.value
    }

    private func run(albumKey: String, still: UIImage, width: Int) async -> URL? {
        let defaults = UserDefaults.standard
        guard (defaults.object(forKey: "lock.fillScreen") as? Bool ?? true) else {
            Log.shared.write("lock art tall skipped reason=off")
            return nil
        }
        let style = TallCoverPath.style(albumKey: albumKey)
        // The look's revision and style are part of the name, so old pan videos are never reused.
        let target = folder.appendingPathComponent(
            "r\(TallCoverPath.revision)-\(style.rawValue)-" + Self.hex(albumKey) + ".mp4")
        let fm = FileManager.default
        if fm.fileExists(atPath: target.path) {
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: target.path)
            Log.shared.write("lock art tall cached")
            return target
        }
        if ProcessInfo.processInfo.isLowPowerModeEnabled {
            Log.shared.write("lock art tall skipped reason=lowPower")
            return nil
        }
        let thermal = ProcessInfo.processInfo.thermalState
        if thermal == .serious || thermal == .critical {
            Log.shared.write("lock art tall skipped reason=thermal")
            return nil
        }
        let start = Date()
        let evenWidth = max(2, min(width, 1290) / 2 * 2)
        let size = CGSize(width: evenWidth, height: evenWidth * 4 / 3 / 2 * 2)
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let temp = folder.appendingPathComponent(UUID().uuidString + ".tmp.mp4")
            do {
                try await render(still: still, size: size, style: style, to: temp)
                try? fm.removeItem(at: target)
                try fm.moveItem(at: temp, to: target)
            } catch {
                try? fm.removeItem(at: temp)
                throw error
            }
        } catch {
            Log.shared.write("lock art tall skipped reason=failed")
            return nil
        }
        lock.withLock { made += 1 }
        let bytes = (try? fm.attributesOfItem(atPath: target.path)[.size] as? Int) ?? 0
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        Log.shared.write("lock art tall made ms=\(ms) bytes=\(bytes)")
        prune()
        return target
    }

    // Delete clips from older looks, then keep the newest `maxFiles`, delete the rest.
    private func prune() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        var clips = urls.filter { $0.pathExtension == "mp4" && !$0.lastPathComponent.hasSuffix(".tmp.mp4") }
        // Files not starting with the current revision are from an older look.
        let prefix = "r\(TallCoverPath.revision)-"
        for old in clips where !old.lastPathComponent.hasPrefix(prefix) { try? fm.removeItem(at: old) }
        clips = clips.filter { $0.lastPathComponent.hasPrefix(prefix) }
        guard clips.count > maxFiles else { return }
        func date(_ u: URL) -> Date {
            (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        for old in clips.sorted(by: { date($0) < date($1) }).prefix(clips.count - maxFiles) {
            try? fm.removeItem(at: old)
        }
    }

    private static func hex(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // Draws every frame and writes the H.264 file.
    private func render(still: UIImage, size: CGSize, style: TallCoverStyle, to url: URL) async throws {
        guard let picture = CIImage(image: still), picture.extent.width > 0 else { throw MakerError.badImage }
        let imageSize = picture.extent.size
        let w = Int(size.width), h = Int(size.height)

        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: w,
            AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 2_500_000,
                AVVideoExpectedSourceFrameRateKey: fps,
                AVVideoMaxKeyFrameIntervalKey: fps * 2,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ] as [String: Any],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w,
            kCVPixelBufferHeightKey as String: h,
        ])
        guard writer.canAdd(input) else { throw MakerError.writer }
        writer.add(input)
        guard writer.startWriting() else { throw MakerError.writer }
        writer.startSession(atSourceTime: .zero)

        let context = CIContext(options: [.highQualityDownsample: true])   // one for the whole clip
        let outRect = CGRect(x: 0, y: 0, width: w, height: h)
        let black = CIImage(color: .black).cropped(to: outRect)
        let frames = Int(loop * Double(fps))

        for i in 0..<frames {
            // Wait until the writer can take another frame.
            while !input.isReadyForMoreMediaData {
                if writer.status == .failed { throw writer.error ?? MakerError.writer }
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            guard let pool = adaptor.pixelBufferPool else { throw MakerError.writer }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let pixels = buffer else { throw MakerError.writer }

            let t = Double(i) / Double(fps)
            let pose = TallCoverPath.pose(style: style, t: t, loop: loop)
            let place = TallCoverPath.frame(image: imageSize, out: size, pose: pose)
            // Core Image counts from the bottom-left, our maths from the top-left: flip y.
            let flippedY = size.height - place.maxY
            let moved = picture
                .transformed(by: CGAffineTransform(translationX: -picture.extent.minX, y: -picture.extent.minY))
                .samplingLinear()   // smooth, sub-pixel-exact scaling
                .transformed(by: CGAffineTransform(scaleX: place.width / imageSize.width,
                                                   y: place.height / imageSize.height))
                .transformed(by: CGAffineTransform(translationX: place.minX, y: flippedY))
                .composited(over: black)
            context.render(moved, to: pixels, bounds: outRect, colorSpace: CGColorSpaceCreateDeviceRGB())

            guard adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(fps))) else {
                throw writer.error ?? MakerError.writer
            }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frames), timescale: CMTimeScale(fps)))
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? MakerError.writer }
    }

    private enum MakerError: Error { case badImage, writer }
}
