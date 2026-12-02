import Foundation

// The colour loop the Milk picture takes all its colours from: a port of the desktop's viz_palette.rs.
// Colours are told apart in OKLab, where equal distances look about equally different, so a cover's two
// near-identical reds come out as one and its small but vivid logo still counts.
enum MilkPalette {
    // How many steps the loop of colours is laid out in, for the graphics card.
    static let loopSteps = 256
    // The most colours a palette can have, and how many are always picked however plain the cover.
    static let most = 12
    static let fewest = 3

    // The desktop's ColourTuning, same fields and defaults.
    struct Tuning: Equatable, Codable {
        var saturation: Float = 1
        var brightness: Float = 1
        var contrast: Float = 1
        var hue: Float = 0   // around the wheel, -0.5 ... 0.5 of the way
    }

    // Two colours closer than this are one colour.
    private static let sameColour: Float = 0.06
    // A colour has to cover this much of a cover to count, or this much if it is vivid.
    private static let sharePlain: Float = 0.018
    private static let shareVivid: Float = 0.004
    private static let vividChroma: Float = 0.09

    // A colour in OKLab: lightness and two colour axes.
    struct Lab: Equatable {
        var l: Float = 0
        var a: Float = 0
        var b: Float = 0

        func distance(_ other: Lab) -> Float {
            let dl = l - other.l, da = a - other.a, db = b - other.b
            // How light a colour is counts for less than what colour it is.
            return (0.6 * dl * dl + da * da + db * db).squareRoot()
        }

        var chroma: Float { (a * a + b * b).squareRoot() }
    }

    static func toLinear(_ c: Float) -> Float {
        c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4)
    }

    static func fromLinear(_ value: Float) -> Float {
        let c = value.isNaN ? 0 : min(max(value, 0), 1)
        return c <= 0.0031308 ? c * 12.92 : 1.055 * powf(c, 1.0 / 2.4) - 0.055
    }

    static func labOf(_ rgb: SIMD3<Float>) -> Lab {
        let r = toLinear(rgb.x), g = toLinear(rgb.y), b = toLinear(rgb.z)
        let l0 = 0.41222147 * r + 0.53633254 * g + 0.05144599 * b
        let m0 = 0.2119035 * r + 0.6806995 * g + 0.10739696 * b
        let s0 = 0.08830246 * r + 0.28171884 * g + 0.6299787 * b
        let l = cbrtf(max(l0, 0)), m = cbrtf(max(m0, 0)), s = cbrtf(max(s0, 0))
        return Lab(
            l: 0.21045426 * l + 0.7936178 * m - 0.004072047 * s,
            a: 1.9779985 * l - 2.4285922 * m + 0.4505937 * s,
            b: 0.025904037 * l + 0.78277177 * m - 0.80867577 * s)
    }

    static func rgbOf(_ lab: Lab) -> SIMD3<Float> {
        let l0 = lab.l + 0.39633778 * lab.a + 0.21580376 * lab.b
        let m0 = lab.l - 0.105561346 * lab.a - 0.06385417 * lab.b
        let s0 = lab.l - 0.08948418 * lab.a - 1.2914855 * lab.b
        let l = l0 * l0 * l0, m = m0 * m0 * m0, s = s0 * s0 * s0
        return SIMD3<Float>(
            fromLinear(4.0767417 * l - 3.3077116 * m + 0.23096994 * s),
            fromLinear(-1.268438 * l + 2.6097574 * m - 0.34131938 * s),
            fromLinear(-0.004196086 * l - 0.7034186 * m + 1.7076147 * s))
    }

    // Float to a byte the way Rust's `round() as u8` does: round, then stop at 0 and 255.
    private static func byte(_ value: Float) -> UInt8 {
        if value.isNaN { return 0 }
        let r = value.rounded(.toNearestOrAwayFromZero)
        return UInt8(min(max(r, 0), 255))
    }

    private static func bytes(_ rgb: SIMD3<Float>) -> SIMD3<UInt8> {
        SIMD3<UInt8>(byte(rgb.x * 255), byte(rgb.y * 255), byte(rgb.z * 255))
    }

    private static func labOfBytes(_ c: SIMD3<UInt8>) -> Lab {
        labOf(SIMD3<Float>(Float(c.x) / 255, Float(c.y) / 255, Float(c.z) / 255))
    }

    // The index of the first smallest value (Rust's `min_by` keeps the first of equals).
    private static func firstSmallest(_ count: Int, _ key: (Int) -> Float) -> Int? {
        var best: Int?
        var bestKey: Float = 0
        for i in 0..<count {
            let k = key(i)
            if best == nil || k < bestKey { best = i; bestKey = k }
        }
        return best
    }

    // The cover's main colours (desktop `main_colours`): `pixels` are RGB, usually a 48×48 thumbnail.
    // As many as there really are between `fewest` and `most`, the commonest first.
    static func mainColours(_ pixels: [SIMD3<UInt8>], most limit: Int = 9) -> [SIMD3<UInt8>] {
        let limit = min(max(limit, fewest), most)
        if pixels.isEmpty { return [] }
        let labs = pixels.map(labOfBytes)
        // Started far apart: each new centre is the colour furthest from those already picked, and the
        // first is the most central one.
        var sum = Lab()
        for lab in labs { sum = Lab(l: sum.l + lab.l, a: sum.a + lab.a, b: sum.b + lab.b) }
        let n = Float(labs.count)
        let mean = Lab(l: sum.l / n, a: sum.a / n, b: sum.b / n)
        let first = firstSmallest(labs.count) { labs[$0].distance(mean) } ?? 0
        var centres: [Lab] = [labs[first]]
        var nearest = labs.map { $0.distance(centres[0]) }
        while centres.count < most {
            // The furthest one (Rust's `max_by` keeps the last of equals).
            var far = 0
            var spread = nearest[0]
            for i in 1..<nearest.count where nearest[i] >= spread { far = i; spread = nearest[i] }
            if spread < sameColour * 0.5 { break }
            centres.append(labs[far])
            let farLab = labs[far]
            for i in 0..<nearest.count { nearest[i] = min(nearest[i], labs[i].distance(farLab)) }
        }
        var shares = [UInt32](repeating: 0, count: centres.count)
        for _ in 0..<8 {
            var sums = [Lab](repeating: Lab(), count: centres.count)
            var seen = [UInt32](repeating: 0, count: centres.count)
            for lab in labs {
                let at = firstSmallest(centres.count) { lab.distance(centres[$0]) } ?? 0
                sums[at] = Lab(l: sums[at].l + lab.l, a: sums[at].a + lab.a, b: sums[at].b + lab.b)
                seen[at] += 1
            }
            for i in 0..<centres.count {
                shares[i] = seen[i]
                if seen[i] > 0 {
                    let s = Float(seen[i])
                    centres[i] = Lab(l: sums[i].l / s, a: sums[i].a / s, b: sums[i].b / s)
                }
            }
        }
        // Near-identical colours become one, the commoner standing for both.
        var found: [(lab: Lab, share: UInt32)] = []
        for i in 0..<centres.count where shares[i] > 0 { found.append((lab: centres[i], share: shares[i])) }
        // Commonest first; equal shares keep their order (a plain insertion sort, so it is stable).
        var k = 1
        while k < found.count {
            let item = found[k]
            var j = k - 1
            while j >= 0 && found[j].share < item.share { found[j + 1] = found[j]; j -= 1 }
            found[j + 1] = item
            k += 1
        }
        var kept: [(lab: Lab, share: UInt32)] = []
        for item in found {
            if let at = kept.firstIndex(where: { $0.lab.distance(item.lab) < sameColour }) {
                kept[at].share += item.share
            } else {
                kept.append(item)
            }
        }
        let total = Float(labs.count)
        var picked: [(lab: Lab, share: UInt32)] = kept.filter { item in
            let share = Float(item.share) / total
            return share >= sharePlain || (share >= shareVivid && item.lab.chroma >= vividChroma)
        }
        // Past the limit, what is most different from the rest stays, so a palette keeps its range.
        while picked.count > limit {
            let now = picked
            let score: (Int) -> Float = { at in
                var closest = Float.greatestFiniteMagnitude
                for other in 0..<now.count where other != at {
                    closest = min(closest, now[at].lab.distance(now[other].lab))
                }
                return closest * (Float(now[at].share) / total).squareRoot()
            }
            let weakest = (firstSmallest(now.count - 1) { score($0 + 1) } ?? (now.count - 2)) + 1
            picked.remove(at: weakest)
        }
        // A plain cover still gets a loop to move around: lighter and darker versions of what it has.
        let plain = picked.first?.lab ?? mean
        var step: Float = 1
        while picked.count < fewest {
            let shift = 0.16 * step
            var lighter = plain
            lighter.l = min(plain.l + shift, 0.97)
            var darker = plain
            darker.l = max(plain.l - shift, 0.08)
            let next = (plain.l < 0.5 || picked.count % 2 == 0) ? lighter : darker
            picked.append((lab: next, share: 0))
            step += 0.5
        }
        return picked.map { bytes(rgbOf($0.lab)) }
    }

    // Orders the colours so the loop passes between neighbours in hue and lightness, with the same few
    // jumps whatever order they were found in.
    private static func orderedForLoop(_ colours: [SIMD3<UInt8>]) -> [Lab] {
        var left = colours.map(labOfBytes)
        var order: [Lab] = []
        if left.isEmpty { return order }
        order.append(left.remove(at: 0))
        while !left.isEmpty {
            let last = order[order.count - 1]
            let now = left
            let next = firstSmallest(now.count) { now[$0].distance(last) } ?? 0
            order.append(left.remove(at: next))
        }
        return order
    }

    // A colour after the tuning. Dark colours are lifted, or a dark cover would give a visualizer no one can see.
    private static func tuned(_ lab: Lab, _ tuning: Tuning) -> SIMD3<UInt8> {
        let angle = tuning.hue * Float.pi * 2
        let s = sinf(angle), c = cosf(angle)
        let a = lab.a * c - lab.b * s
        let b = lab.a * s + lab.b * c
        let lifted = 0.44 + lab.l * 0.56
        let l = min(max(((lifted - 0.6) * tuning.contrast + 0.6) * tuning.brightness, 0.05), 0.98)
        return bytes(rgbOf(Lab(l: l, a: a * tuning.saturation, b: b * tuning.saturation)))
    }

    // The loop: loopSteps × RGBA8 bytes (desktop `loop_of`). All white when there are no colours.
    static func loop(_ colours: [SIMD3<UInt8>], tuning: Tuning = Tuning()) -> [UInt8] {
        var out = [UInt8](repeating: 255, count: loopSteps * 4)
        let order = orderedForLoop(colours)
        if order.isEmpty { return out }
        let count = order.count
        for step in 0..<loopSteps {
            let at = Float(step) / Float(loopSteps) * Float(count)
            let index = Int(at) % count
            var t = at - at.rounded(.down)
            t = t * t * (3 - 2 * t)
            let from = order[index], to = order[(index + 1) % count]
            let mixed = Lab(l: from.l + (to.l - from.l) * t, a: from.a + (to.a - from.a) * t, b: from.b + (to.b - from.b) * t)
            let rgb = tuned(mixed, tuning)
            out[step * 4] = rgb.x
            out[step * 4 + 1] = rgb.y
            out[step * 4 + 2] = rgb.z
        }
        return out
    }
}
