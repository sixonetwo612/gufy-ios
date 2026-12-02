import Foundation
import CoreGraphics

// The maths for the slow sideways drift over a still cover (used to make a tall lock screen video).
enum TallCoverPath {
    // Sideways position over time: -1 (left edge) ... +1 (right edge). Starts and ends at 0,
    // so a clip of exactly `loop` seconds repeats without a jump.
    static func offset(t: Double, loop: Double) -> Double {
        return -sin(2 * Double.pi * t / loop)
    }

    // Where the picture is drawn in the output (top-left origin). The picture fills the output
    // (no empty bars) and slides sideways by `offset`; it is never moved up or down.
    static func frame(image: CGSize, out: CGSize, offset: Double) -> CGRect {
        guard image.width > 0, image.height > 0 else { return CGRect(origin: .zero, size: out) }
        let scale = max(out.width / image.width, out.height / image.height)
        let w = image.width * scale
        let h = image.height * scale
        let travel = w - out.width
        // Only pan when the picture is wider than the output.
        let x = travel > 0 ? -(travel / 2) * (1 + offset) : (out.width - w) / 2
        let y = (out.height - h) / 2
        return CGRect(x: x, y: y, width: w, height: h)
    }
}
