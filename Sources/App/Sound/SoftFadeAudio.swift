import Foundation
import Synchronization

// The hand-over between the player and the audio tap for the soft pause and play fade.
// The main thread writes these numbers; the audio thread only reads them (nothing waits).
//  - softTargetBits: the volume factor the sound moves towards (1 = full, 0 = silent), as Float bits.
//  - softSecondsBits: how long a full 0-to-1 move takes, as Float bits (0 = jump at once).
//  - softStartBits + softEpoch: when the epoch number goes up, every tap jumps to the start factor.
let softTargetBits = Atomic<UInt32>(Float(1).bitPattern)
let softSecondsBits = Atomic<UInt32>(Float(0).bitPattern)
let softStartBits = Atomic<UInt32>(Float(1).bitPattern)
let softEpoch = Atomic<Int>(0)

enum SoftFadeAudio {
    // Ease down to silence over `seconds`, from wherever the sound is now.
    static func fadeOut(seconds: Double) {
        softSecondsBits.store(Float(seconds).bitPattern, ordering: .relaxed)
        softTargetBits.store(Float(0).bitPattern, ordering: .relaxed)
    }

    // Ease up to full volume over `seconds`. From silence (a fresh start) or from where a fade-out got to.
    static func fadeIn(seconds: Double, fromSilence: Bool) {
        softSecondsBits.store(Float(seconds).bitPattern, ordering: .relaxed)
        softTargetBits.store(Float(1).bitPattern, ordering: .relaxed)
        if fromSilence {
            softStartBits.store(Float(0).bitPattern, ordering: .relaxed)
            softEpoch.wrappingAdd(1, ordering: .releasing)
        }
    }

    // Full volume at once, no fade. Used whenever a fade must not be left behind.
    static func unity() {
        softSecondsBits.store(Float(0).bitPattern, ordering: .relaxed)
        softTargetBits.store(Float(1).bitPattern, ordering: .relaxed)
        softStartBits.store(Float(1).bitPattern, ordering: .relaxed)
        softEpoch.wrappingAdd(1, ordering: .releasing)
    }
}
