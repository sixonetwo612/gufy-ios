import Foundation
import Accelerate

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
        guard sampleRate > 0, fps > 0, bars > 0 else { return [] }
        let frames = Int((Double(samples.count) / sampleRate * Double(fps)).rounded(.down))
        guard frames > 0 else { return [] }

        let n = fftSize
        let half = n / 2
        let log2n = vDSP_Length(log2(Double(n)))
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else { return [] }
        defer { vDSP_destroy_fftsetup(setup) }

        // Hann window: 0.5 - 0.5 cos(2 pi i / N).
        let window: [Float] = (0..<n).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(n))) }
        // Which bar each FFT bin (1..<half) belongs to.
        var barOfBin = [Int](repeating: 0, count: half)
        for k in 1..<half { barOfBin[k] = bar(forHz: Double(k) * sampleRate / Double(n), bars: bars) }

        var frame = [Float](repeating: 0, count: n)
        var real = [Float](repeating: 0, count: half)
        var imag = [Float](repeating: 0, count: half)
        var previous = [Float](repeating: 0, count: bars)
        var rows: [[Float]] = []
        rows.reserveCapacity(frames)

        for f in 0..<frames {
            // Copy the samples for this frame (zero padded past the end) and apply the window.
            let from = Int(Double(f) * sampleRate / Double(fps))
            for i in 0..<n {
                let at = from + i
                frame[i] = at < samples.count ? samples[at] * window[i] : 0
            }
            // Pack the real samples as pairs and run the real FFT in place.
            real.withUnsafeMutableBufferPointer { realPtr in
                imag.withUnsafeMutableBufferPointer { imagPtr in
                    var split = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                    frame.withUnsafeBufferPointer { framePtr in
                        framePtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                            vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
                        }
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(kFFTDirection_Forward))
                }
            }
            // Biggest magnitude per bar (the zrip output is scaled by 2, so divide it out).
            var peak = [Float](repeating: 0, count: bars)
            for k in 1..<half {
                let magnitude = (real[k] * real[k] + imag[k] * imag[k]).squareRoot() / 2
                let b = barOfBin[k]
                if magnitude > peak[b] { peak[b] = magnitude }
            }
            var row = [Float](repeating: 0, count: bars)
            for b in 0..<bars {
                var height: Float = 0
                if peak[b] > 0 {
                    let db = 20 * log10(peak[b] / Float(half))
                    height = min(1, max(0, (db + 60) / 60))
                }
                if f > 0 { height = max(height, previous[b] * fallPerFrame) }
                row[b] = height
            }
            previous = row
            rows.append(row)
        }
        return rows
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
