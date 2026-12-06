import Foundation

// Crossfade (phase 12 batch 4): a song change with no AutoMix blend can overlap the end of one song with the
// start of the next, the old one fading out while the new one fades in. It rides on the gapless join (see
// GaplessPlan): the join file becomes [tailSeconds of the outgoing song, untouched][fade seconds of both mixed],
// and FlatBlendFile adds the incoming song after the mixed part. Silence at the edges is cut first (when
// "Skip silence" is on), so the fade runs from last sound to first sound.
//
// Rules that must always hold:
// - Off (0) gives exactly the gapless join: CrossfadePlan.splice(..., fade: 0) == GaplessPlan.splice(...).
// - Album neighbours are never crossfaded (albums that flow stay as recorded).
// - The fade is never longer than a third of either song.
// - The first tailSeconds of the join file are the outgoing song's own samples, so both players play the same
//   audio during the hand-over's 30 ms switch (nothing is heard at the switch).
// - incomingFrom is the first incoming frame NOT already in the join file, so no incoming audio repeats or is lost.
enum CrossfadeRules {
    // Settings key: whole seconds, 0 = off. Nothing stored = off.
    static let key = "playback.crossfade"
    static let choices = [0, 2, 4, 6, 8, 12]

    // The stored choice in seconds; anything not in `choices` (or nothing) -> 0.
    static func chosenSeconds(_ defaults: UserDefaults = .standard) -> Double {
        let stored = defaults.integer(forKey: key)
        return choices.contains(stored) ? Double(stored) : 0
    }

    // The fade for one song change, in seconds.
    // 0 when chosen <= 0 or albumNeighbours; else min(chosen, outSeconds / 3, inSeconds / 3), never below 0.
    // Examples: (6, 240, 200, false) -> 6. (6, 12, 200, false) -> 4. (6, 240, 200, true) -> 0. (0, 240, 200, false) -> 0.
    static func seconds(chosen: Double, outSeconds: Double, inSeconds: Double, albumNeighbours: Bool) -> Double {
        guard chosen > 0, !albumNeighbours else { return 0 }
        return max(0, min(chosen, outSeconds / 3, inSeconds / 3))
    }
}

enum CrossfadePlan {
    // Equal-power gains for frame `frame` of a fade `count` frames long: t = (frame + 0.5) / count,
    // out = cos(t * pi / 2), in = sin(t * pi / 2). count <= 0 -> (0, 1).
    // Example: frame 0 of 2 -> (0.9238795, 0.3826834); frame 1 of 2 -> (0.3826834, 0.9238795).
    static func gains(frame: Int, of count: Int) -> (out: Float, in: Float) {
        guard count > 0 else { return (0, 1) }
        let t = (Double(frame) + 0.5) / Double(count)
        return (Float(cos(t * .pi / 2)), Float(sin(t * .pi / 2)))
    }

    // One channel of the fade: result[i] = out[i] * gains(i, n).out + incoming[i] * gains(i, n).in, clamped to
    // -1...1, with n = min(out.count, incoming.count).
    // Examples: mix([0.5, 0.5], [0, 0]) -> [0.46193975, 0.19134172]. mix([1, 1], [1, 1]) -> [1, 1] (clamped).
    static func mix(out: [Float], incoming: [Float]) -> [Float] {
        let n = min(out.count, incoming.count)
        var result = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let g = gains(frame: i, of: n)
            result[i] = min(1, max(-1, out[i] * g.out + incoming[i] * g.in))
        }
        return result
    }

    // The cut numbers for a crossfaded join. All frames are whole numbers:
    //   tailA = round(tailSeconds * rateA), fadeA = round(fade * rateA)
    //   tailB = round(tailSeconds * rateB), fadeB = round(fade * rateB)
    //   outgoingEnd  = max(0, (endA - tailA - fadeA) / rateA)   (where the join file starts, in the outgoing song)
    //   fromFrame 0, toFrame = tailB + fadeB                     (the join file's length at rateB)
    //   incomingFrom = (startB + fadeB) / rateB                  (the first incoming frame not in the join file)
    //   rate = Int(rateB)
    // The join file: the outgoing song's frames [endA - tailA - fadeA, endA) resampled to rateB and made exactly
    // toFrame long; then its last fadeB frames are mixed (`mix`) with the incoming song's frames [startB, startB + fadeB).
    // fade 0 gives exactly GaplessPlan.splice.
    // Example: (endA 441000, rateA 44100, startB 22050, rateB 44100, fade 4) -> outgoingEnd 5.0, toFrame 220500,
    //   incomingFrom 4.5, blendSeconds 5.0, incomingOffset -0.5.
    // Example: (endA 480000, rateA 48000, startB 0, rateB 44100, fade 2) -> outgoingEnd 7.0, toFrame 132300,
    //   incomingFrom 2.0, incomingOffset -1.0.
    static func splice(endA: Int, rateA: Double, startB: Int, rateB: Double, fade: Double) -> BlendSplice {
        let tailA = Int((GaplessPlan.tailSeconds * rateA).rounded())
        let fadeA = Int((max(0, fade) * rateA).rounded())
        let tailB = Int((GaplessPlan.tailSeconds * rateB).rounded())
        let fadeB = Int((max(0, fade) * rateB).rounded())
        return BlendSplice(outgoingEnd: max(0, Double(endA - tailA - fadeA) / rateA),
                           fromFrame: 0,
                           toFrame: tailB + fadeB,
                           incomingFrom: Double(startB + fadeB) / rateB,
                           rate: Int(rateB))
    }
}
