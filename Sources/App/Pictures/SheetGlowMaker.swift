import CoreGraphics
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

// Batch 9a (B5): makes a sheet's looping glow (three seeded colours, the artist's name across it) once,
// saves it as a GIF in Caches/sheet_gifs and reads it back on later launches. Everything here is
// meant to run off the main thread.
enum SheetGlowMaker {
    // Where a sheet's GIF is kept. The id is made safe for use in a file name.
    static func file(for sheetID: String, in caches: URL? = nil) -> URL {
        let base = caches ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let safe = String(sheetID.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" })
        return base.appendingPathComponent("sheet_gifs", isDirectory: true).appendingPathComponent("\(safe).gif")
    }

    // The frames to show. `full` false gives only the first (a still tile). Reads the saved GIF when there is
    // one; otherwise makes the frames (and, when `full`, saves them).
    static func frames(sheetID: String, artist: String, pixels: Int, full: Bool, caches: URL? = nil) -> [UIImage] {
        let url = file(for: sheetID, in: caches)
        let saved = read(url, onlyFirst: !full)
        if !saved.isEmpty { return saved }
        let count = full ? SheetGlowMath.frameCount : 1
        let made = (0..<count).compactMap { render(sheetID: sheetID, artist: artist, pixels: pixels, frame: $0) }
        if full, made.count == count { write(made, to: url) }
        return made.map { UIImage(cgImage: $0) }
    }

    // One frame: a dark ground, three soft colour blobs circling, the name across the middle.
    static func render(sheetID: String, artist: String, pixels: Int, frame: Int) -> CGImage? {
        let side = CGFloat(max(32, pixels))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let cg = context.cgContext
            let space = CGColorSpaceCreateDeviceRGB()
            UIColor(red: 0.07, green: 0.04, blue: 0.1, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: side, height: side))
            let colours = SheetGlowMath.colours(seed: SheetGlowMath.seed(for: sheetID))
            let phase = SheetGlowMath.phase(frame: frame, count: SheetGlowMath.frameCount)
            for (n, colour) in colours.enumerated() {
                // Each blob goes once round the tile per loop, so the last frame leads back to the first.
                let angle = 2 * Double.pi * (phase + Double(n) / 3)
                let centre = CGPoint(x: side / 2 + CGFloat(cos(angle)) * side * 0.22,
                                     y: side / 2 + CGFloat(sin(angle)) * side * 0.22)
                let inner = UIColor(red: colour.r, green: colour.g, blue: colour.b, alpha: 0.85).cgColor
                let outer = UIColor(red: colour.r, green: colour.g, blue: colour.b, alpha: 0).cgColor
                if let gradient = CGGradient(colorsSpace: space, colors: [inner, outer] as CFArray, locations: [0, 1]) {
                    cg.drawRadialGradient(gradient, startCenter: centre, startRadius: 0,
                                          endCenter: centre, endRadius: side * 0.6, options: [])
                }
            }
            drawName(artist, side: side)
        }
        return image.cgImage
    }

    // The artist's name, as big as fits the tile, white with a soft shadow.
    private static func drawName(_ name: String, side: CGFloat) {
        guard !name.isEmpty else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.6)
        shadow.shadowBlurRadius = side * 0.02
        let width = side * 0.86
        var size = side * 0.17
        var attributes: [NSAttributedString.Key: Any] = [:]
        var box = CGRect.zero
        while size >= side * 0.07 {
            attributes = [.font: UIFont.systemFont(ofSize: size, weight: .heavy), .foregroundColor: UIColor.white,
                          .paragraphStyle: paragraph, .shadow: shadow]
            box = (name as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                  options: [.usesLineFragmentOrigin], attributes: attributes, context: nil)
            if box.height <= side * 0.7 { break }
            size -= side * 0.01
        }
        let rect = CGRect(x: (side - width) / 2, y: (side - box.height) / 2, width: width, height: box.height)
        (name as NSString).draw(with: rect, options: [.usesLineFragmentOrigin], attributes: attributes, context: nil)
    }

    // Saves the frames as a looping GIF.
    static func write(_ frames: [CGImage], to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let target = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else { return }
        let loop = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]]
        CGImageDestinationSetProperties(target, loop as CFDictionary)
        let each = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: SheetGlowMath.frameDelay]]
        for frame in frames { CGImageDestinationAddImage(target, frame, each as CFDictionary) }
        if !CGImageDestinationFinalize(target) { try? FileManager.default.removeItem(at: url) }
    }

    // Reads a saved GIF back (empty when there is none).
    static func read(_ url: URL, onlyFirst: Bool) -> [UIImage] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return [] }
        let count = onlyFirst ? min(1, CGImageSourceGetCount(source)) : CGImageSourceGetCount(source)
        return (0..<count).compactMap { CGImageSourceCreateImageAtIndex(source, $0, nil) }.map { UIImage(cgImage: $0) }
    }
}
