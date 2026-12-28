import UIKit
import Vision

// "Soundtrack this", the reading half: turns a photo into what PhotoMix needs. All on the phone; nothing is
// written, sent or logged.

// What is kept of a photo while the page is open.
struct PhotoRead: @unchecked Sendable {
    let picture: UIImage    // upright and shrunk, for the screen
    let rgba: [UInt8]       // 64 px wide copy for PhotoMix.look
    let width: Int
    let height: Int
    let labels: [(name: String, confidence: Double)]
}

enum PhotoSound {
    static let bufferWidth = 64
    static let screenSide: CGFloat = 1800   // longest side of the picture shown
    static let visionSide: CGFloat = 1024   // longest side of the copy Vision looks at

    // Off the main thread. nil: the picture has no pixels.
    static func read(_ image: UIImage) async -> PhotoRead? {
        await Task.detached(priority: .userInitiated) { () -> PhotoRead? in
            guard let picture = shrunk(image, longest: screenSide),
                  let small = shrunk(picture, longest: visionSide)?.cgImage,
                  let buffer = pixels(small) else { return nil }
            return PhotoRead(picture: picture, rgba: buffer.rgba, width: buffer.width, height: buffer.height,
                             labels: labels(of: small))
        }.value
    }

    // An upright, opaque copy whose longest side is at most `longest` pixels (drawing fixes the orientation).
    static func shrunk(_ image: UIImage, longest: CGFloat) -> UIImage? {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        guard pixels.width >= 1, pixels.height >= 1 else { return nil }
        let scale = min(1, longest / max(pixels.width, pixels.height))
        let size = CGSize(width: max(1, (pixels.width * scale).rounded()),
                          height: max(1, (pixels.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    // sRGB RGBA bytes, 64 wide, height by aspect, rows from the top, no padding.
    static func pixels(_ image: CGImage) -> (rgba: [UInt8], width: Int, height: Int)? {
        let width = bufferWidth
        let height = max(1, Int((Double(width) * Double(image.height) / Double(max(1, image.width))).rounded()))
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let drawn = rgba.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? (rgba, width, height) : nil
    }

    // Vision's scene names. It may not work (the simulator): then there are none and the colours decide.
    private static func labels(of image: CGImage) -> [(name: String, confidence: Double)] {
        let request = VNClassifyImageRequest()
        do { try VNImageRequestHandler(cgImage: image, options: [:]).perform([request]) } catch { return [] }
        return (request.results ?? []).filter { $0.confidence >= 0.1 }
            .map { (name: $0.identifier, confidence: Double($0.confidence)) }
    }

    // The demo photo (-FakePhoto): a dark blue night on the left, a warm sun on the right.
    static func demoPicture() -> UIImage {
        let size = CGSize(width: 1200, height: 1000)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            func fill(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ rect: CGRect, round: Bool = false) {
                UIColor(red: r, green: g, blue: b, alpha: 1).setFill()
                if round { context.cgContext.fillEllipse(in: rect) } else { context.fill(rect) }
            }
            fill(0.04, 0.07, 0.20, CGRect(x: 0, y: 0, width: 600, height: 1000))
            for (x, y) in [(90, 130), (240, 320), (430, 90), (510, 470), (150, 620), (360, 780)] {
                fill(0.75, 0.80, 0.95, CGRect(x: x, y: y, width: 9, height: 9), round: true)
            }
            fill(0.98, 0.62, 0.20, CGRect(x: 600, y: 0, width: 600, height: 1000))
            fill(1.0, 0.90, 0.45, CGRect(x: 690, y: 290, width: 420, height: 420), round: true)
        }
    }
}

// Where a touch on a scaled-to-fill, centred picture lands in the whole photo, and back.
enum PhotoCrop {
    // The rectangle the whole picture takes, in the view's own coordinates (it sticks out on one axis).
    static func drawn(view: CGSize, image: CGSize) -> CGRect {
        guard view.width > 0, view.height > 0, image.width > 0, image.height > 0 else { return .zero }
        let scale = max(view.width / image.width, view.height / image.height)
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        return CGRect(x: (view.width - size.width) / 2, y: (view.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    // A point in the view to 0...1 of the whole photo, from the top left.
    static func unit(_ point: CGPoint, view: CGSize, image: CGSize) -> CGPoint {
        let rect = drawn(view: view, image: image)
        guard rect.width > 0, rect.height > 0 else { return CGPoint(x: 0.5, y: 0.5) }
        return CGPoint(x: min(1, max(0, (point.x - rect.minX) / rect.width)),
                       y: min(1, max(0, (point.y - rect.minY) / rect.height)))
    }

    // The other way, for drawing the ring.
    static func point(_ unit: CGPoint, view: CGSize, image: CGSize) -> CGPoint {
        let rect = drawn(view: view, image: image)
        return CGPoint(x: rect.minX + unit.x * rect.width, y: rect.minY + unit.y * rect.height)
    }
}
