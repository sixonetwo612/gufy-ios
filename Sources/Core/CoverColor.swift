import Foundation

// A colour with red, green and blue between 0 and 1.
struct RGBColor: Codable, Equatable, Hashable {
    var r: Double
    var g: Double
    var b: Double
}

// The pure maths behind the Velvet cover glow: a cover's main colour, worked out
// from a tiny downsampled copy of the picture.
enum CoverColorMath {
    // Mean colour of pixels stored as R, G, B, A bytes (alpha is ignored; covers are opaque).
    static func mean(rgba: [UInt8]) -> RGBColor? {
        let count = rgba.count / 4
        guard count > 0 else { return nil }
        var r = 0.0, g = 0.0, b = 0.0
        for i in 0..<count {
            r += Double(rgba[i * 4])
            g += Double(rgba[i * 4 + 1])
            b += Double(rgba[i * 4 + 2])
        }
        let n = Double(count) * 255.0
        return RGBColor(r: r / n, g: g / n, b: b / n)
    }

    // The cover's main colour: its mean colour with the saturation raised by 1.5.
    static func mainColour(rgba: [UInt8]) -> RGBColor? {
        guard let mean = mean(rgba: rgba) else { return nil }
        return boostSaturation(mean, by: 1.5)
    }

    // Multiplies the saturation (never above 1), keeping hue and brightness.
    static func boostSaturation(_ c: RGBColor, by factor: Double) -> RGBColor {
        let hsv = toHSV(c)
        return fromHSV(h: hsv.h, s: min(1, hsv.s * factor), v: hsv.v)
    }

    // Moves the colour a fraction of the way to white (0 = unchanged, 1 = white).
    static func towardWhite(_ c: RGBColor, amount: Double) -> RGBColor {
        RGBColor(r: c.r + (1 - c.r) * amount,
                 g: c.g + (1 - c.g) * amount,
                 b: c.b + (1 - c.b) * amount)
    }

    // A pleasant stand-in colour for covers without a picture, from the title's hash.
    static func placeholder(hash: UInt64) -> RGBColor {
        fromHSV(h: Double(hash % 360) / 360.0, s: 0.65, v: 0.65)
    }

    // Hue 0...1, saturation 0...1, brightness 0...1.
    static func toHSV(_ c: RGBColor) -> (h: Double, s: Double, v: Double) {
        let hi = max(c.r, c.g, c.b)
        let lo = min(c.r, c.g, c.b)
        let d = hi - lo
        let s = hi == 0 ? 0 : d / hi
        var h = 0.0
        if d > 0 {
            if hi == c.r {
                h = ((c.g - c.b) / d).truncatingRemainder(dividingBy: 6)
            } else if hi == c.g {
                h = (c.b - c.r) / d + 2
            } else {
                h = (c.r - c.g) / d + 4
            }
            h /= 6
            if h < 0 { h += 1 }
        }
        return (h, s, hi)
    }

    static func fromHSV(h: Double, s: Double, v: Double) -> RGBColor {
        let scaled = h * 6
        let sector = floor(scaled)
        let f = scaled - sector
        let p = v * (1 - s)
        let q = v * (1 - s * f)
        let t = v * (1 - s * (1 - f))
        switch Int(sector) % 6 {
        case 0: return RGBColor(r: v, g: t, b: p)
        case 1: return RGBColor(r: q, g: v, b: p)
        case 2: return RGBColor(r: p, g: v, b: t)
        case 3: return RGBColor(r: p, g: q, b: v)
        case 4: return RGBColor(r: t, g: p, b: v)
        default: return RGBColor(r: v, g: p, b: q)
        }
    }
}

// The saved colours, keyed by the cover's thumb path. Stored as a small JSON file.
struct CoverColorTable: Codable, Equatable {
    var colours: [String: RGBColor] = [:]

    func encoded() -> Data? {
        try? JSONEncoder().encode(self)
    }

    static func decode(_ data: Data) -> CoverColorTable? {
        try? JSONDecoder().decode(CoverColorTable.self, from: data)
    }
}
