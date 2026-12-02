import Foundation
import CoreGraphics

// The three versions of the "Breathe" look. All of them zoom in slowly and back out;
// they differ only in whether the picture also leans a little to one side.
enum TallCoverStyle: Int, CaseIterable {
    case centre = 0, left = 1, right = 2

    // -1 = lean toward the left, 0 = stay centred, +1 = lean toward the right.
    var direction: Double {
        switch self {
        case .centre: return 0
        case .left: return -1
        case .right: return 1
        }
    }
}

// The maths for the slow "Breathe" motion over a still cover (used to make a tall lock screen video).
enum TallCoverPath {
    // Part of the cache key. Bump it whenever the look changes, so old videos are never reused.
    static let revision = 2

    // Which version an album gets. Uses FNV-1a (a tiny fixed hash) over the key's UTF-8 bytes,
    // so the same album always gets the same answer. Swift's hashValue is NOT used: it changes every launch.
    static func style(albumKey: String) -> TallCoverStyle {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in albumKey.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return TallCoverStyle(rawValue: Int(hash % 3)) ?? .centre
    }

    // Smooth 0 -> 1 -> 0 curve over one loop. p is the loop position, 0...1.
    // It is 0 at both ends with zero speed, and 1 in the middle.
    static func ease(_ p: Double) -> Double {
        (1 - cos(2 * Double.pi * p)) / 2
    }

    // How the picture is placed at one moment.
    struct Pose: Equatable {
        var zoom: Double      // 1.0 = normal, 1.06 = 6 % bigger
        var offsetX: Double   // -1...+1 across the sideways overflow
        var offsetY: Double   // -1...+1 across the up/down overflow
    }

    // The pose at time t seconds in a clip of `loop` seconds. Starts and ends standing still.
    static func pose(style: TallCoverStyle, t: Double, loop: Double) -> Pose {
        let e = ease(t / loop)
        return Pose(zoom: 1 + 0.06 * e, offsetX: style.direction * 0.2 * e, offsetY: 0)
    }

    // Where the picture is drawn in the output (top-left origin). The picture always fills the
    // output (no empty bars). Positions are not rounded, so the tiny motion stays smooth.
    static func frame(image: CGSize, out: CGSize, pose: Pose) -> CGRect {
        guard image.width > 0, image.height > 0 else { return CGRect(origin: .zero, size: out) }
        let scale = max(out.width / image.width, out.height / image.height) * pose.zoom
        let w = image.width * scale
        let h = image.height * scale
        let travelX = w - out.width
        let travelY = h - out.height
        // Only move along a side where the picture is bigger than the output.
        let x = travelX > 0 ? -(travelX / 2) * (1 + pose.offsetX) : (out.width - w) / 2
        let y = travelY > 0 ? -(travelY / 2) * (1 + pose.offsetY) : (out.height - h) / 2
        return CGRect(x: x, y: y, width: w, height: h)
    }
}
