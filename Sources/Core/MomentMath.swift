import Foundation

// Batch 9d: song moments (pure). Pinned by MomentMathTests. window, bar and MomentList are written in the
// contract; levels is builder B3's.
enum MomentMath {
    static let length = 15.0          // seconds in a moment
    static let fps = 30               // frames per second of a moment video
    static let bars = 24              // visualizer bars in a moment video
    static let lowHz = 60.0           // the first bar starts here...
    static let highHz = 12_000.0      // ...and the last ends here (log spaced)
    static let fallPerFrame: Float = 0.85   // a bar falls to at most 85% of its last height each frame
    static let fftSize = 1024         // samples looked at per frame

    // The moment saved at `position` seconds into a song `duration` seconds long: it mostly looks back,
    // since you save what you just heard. start = clamp(position - 12, 0, duration - length), rounded to 0.1 s;
    // length = MomentMath.length. A song shorter than length gives start 0, length duration.
    // Under 3 s of song (or a duration that is not finite) gives nil.
    // Examples: (60, 200) -> (48, 15); (5, 200) -> (0, 15); (199, 200) -> (185, 15); (8, 10) -> (0, 10); (1, 2) -> nil.
    static func window(position: Double, duration: Double) -> (start: Double, length: Double)? {
        guard duration.isFinite, position.isFinite, duration >= 3 else { return nil }
        if duration <= length { return (0, duration) }
        let raw = min(max(0, position - 12), duration - length)
        return ((raw * 10).rounded() / 10, length)
    }

    // The bar (0..<bars) a frequency falls in: floor(log(hz / lowHz) / log(highHz / lowHz) * bars), clamped.
    // Examples (24 bars): 60 Hz -> 0, 12 kHz -> 23, 1 kHz -> 12, 30 Hz -> 0, 20 kHz -> 23.
    static func bar(forHz hz: Double, bars: Int = MomentMath.bars) -> Int {
        guard hz > lowHz else { return 0 }
        let at = Int((log(hz / lowHz) / log(highHz / lowHz) * Double(bars)).rounded(.down))
        return min(bars - 1, max(0, at))
    }

    // Visualizer heights for a moment video, one row of `bars` values in 0...1 per frame.
    // Frames: Int((Double(samples.count) / sampleRate * Double(fps)).rounded(.down)).
    // Frame f looks at `fftSize` samples from Int(Double(f) * sampleRate / Double(fps)) (zero padded at the end),
    // Hann windowed, FFT (Accelerate vDSP), magnitude per bin; bar b = the largest magnitude of the bins whose
    // centre frequency has bar(forHz:) == b (0 when no bin falls there). Height = clamp((20 * log10(mag / (fftSize / 2))
    // + 60) / 60, 0, 1) (a full-scale sine reads about 1, -60 dB and below reads 0). Then falling: height =
    // max(height, previousHeightOfThisBar * fallPerFrame) (frame 0 has no previous).
    // Rules: silence -> every value 0; a 1 kHz sine -> each frame's tallest bar is bar(forHz: 1000);
    // every value is in 0...1; no frames for fewer samples than one frame; sampleRate <= 0 -> [].
    static func levels(samples: [Float], sampleRate: Double, fps: Int = MomentMath.fps,
                       bars: Int = MomentMath.bars) -> [[Float]] {
        // TODO(B3)
        return []
    }
}

// The saved moments, newest first (pure list rules; MomentsModel keeps it on disk).
struct MomentList: Codable, Equatable {
    static let cap = 200

    var items: [Moment] = []

    // Puts `moment` first. A moment of the same song whose start is within 3 s is replaced (taken out first).
    // Over `cap`, the oldest (last) ones are dropped.
    mutating func add(_ moment: Moment) {
        items.removeAll { $0.trackKey == moment.trackKey && abs($0.start - moment.start) < 3 }
        items.insert(moment, at: 0)
        if items.count > MomentList.cap { items.removeLast(items.count - MomentList.cap) }
    }

    mutating func remove(id: String) {
        items.removeAll { $0.id == id }
    }
}
