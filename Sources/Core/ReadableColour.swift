import Foundation

// Shared readability rules for every look (skins review round 2):
//   a. an accent made from the art's colour is always bright enough to read as "on", never as disabled;
//   b. a dark name logo is recognised, so it can get a light edge on dark grounds.
extension CoverColorMath {
    /// Contrast luminance (0 black ... 1 white), as the accessibility guidelines define it.
    static func luminance(_ c: RGBColor) -> Double {
        func linear(_ v: Double) -> Double {
            let x = min(1, max(0, v))
            return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
    }

    /// Contrast between two colours, 1 (same) ... 21 (black on white).
    static func contrast(_ a: RGBColor, _ b: RGBColor) -> Double {
        let x = luminance(a), y = luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /// The lowest luminance of an accent: at least 7:1 on the looks' tinted near-black grounds.
    static let accentFloor = 0.45

    /// The accent for text and icons on a dark ground: the tint's hue, clearly coloured and bright.
    /// A tint with no real hue (grey, black, white, unknown) gives the look's own `fallback`.
    static func readableAccent(_ tint: RGBColor?, fallback: RGBColor) -> RGBColor {
        guard let tint = tint else { return fallback }
        let hsv = toHSV(tint)
        guard hsv.s >= 0.1, hsv.v >= 0.04 else { return fallback }
        let clear = fromHSV(h: hsv.h, s: min(0.7, max(0.35, hsv.s)), v: 1)
        if luminance(clear) >= accentFloor { return clear }
        // Blues and reds are dark even at full brightness: move toward white just far enough.
        var low = 0.0, high = 1.0
        for _ in 0..<20 {
            let mid = (low + high) / 2
            if luminance(towardWhite(clear, amount: mid)) >= accentFloor { high = mid } else { low = mid }
        }
        return towardWhite(clear, amount: high)
    }
}

enum LogoInk {
    /// Below this mean luminance a logo is under about 3:1 on the looks' dark grounds.
    static let darkLimit = 0.16

    /// Mean luminance of what a picture actually draws: see-through pixels do not count, half-clear ones
    /// count half. Pixels are premultiplied R, G, B, A bytes. Nil when nothing is drawn.
    static func luminance(premultiplied rgba: [UInt8]) -> Double? {
        var sum = 0.0, weight = 0.0
        for i in stride(from: 0, to: rgba.count - rgba.count % 4, by: 4) {
            let a = Double(rgba[i + 3])
            guard a > 0 else { continue }
            let c = RGBColor(r: min(1, Double(rgba[i]) / a), g: min(1, Double(rgba[i + 1]) / a),
                             b: min(1, Double(rgba[i + 2]) / a))
            sum += CoverColorMath.luminance(c) * a
            weight += a
        }
        return weight > 0 ? sum / weight : nil
    }

    /// True when the logo would vanish on a dark ground.
    static func needsEdge(premultiplied rgba: [UInt8]) -> Bool {
        guard let l = luminance(premultiplied: rgba) else { return false }
        return l < darkLimit
    }
}
