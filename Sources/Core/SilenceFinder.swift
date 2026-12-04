import Foundation

// Finds where the sound starts and stops in a stretch of mono samples (-1...1).
// A 10 ms window is "loud" when the largest absolute sample in it is above `threshold`.
// Windows are counted from frame 0; a last, shorter window counts too.
enum SilenceFinder {
    // -60 dBFS, as a peak per window. Above this is sound (0.0011 is sound, 0.0009 is silence).
    static let threshold: Float = 0.001
    static let windowSeconds = 0.010

    // The first frame of the first loud window; nil when everything is quiet (or `mono` is empty).
    // Example at 44100 Hz (windows of 441 frames): 1.0 s of zeros then a tone -> 44100.
    static func firstSound(_ mono: [Float], rate: Double) -> Int? {
        let window = windowFrames(rate)
        guard let index = loudWindows(mono, window: window).first else { return nil }
        return index * window
    }

    // The frame just past the last loud window (never more than mono.count); nil when everything is quiet.
    // Example at 44100 Hz: 1.0 s zeros + 2.0 s tone + 1.5 s zeros -> 132300.
    static func lastSound(_ mono: [Float], rate: Double) -> Int? {
        let window = windowFrames(rate)
        guard let index = loudWindows(mono, window: window).last else { return nil }
        return min(mono.count, (index + 1) * window)
    }

    // Frames in one window (at least 1).
    private static func windowFrames(_ rate: Double) -> Int {
        return max(1, Int((windowSeconds * rate).rounded()))
    }

    // Indexes of all loud windows, in order.
    private static func loudWindows(_ mono: [Float], window: Int) -> [Int] {
        var result: [Int] = []
        var start = 0
        var index = 0
        while start < mono.count {
            let end = min(mono.count, start + window)
            var loud = false
            var i = start
            while i < end {
                if abs(mono[i]) > threshold { loud = true; break }
                i += 1
            }
            if loud { result.append(index) }
            start = end
            index += 1
        }
        return result
    }
}
