import CoreGraphics
import Foundation

// Batch 9a (L2): the numbers behind the alternate covers slideshow (desktop: alt_covers.rs).
// Pinned by Tests/AltCoverMathTests.swift.
enum AltCoverMath {
    // At most this many own pictures per album.
    static let maxPictures = 10

    // The time between slides for the "seconds" setting: 0 (or below) means the slideshow is off -> nil;
    // else the seconds clamped to 1...600. 0 -> nil, -3 -> nil, 8 -> 8, 1000 -> 600.
    static func interval(seconds: Int) -> TimeInterval? {
        seconds <= 0 ? nil : TimeInterval(min(max(seconds, 1), 600))
    }

    // The slide after `current` among `count` slides, wrapping to 0. count <= 0 -> 0; current outside 0..<count -> 0.
    // (0, 3) -> 1, (2, 3) -> 0, (5, 3) -> 0, (-1, 3) -> 0, (0, 1) -> 0, (0, 0) -> 0.
    static func nextIndex(after current: Int, count: Int) -> Int {
        guard count > 0, current >= 0, current < count else { return 0 }
        return (current + 1) % count
    }

    // How many more pictures fit: maxPictures - count, never below 0. 0 -> 10, 7 -> 3, 10 -> 0, 12 -> 0.
    static func roomLeft(count: Int) -> Int {
        max(maxPictures - count, 0)
    }

    // The centred square crop of a picture: side = min(width, height), x = (width - side) / 2, y = (height - side) / 2.
    // (400, 300) -> (50, 0, 300, 300); (300, 500) -> (0, 100, 300, 300); (0, 10) -> (0, 5, 0, 0); a negative size
    // counts as 0.
    static func centreSquare(width: CGFloat, height: CGFloat) -> CGRect {
        let w = max(width, 0), h = max(height, 0), side = min(w, h)
        return CGRect(x: (w - side) / 2, y: (h - side) / 2, width: side, height: side)
    }
}
