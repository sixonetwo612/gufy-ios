import Foundation
import UIKit

// The files a speed measurement needs: the big library as library.json and 400 made-up covers,
// saved under the exact names CoverStore looks for. Only used with -SpeedRun.
enum SpeedPrepare {
    // Every cover size the measured screens ask for.
    static let sides = [120, 150, 200, 300, 600]
    private static let version = "1"   // change when the library or the covers change

    private static func coverFile(_ number: Int, side: Int, folder: URL) -> URL {
        let key = CoverStore.key(machine: FakeLibrary.server.machine, thumb: "/speed/cover/\(number)", side: side)
        return folder.appendingPathComponent(key + ".img")
    }

    // Writes what is missing; returns how many files it wrote. Runs off the main thread.
    static func run(speedFolder: URL, coverFolder: URL) -> Int {
        let files = FileManager.default
        let marker = speedFolder.appendingPathComponent("version.txt")
        let cache = LibraryCache(folder: speedFolder)
        let ready = (try? String(contentsOf: marker, encoding: .utf8)) == version
            && files.fileExists(atPath: speedFolder.appendingPathComponent("library.json").path)
            && (0..<SpeedLibrary.coverCount).allSatisfy { number in
                sides.allSatisfy { files.fileExists(atPath: coverFile(number, side: $0, folder: coverFolder).path) }
            }
        if ready { return 0 }
        try? files.createDirectory(at: coverFolder, withIntermediateDirectories: true)
        try? cache.saveLibrary(SpeedLibrary.make())
        let noise = (0..<4).compactMap { noiseTile(seed: UInt64($0 + 1)) }
        DispatchQueue.concurrentPerform(iterations: SpeedLibrary.coverCount) { number in
            autoreleasepool {
                let big = picture(number, noise: noise[number % noise.count])
                for side in sides {
                    let image = side == 600 ? big : resized(big, side: side)
                    try? image.jpegData(compressionQuality: 0.85)?
                        .write(to: coverFile(number, side: side, folder: coverFolder), options: .atomic)
                }
            }
        }
        try? version.write(to: marker, atomically: true, encoding: .utf8)
        return 1 + SpeedLibrary.coverCount * sides.count
    }

    // Removes everything a run wrote, so other tests find the app as before.
    static func cleanUp(speedFolder: URL, coverFolder: URL) {
        for number in 0..<SpeedLibrary.coverCount {
            for side in sides { try? FileManager.default.removeItem(at: coverFile(number, side: side, folder: coverFolder)) }
        }
        try? FileManager.default.removeItem(at: speedFolder)
    }

    private static func renderer(side: Int) -> UIGraphicsImageRenderer {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
    }

    private static func resized(_ image: UIImage, side: Int) -> UIImage {
        renderer(side: side).image { _ in image.draw(in: CGRect(x: 0, y: 0, width: side, height: side)) }
    }

    // A 600 px cover with as much detail as a photo: a gradient, many soft shapes and grain.
    private static func picture(_ number: Int, noise: CGImage) -> UIImage {
        var random = SpeedRandom(seed: UInt64(number) &+ 1_000)
        func colour(_ alpha: CGFloat) -> UIColor {
            UIColor(hue: CGFloat(random.below(360)) / 360, saturation: CGFloat(30 + random.below(70)) / 100,
                    brightness: CGFloat(20 + random.below(80)) / 100, alpha: alpha)
        }
        return renderer(side: 600).image { context in
            let cg = context.cgContext
            let colours = [colour(1).cgColor, colour(1).cgColor, colour(1).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours, locations: nil) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 600, y: 600), options: [])
            }
            for n in 0..<80 {
                let size = CGFloat(10 + random.below(220))
                let rect = CGRect(x: CGFloat(random.below(600)) - size / 2, y: CGFloat(random.below(600)) - size / 2,
                                  width: size, height: size * CGFloat(40 + random.below(120)) / 100)
                cg.setFillColor(colour(CGFloat(15 + random.below(60)) / 100).cgColor)
                if n % 3 == 0 { cg.fill(rect) } else { cg.fillEllipse(in: rect) }
            }
            cg.setBlendMode(.overlay)
            cg.setAlpha(0.5)
            cg.draw(noise, in: CGRect(x: 0, y: 0, width: 256, height: 256), byTiling: true)
        }
    }

    // A square of random grey dots.
    private static func noiseTile(seed: UInt64) -> CGImage? {
        var random = SpeedRandom(seed: seed)
        let bytes = Data((0..<(256 * 256)).map { _ in UInt8(random.below(256)) })
        guard let provider = CGDataProvider(data: bytes as CFData) else { return nil }
        return CGImage(width: 256, height: 256, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 256,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
