import Foundation

// Batch 9e (Sing and record): the small sums behind a take. Pure; pinned by TakeMathTests.
enum TakeMath {
    static let headroom: Float = 0.9
    static let defaultSongGain: Float = 0.8
    static let defaultVoiceGain: Float = 1.0

    // How late the mic is against what the singer hears: input + output + IO buffer latency,
    // each part counted only when finite and >= 0; the sum is capped at 0.5.
    // (0.005, 0.01, 0.0116) -> 0.0266; (-1, .nan, 0.01) -> 0.01; (0.4, 0.4, 0) -> 0.5.
    static func latencySeconds(input: Double, output: Double, ioBuffer: Double) -> Double {
        let input = input.isFinite && input >= 0 ? input : 0
        let output = output.isFinite && output >= 0 ? output : 0
        let ioBuffer = ioBuffer.isFinite && ioBuffer >= 0 ? ioBuffer : 0
        let sum = input + output + ioBuffer
        return min(sum, 0.5)
    }

    // Seconds to whole frames, rounded to nearest: (0.0266, 48000) -> 1277. Not finite or < 0 -> 0.
    static func offsetFrames(seconds: Double, rate: Double) -> Int {
        let x = seconds * rate
        if !seconds.isFinite || !rate.isFinite || seconds < 0 || rate <= 0 || !x.isFinite {
            return 0
        } else {
            return Int(x.rounded())
        }
    }

    // One output sample: x = song * songGain + voice * voiceGain. |x| <= headroom -> x unchanged;
    // above it a soft knee: sign(x) * (0.9 + 0.1 * tanh((|x| - 0.9) / 0.1)), so it never passes 1.
    // (0.5, 0.2, 1, 1) -> 0.7; (1, 1, 1, 1) -> 1.0 (within 1e-6); (-1, -1, 1, 1) -> -1.0 (within 1e-6).
    static func mix(song: Float, voice: Float, songGain: Float, voiceGain: Float) -> Float {
        let x = song * songGain + voice * voiceGain
        let a = abs(x)
        if a <= headroom {
            return x
        } else {
            let soft = headroom + 0.1 * tanh((a - headroom) / 0.1)
            return x < 0 ? -soft : soft
        }
    }

    // Sample by sample; the result is as long as the longer input, a missing sample counts as 0.
    // ([0.5, 0.5], [0.1], 1, 1) -> [0.6, 0.5]; ([], [], 1, 1) -> [].
    static func mix(song: [Float], voice: [Float], songGain: Float, voiceGain: Float) -> [Float] {
        let n = max(song.count, voice.count)
        return (0..<n).map { i in
            mix(song: i < song.count ? song[i] : 0, voice: i < voice.count ? voice[i] : 0, songGain: songGain, voiceGain: voiceGain)
        }
    }

    // Largest |sample| (for the level meter); 0 when empty. [0.1, -0.7, 0.3] -> 0.7.
    static func peak(_ samples: [Float]) -> Float {
        samples.reduce(0) { max($0, abs($1)) }
    }
}
