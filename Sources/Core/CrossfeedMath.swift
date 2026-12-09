import Foundation

// Batch 9b: crossfeed for headphones, the desktop player's crossfeed.rs. A little of each channel, low-passed by
// one pole at 700 Hz, is mixed into the other, so the sound sits where speakers would put it:
//   outLeft  = (left  + amount * low(right)) / (1 + amount)
//   outRight = (right + amount * low(left))  / (1 + amount)
// Rules that must always hold (pinned in Tests/CrossfeedMathTests.swift):
//  - Amount 0 with nothing left to glide: the samples are not touched at all (bit for bit), filter memory cleared.
//  - The amount never jumps: it moves at most `stepPerFrame` per frame, so any change ends within `glideFrames`
//    frames and switching on, off or between strengths never clicks.
//  - Output stays within -1...1. No allocation, no locks (it runs on the audio thread inside the EQ tap).
enum CrossfeedMath {
    static let cornerHz = 700.0
    static let glideFrames = 1024
    static let maxAmount: Float = 0.5
    static let stepPerFrame: Float = maxAmount / Float(glideFrames)
    static let strengths = [0.2, 0.3, 0.45]
    static let strengthLabels = ["Light", "Normal", "Strong"]

    /// The one-pole smoothing factor for a sample rate (rates under 8000 are read as 8000).
    static func smoothing(sampleRate: Double) -> Float {
        let rate = max(8000, sampleRate)
        return Float(1 - exp(-2 * Double.pi * cornerHz / rate))
    }

    /// The amount the tap should move to. 0 when off, or when it is only for headphones and they are not the
    /// output. The strength is clamped to 0...maxAmount.
    static func wantedAmount(on: Bool, strength: Double, headphonesOnly: Bool, onHeadphones: Bool) -> Float {
        guard on, !headphonesOnly || onHeadphones else { return 0 }
        return min(maxAmount, max(0, Float(strength)))
    }
}

// One tap's crossfeed: the filter memory and the amount in use. Lives inside EQTapContext.
struct CrossfeedState {
    private(set) var lowLeft: Float = 0
    private(set) var lowRight: Float = 0
    private(set) var amount: Float = 0
    private(set) var smoothing: Float = CrossfeedMath.smoothing(sampleRate: 44_100)

    /// A new song (tap prepare): cold filters, and the amount starts where it is wanted (the song's own fade-in
    /// hides the start; a blend item carries on at the same amount as the song before).
    mutating func reset(sampleRate: Double, amount wanted: Float) {
        lowLeft = 0
        lowRight = 0
        amount = min(CrossfeedMath.maxAmount, max(0, wanted))
        smoothing = CrossfeedMath.smoothing(sampleRate: sampleRate)
    }

    /// Works `count` frames of separate left and right samples in place, gliding the amount towards `target`.
    mutating func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>,
                          count: Int, target: Float) {
        let target = min(CrossfeedMath.maxAmount, max(0, target))
        if amount == 0 && target == 0 {
            lowLeft = 0
            lowRight = 0
            return
        }
        let step = CrossfeedMath.stepPerFrame
        let k = smoothing
        var lowL = lowLeft
        var lowR = lowRight
        var a = amount
        var scale = 1 / (1 + a)
        for i in 0..<count {
            if a != target {
                a = a < target ? min(target, a + step) : max(target, a - step)
                scale = 1 / (1 + a)
            }
            let l = left[i]
            let r = right[i]
            lowL += k * (l - lowL)
            lowR += k * (r - lowR)
            left[i] = min(1, max(-1, (l + a * lowR) * scale))
            right[i] = min(1, max(-1, (r + a * lowL) * scale))
        }
        // Keep tiny filter values from turning into slow denormal numbers during silence.
        lowLeft = abs(lowL) < 1e-20 ? 0 : lowL
        lowRight = abs(lowR) < 1e-20 ? 0 : lowR
        amount = a
    }
}
