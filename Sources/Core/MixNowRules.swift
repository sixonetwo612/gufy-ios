import Foundation

// "Mix into this now": the plain numbers and the "can we mix right now?" decision.
// No player, no files, no network in here, so it is easy to test.
enum MixNowRules {
    // The blend may start no earlier than this many seconds after the tap (the playhead + 12 s).
    static let leadSeconds = 12.0
    // If no blend is lined up this many seconds after the tap, the song is simply skipped to.
    static let waitSeconds = 25.0

    // The earliest second of the playing song where the blend may start.
    static func earliest(position: Double) -> Double {
        return position + leadSeconds
    }

    // Why a blend cannot be made right now, or nil when it can. The words go to the log.
    //   position / outgoingDuration - the playhead and the length of the song playing (seconds)
    //   incomingDuration            - the length of the song to mix into (seconds)
    // Under 8 s and repeat-one are never blended (as always). The blend must also start at least
    // `BlendHandover.endMargin` (0.5 s) before the song's end, so the playhead needs 12.5 s to spare.
    static func fallbackReason(position: Double, outgoingDuration: Double, incomingDuration: Double,
                               repeatOne: Bool) -> String? {
        if repeatOne { return "repeat one" }
        if outgoingDuration < AutoMixRules.shortSeconds || incomingDuration < AutoMixRules.shortSeconds {
            return "short"
        }
        if outgoingDuration - position < leadSeconds + BlendHandover.endMargin { return "too close to the end" }
        return nil
    }

    // True once the wait is over (25 s or more since the tap).
    static func isOverdue(secondsSinceTap: Double) -> Bool {
        return secondsSinceTap >= waitSeconds
    }
}
