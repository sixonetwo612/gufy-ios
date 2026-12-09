import AVFoundation
import CoreGraphics
import CoreVideo
import UIKit

// Batch 9d: makes the share video of a moment. 1080x1920 .mp4, MomentMath.fps frames a second:
// the cover (blurred and dark behind it), title, artist and MomentMath.bars bars that dance to the clip.
// The sound is the clip (start...start+length) with a 0.5 s fade in and out. Works in three steps:
//   1. read the clip as mono samples (AVAudioFile) and work out the bar heights (MomentMath.levels),
//   2. draw every frame and write a video-only file (AVAssetWriter),
//   3. put the video and the clip's audio together with the fades (AVMutableComposition + export).
// Runs off the main actor. The output is in the temporary folder; the caller deletes it when done.
enum MomentVideoMaker {
    static let width = 1080
    static let height = 1920
    static let fade = 0.5

    enum MakeError: Error { case noAudio, empty, writer, export }

    // `progress` is called with 0...1 from the working thread.
    static func make(moment: Moment, audio: URL, cover: UIImage?,
                     progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> URL {
        let fm = FileManager.default
        let id = UUID().uuidString
        let videoOnly = fm.temporaryDirectory.appendingPathComponent("moment-\(id)-video.mp4")
        let output = fm.temporaryDirectory.appendingPathComponent("Moment \(id.prefix(6)).mp4")
        defer { try? fm.removeItem(at: videoOnly) }

        // 1. samples and bar heights
        let (samples, rate) = try readMono(url: audio, start: moment.start, length: moment.length)
        guard !samples.isEmpty else { throw MakeError.empty }
        let rows = MomentMath.levels(samples: samples, sampleRate: rate)
        progress(0.05)

        // 2. the pictures
        let frames = max(1, Int((moment.length * Double(MomentMath.fps)).rounded()))
        try await writeVideo(to: videoOnly, rows: rows, frames: frames, moment: moment, cover: cover) {
            progress(0.05 + 0.8 * $0)
        }

        // 3. video + sound
        try await join(video: videoOnly, audio: audio, moment: moment, to: output)
        progress(1)
        return output
    }

    // MARK: 1. the clip's samples

    // The clip as one mono channel (all channels averaged). Short songs give a shorter clip.
    static func readMono(url: URL, start: Double, length: Double) throws -> ([Float], Double) {
        let file = try AVAudioFile(forReading: url)
        let rate = file.processingFormat.sampleRate
        let first = AVAudioFramePosition(max(0, start) * rate)
        guard rate > 0, first < file.length else { throw MakeError.noAudio }
        file.framePosition = first
        let wanted = min(AVAudioFrameCount(length * rate), AVAudioFrameCount(file.length - first))
        guard wanted > 0, let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: wanted) else {
            throw MakeError.noAudio
        }
        try file.read(into: buffer, frameCount: wanted)
        guard let channels = buffer.floatChannelData else { throw MakeError.noAudio }
        let count = Int(buffer.frameLength)
        let channelCount = Int(buffer.format.channelCount)
        var mono = [Float](repeating: 0, count: count)
        for c in 0..<channelCount {
            let data = channels[c]
            for i in 0..<count { mono[i] += data[i] }
        }
        if channelCount > 1 {
            let scale = 1 / Float(channelCount)
            for i in 0..<count { mono[i] *= scale }
        }
        return (mono, rate)
    }

    // MARK: 2. the pictures

    private static func writeVideo(to url: URL, rows: [[Float]], frames: Int, moment: Moment, cover: UIImage?,
                                   progress: (Double) -> Void) async throws {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 6_000_000,
                AVVideoExpectedSourceFrameRateKey: MomentMath.fps,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ] as [String: Any],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        guard writer.canAdd(input) else { throw MakeError.writer }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? MakeError.writer }
        writer.startSession(atSourceTime: .zero)

        // Everything that never changes is drawn once.
        guard let backdrop = backdropImage(moment: moment, cover: cover)?.cgImage else { throw MakeError.writer }
        let space = CGColorSpaceCreateDeviceRGB()
        let bitmap = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        for i in 0..<frames {
            try Task.checkCancellation()
            while !input.isReadyForMoreMediaData {
                if writer.status == .failed { throw writer.error ?? MakeError.writer }
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            guard let pool = adaptor.pixelBufferPool else { throw MakeError.writer }
            var made: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
            guard let pixels = made else { throw MakeError.writer }

            CVPixelBufferLockBaseAddress(pixels, [])
            if let base = CVPixelBufferGetBaseAddress(pixels),
               let context = CGContext(data: base, width: width, height: height, bitsPerComponent: 8,
                                       bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: space, bitmapInfo: bitmap) {
                // The still picture first (upright in the normal bottom-left coordinates)...
                context.draw(backdrop, in: CGRect(x: 0, y: 0, width: width, height: height))
                // ...then flip to top-left coordinates for the bars.
                context.translateBy(x: 0, y: CGFloat(height))
                context.scaleBy(x: 1, y: -1)
                let levels = rows.isEmpty ? [] : rows[min(i, rows.count - 1)]
                drawBars(levels, in: context)
            }
            CVPixelBufferUnlockBaseAddress(pixels, [])

            let time = CMTime(value: CMTimeValue(i), timescale: CMTimeScale(MomentMath.fps))
            guard adaptor.append(pixels, withPresentationTime: time) else { throw writer.error ?? MakeError.writer }
            if i % 15 == 0 { progress(Double(i) / Double(frames)) }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frames), timescale: CMTimeScale(MomentMath.fps)))
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? MakeError.writer }
    }

    // Where the bars sit (top-left coordinates).
    private static let barsArea = CGRect(x: 80, y: 1480, width: 920, height: 300)

    private static func drawBars(_ levels: [Float], in context: CGContext) {
        let count = MomentMath.bars
        let step = barsArea.width / CGFloat(count)
        let barWidth = step * 0.68
        context.setFillColor(UIColor(white: 1, alpha: 0.92).cgColor)
        for b in 0..<count {
            let level = b < levels.count ? CGFloat(levels[b]) : 0
            let h = max(barWidth, level * barsArea.height)   // never thinner than a dot
            let rect = CGRect(x: barsArea.minX + CGFloat(b) * step + (step - barWidth) / 2,
                              y: barsArea.maxY - h, width: barWidth, height: h)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil))
            context.fillPath()
        }
    }

    // The still part: blurred dark cover as a backdrop, the cover itself, title and artist.
    static func backdropImage(moment: Moment, cover: UIImage?) -> UIImage? {
        let size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            let page = CGRect(origin: .zero, size: size)
            if let cover = cover {
                // Blur by drawing the cover tiny and stretching it back up.
                let tiny = UIGraphicsImageRenderer(size: CGSize(width: 27, height: 48)).image { _ in
                    cover.draw(in: aspectFill(cover.size, in: CGRect(x: 0, y: 0, width: 27, height: 48)))
                }
                context.interpolationQuality = .high
                tiny.draw(in: page)
            } else {
                let hue = CGFloat(Format.fnv1a64(moment.title) % 360) / 360
                UIColor(hue: hue, saturation: 0.55, brightness: 0.5, alpha: 1).setFill()
                context.fill(page)
            }
            UIColor(white: 0, alpha: 0.5).setFill()
            context.fill(page)

            let coverRect = CGRect(x: 140, y: 330, width: 800, height: 800)
            context.saveGState()
            UIBezierPath(roundedRect: coverRect, cornerRadius: 40).addClip()
            if let cover = cover {
                cover.draw(in: aspectFill(cover.size, in: coverRect))
            } else {
                UIColor(white: 1, alpha: 0.15).setFill()
                context.fill(coverRect)
            }
            context.restoreGState()

            let centre = NSMutableParagraphStyle()
            centre.alignment = .center
            centre.lineBreakMode = .byTruncatingTail
            let titleAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 64, weight: .bold), .foregroundColor: UIColor.white, .paragraphStyle: centre,
            ]
            let artistAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 44, weight: .regular), .foregroundColor: UIColor(white: 1, alpha: 0.75),
                .paragraphStyle: centre,
            ]
            (moment.title as NSString).draw(in: CGRect(x: 80, y: 1190, width: 920, height: 80), withAttributes: titleAttributes)
            (moment.artist as NSString).draw(in: CGRect(x: 80, y: 1290, width: 920, height: 60), withAttributes: artistAttributes)
        }
    }

    // The rectangle that makes `picture` fill `box` completely (the overflow is cut off by the clip).
    private static func aspectFill(_ picture: CGSize, in box: CGRect) -> CGRect {
        guard picture.width > 0, picture.height > 0 else { return box }
        let scale = max(box.width / picture.width, box.height / picture.height)
        let w = picture.width * scale, h = picture.height * scale
        return CGRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h)
    }

    // MARK: 3. video + sound

    private static func join(video: URL, audio: URL, moment: Moment, to output: URL) async throws {
        let videoAsset = AVURLAsset(url: video)
        let audioAsset = AVURLAsset(url: audio)
        guard let videoSource = try await videoAsset.loadTracks(withMediaType: .video).first,
              let audioSource = try await audioAsset.loadTracks(withMediaType: .audio).first else { throw MakeError.noAudio }
        let videoLength = try await videoAsset.load(.duration)
        let songLength = try await audioAsset.load(.duration).seconds
        // A song shorter than the moment says: take what there is.
        let clip = min(moment.length, songLength - moment.start)
        guard clip > 0.1 else { throw MakeError.noAudio }

        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw MakeError.export }
        try videoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: videoLength), of: videoSource, at: .zero)
        try audioTrack.insertTimeRange(CMTimeRange(start: CMTime(seconds: moment.start, preferredTimescale: 600),
                                                   duration: CMTime(seconds: clip, preferredTimescale: 600)),
                                       of: audioSource, at: .zero)

        // 0.5 s fade in and out.
        let fadeTime = CMTime(seconds: min(fade, clip / 2), preferredTimescale: 600)
        let parameters = AVMutableAudioMixInputParameters(track: audioTrack)
        parameters.setVolumeRamp(fromStartVolume: 0, toEndVolume: 1, timeRange: CMTimeRange(start: .zero, duration: fadeTime))
        parameters.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0,
                                 timeRange: CMTimeRange(start: CMTime(seconds: clip, preferredTimescale: 600) - fadeTime,
                                                        duration: fadeTime))
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]

        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw MakeError.export
        }
        session.audioMix = mix
        try? FileManager.default.removeItem(at: output)
        try await session.export(to: output, as: .mp4)
    }
}
