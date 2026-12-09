import Foundation

// Batch 9a (B5): the pure numbers behind a tracker tile's glow GIF (desktop: sheet_gif.rs).
enum SheetGlowMath {
    // A colour with parts 0...1.
    struct Colour: Equatable {
        var r: Double
        var g: Double
        var b: Double
    }

    static let frameCount = 12
    // Seconds one frame stays up.
    static let frameDelay: TimeInterval = 0.1

    // A number made from the sheet id. Always the same for the same id (FNV-1a, 64 bit).
    static func seed(for sheetID: String) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in sheetID.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        return hash
    }

    // Three colours that sit together on the colour wheel: the seed picks the first hue (0...359 degrees),
    // the others are 35 and 70 degrees further on.
    static func colours(seed: UInt64) -> [Colour] {
        let first = Double(seed % 360)
        return [0.0, 35.0, 70.0].map { hsv(hue: (first + $0).truncatingRemainder(dividingBy: 360), saturation: 0.75, value: 0.95) }
    }

    // How far round its loop frame `frame` is, 0..<1. Frame 0 -> 0, frame 3 of 12 -> 0.25.
    static func phase(frame: Int, count: Int) -> Double {
        guard count > 0 else { return 0 }
        return Double(((frame % count) + count) % count) / Double(count)
    }

    // The frame after `current`, wrapping.
    static func nextFrame(after current: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return (current + 1) % count
    }

    static func hsv(hue: Double, saturation: Double, value: Double) -> Colour {
        let chroma = value * saturation
        let sector = hue / 60
        let x = chroma * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
        let m = value - chroma
        let (r, g, b): (Double, Double, Double)
        switch Int(sector) {
        case 0: (r, g, b) = (chroma, x, 0)
        case 1: (r, g, b) = (x, chroma, 0)
        case 2: (r, g, b) = (0, chroma, x)
        case 3: (r, g, b) = (0, x, chroma)
        case 4: (r, g, b) = (x, 0, chroma)
        default: (r, g, b) = (chroma, 0, x)
        }
        return Colour(r: r + m, g: g + m, b: b + m)
    }
}
