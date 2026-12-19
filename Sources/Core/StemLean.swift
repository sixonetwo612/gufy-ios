import Foundation

// Lean in to solo (PLAN-lean-in.md): with Stage on, turn toward a part of the band and it gets louder while the
// rest steps back. Pure functions, no allocation, safe on the audio thread. StemProcessor.placeStems calls
// `targets` once per window and glides to the answer with `smooth`.
//
// The angles come from StageInput: already relative to the head, so 0 = the part you are looking at.
//
// Rules that must always hold (pinned in Tests/StemLeanTests.swift):
//   - Lean off (and settled) = every gain is exactly 1, so Stage sounds bit for bit as it did before.
//   - The part you look at is never softer than normal. Every other part is unchanged or softer, never louder.
//   - The voice stands in front, where you look most of the time: looking at it lifts it a little and pulls
//     nobody down, so facing forward is still the whole band.
//   - A part whose slider is at 0 pulls nobody down (looking at silence must not empty the song).
//   - Gains stay in duck...lift, and move smoothly with the angle and with time (no steps, no clicks).
//   - A lift can push peaks over full scale: the tap must run the peak limiter while `leaning` is true.

// What each part's volume is multiplied by.
struct LeanGains: Equatable, Sendable {
    var voice: Float = 1
    var drums: Float = 1
    var bass: Float = 1
    var other: Float = 1

    static let one = LeanGains()
}

enum LeanMath {
    static let coneFull: Float = 20         // degrees either side that count as "looking right at it"
    static let coneEdge: Float = 50         // degrees either side where the effect starts
    static let lift: Float = 1.412538       // +3 dB: drums, bass or other when looked at
    static let frontLift: Float = 1.188502  // +1.5 dB: the voice when looked at
    static let duck: Float = 0.354813       // -9 dB: the rest while a part other than the voice is looked at
    static let smoothing: Float = 0.25      // seconds, one-pole: about 0.75 s from start to settled

    // How much you are looking at a part: 1 within coneFull, 0 from coneEdge on, a smooth curve between.
    // Examples: 0 -> 1, 20 -> 1, -35 -> 0.5, 50 -> 0, 180 -> 0.
    static func focus(angle: Float) -> Float {
        let t = min(1, max(0, (coneEdge - abs(StageMath.wrap(angle))) / (coneEdge - coneFull)))
        return t * t * (3 - 2 * t)
    }

    // One part's gain: lifted by its own focus, pulled down by the strongest other focus. A part that is itself
    // in view is pulled down less, so between two parts both stay near normal.
    @inline(__always)
    private static func gain(focus f: Float, lift: Float, pull: Float) -> Float {
        (1 + f * (lift - 1)) * (1 - pull * (1 - f) * (1 - duck))
    }

    // Where the gains want to be for these angles. Examples (Around, all sliders at 1), as voice, drums, bass, other:
    //   head 0    -> 1.1885, 1, 1, 1                   (the whole band, voice a touch up)
    //   head -55  -> 1, 1, 1, 1                        (nobody in view)
    //   head -75  -> 0.6774, 0.6774, 1.2063, 0.6774    (half way in to the bass)
    //   head -110 -> 0.3548, 0.3548, 1.4125, 0.3548    (solo)
    static func targets(stage: StageInput, levels: StemLevels) -> LeanGains {
        guard stage.lean else { return .one }
        let v = focus(angle: stage.voice), d = focus(angle: stage.drums)
        let b = focus(angle: stage.bass), o = focus(angle: stage.other)
        // How hard each part pulls the others down: not at all when its own slider is at 0.
        let pd = d * min(1, max(0, levels.drums))
        let pb = b * min(1, max(0, levels.bass))
        let po = o * min(1, max(0, levels.other))
        return LeanGains(voice: gain(focus: v, lift: frontLift, pull: max(pd, max(pb, po))),
                         drums: gain(focus: d, lift: lift, pull: max(pb, po)),
                         bass: gain(focus: b, lift: lift, pull: max(pd, po)),
                         other: gain(focus: o, lift: lift, pull: max(pd, pb)))
    }

    // One step of `dt` seconds toward the target. Lands exactly on it once it is within 0.0001.
    // Examples: (1 -> 2, dt = tau) -> 1.632; dt 0 -> unchanged.
    static func smooth(current: LeanGains, target: LeanGains, dt: Float, tau: Float = smoothing) -> LeanGains {
        guard tau > 0 else { return target }
        let k = 1 - expf(-max(0, dt) / tau)
        func step(_ c: Float, _ t: Float) -> Float {
            let next = c + (t - c) * k
            return abs(t - next) < 1e-4 ? t : next
        }
        return LeanGains(voice: step(current.voice, target.voice), drums: step(current.drums, target.drums),
                         bass: step(current.bass, target.bass), other: step(current.other, target.other))
    }
}
