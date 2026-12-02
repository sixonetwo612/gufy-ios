import Foundation

// Small, testable maths that keeps song starts, AutoMix blends and their ends free of clicks.
// Everything here is plain numbers (no allocation), so the audio thread may call it.
enum SmoothTransition {
    // How long a fresh tap fades its sound in from silence.
    static let fadeInSeconds = 0.020

    // The stop point of the outgoing song is set on this time scale: 7,056,000 ticks a second is a whole
    // number of ticks for one frame at 44,100 Hz (160) and at 48,000 Hz (147), so the stop lands exactly
    // on the blend's first sample. (A 1/600 s scale can be up to 40 samples off, which is a click.)
    static let exactTimescale: Int32 = 7_056_000

    // Frames in the fade-in at this sample rate (20 ms: 882 at 44,100 Hz, 960 at 48,000 Hz).
    static func fadeInFrames(sampleRate: Double) -> Int {
        guard sampleRate.isFinite, sampleRate > 0 else { return 0 }
        return Int((sampleRate * fadeInSeconds).rounded())
    }

    // The volume factor for a frame: 0 at frame 0, a straight line up to 1 at frame `total`, then 1.
    // It never goes above 1 or below 0.
    static func fadeGain(frame: Int, total: Int) -> Float {
        if total <= 0 || frame >= total { return 1 }
        if frame <= 0 { return 0 }
        return Float(frame) / Float(total)
    }

    // Fades `count` samples in place. `startFrame` is the frame number of samples[0] within the fade.
    static func applyFadeIn(samples: UnsafeMutablePointer<Float>, count: Int, startFrame: Int, total: Int) {
        if total <= 0 || startFrame >= total { return }
        var i = 0
        while i < count {
            let frame = startFrame + i
            if frame >= total { return }
            samples[i] *= fadeGain(frame: frame, total: total)
            i += 1
        }
    }

    // The voice part of Karaoke is off for the blend stretch of an AutoMix item (frames before `notBefore`).
    // When the blend is over it must come in gently, not jump: 0 at `notBefore`, 1 after `total` frames.
    // With notBefore = 0 (an ordinary song) it is always 1: nothing changes.
    static func voiceEntryGain(songFrame: Int, notBefore: Int, total: Int) -> Float {
        if notBefore <= 0 { return 1 }
        return fadeGain(frame: songFrame - notBefore, total: total)
    }
}
