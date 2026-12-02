import Foundation
import AVFoundation
import CoreGraphics
import CoreVideo

// For the demo (-FakePlex -FakeMotion): one short looping video made on the spot, so the UI test
// exercises the real player path without any network. 256x256, 2 seconds, a colour gradient that
// slowly turns with a ball moving across it. It is written once to Caches and reused.
enum FakeMotionVideo {
    static let size = 256
    static let framesPerSecond = 30
    static let seconds = 2

    // The file, made the first time it is asked for. nil if the writer failed.
    static func file() async -> URL? {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let url = folder.appendingPathComponent("fake-motion-cover.mp4")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        return await Task.detached(priority: .utility) { () -> URL? in
            let temp = folder.appendingPathComponent("fake-motion-cover-\(UUID().uuidString).part.mp4")
            guard await write(to: temp) else {
                try? FileManager.default.removeItem(at: temp)
                return nil
            }
            try? FileManager.default.removeItem(at: url)
            do {
                try FileManager.default.moveItem(at: temp, to: url)
            } catch {
                // Another call may have finished first: use its file.
                try? FileManager.default.removeItem(at: temp)
                return FileManager.default.fileExists(atPath: url.path) ? url : nil
            }
            return url
        }.value
    }

    private static func write(to url: URL) async -> Bool {
        try? FileManager.default.removeItem(at: url)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return false }
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: size,
            AVVideoHeightKey: size,
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: size,
                kCVPixelBufferHeightKey as String: size,
            ])
        guard writer.canAdd(input) else { return false }
        writer.add(input)
        guard writer.startWriting() else { return false }
        writer.startSession(atSourceTime: .zero)

        let total = framesPerSecond * seconds
        for index in 0..<total {
            while !input.isReadyForMoreMediaData {
                try? await Task.sleep(nanoseconds: 2_000_000)
            }
            guard let buffer = makeFrame(progress: Double(index) / Double(total)) else { return false }
            let time = CMTime(value: CMTimeValue(index), timescale: CMTimeScale(framesPerSecond))
            if !adaptor.append(buffer, withPresentationTime: time) { return false }
        }
        input.markAsFinished()
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            writer.finishWriting { done.resume() }
        }
        return writer.status == .completed
    }

    // One picture. `progress` runs 0..<1 over the whole video, and everything is back where it
    // started at 1, so the loop has no jump.
    private static func makeFrame(progress: Double) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(nil, size, size, kCVPixelFormatType_32BGRA, nil, &buffer)
        guard status == kCVReturnSuccess, let pixels = buffer else { return nil }
        CVPixelBufferLockBaseAddress(pixels, [])
        defer { CVPixelBufferUnlockBaseAddress(pixels, []) }
        let bitmap = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(pixels), width: size, height: size, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: bitmap) else { return nil }

        // The gradient: its two colours turn once round the colour wheel over the video.
        let angle = progress * 2 * Double.pi
        func colour(_ shift: Double) -> CGColor {
            let hue = (progress + shift).truncatingRemainder(dividingBy: 1)
            return hsv(hue: hue, saturation: 0.7, value: 0.95)
        }
        let colours = [colour(0), colour(0.33)] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours, locations: [0, 1]) {
            let s = Double(size)
            let start = CGPoint(x: s / 2 + cos(angle) * s / 2, y: s / 2 + sin(angle) * s / 2)
            let end = CGPoint(x: s / 2 - cos(angle) * s / 2, y: s / 2 - sin(angle) * s / 2)
            context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        // A white ball going round in a circle.
        let s = Double(size)
        let ballX = s / 2 + cos(angle) * s * 0.28
        let ballY = s / 2 + sin(angle * 2) * s * 0.2
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.9))
        context.fillEllipse(in: CGRect(x: ballX - s * 0.1, y: ballY - s * 0.1, width: s * 0.2, height: s * 0.2))
        return pixels
    }

    private static func hsv(hue: Double, saturation: Double, value: Double) -> CGColor {
        let h = hue * 6
        let i = Int(h) % 6
        let f = h - Double(Int(h))
        let p = value * (1 - saturation)
        let q = value * (1 - f * saturation)
        let t = value * (1 - (1 - f) * saturation)
        let (r, g, b): (Double, Double, Double)
        switch i {
        case 0: (r, g, b) = (value, t, p)
        case 1: (r, g, b) = (q, value, p)
        case 2: (r, g, b) = (p, value, t)
        case 3: (r, g, b) = (p, q, value)
        case 4: (r, g, b) = (t, p, value)
        default: (r, g, b) = (value, p, q)
        }
        return CGColor(red: r, green: g, blue: b, alpha: 1)
    }
}
