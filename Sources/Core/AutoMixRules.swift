import Foundation

// The plain rules of AutoMix: which pairs of songs are never blended, and when to ask.
// No files, no network, no player in here, so they are easy to test.
enum AutoMixRules {
    // Songs shorter than this (in seconds) are never blended.
    static let shortSeconds = 8.0
    // A blend is asked for once the song has this many seconds (or fewer) left.
    static let windowSeconds = 150.0

    // Why this pair must NOT be blended, or nil when it may be.
    // `gapless` is the "Keep albums gapless" setting; `enabled` is the AutoMix switch.
    static func skipReason(out: Track, incoming: Track, repeatOne: Bool, gapless: Bool,
                           enabled: Bool) -> String? {
        if out.key == incoming.key { return "same song" }
        if repeatOne { return "repeat one" }
        // A song with no known length counts as too short (the blend needs its length).
        if (out.durationMs ?? 0) < Int(shortSeconds * 1000)
            || (incoming.durationMs ?? 0) < Int(shortSeconds * 1000) {
            return "short"
        }
        // Neighbours on one album (track n then n + 1 on the same disc) stay gapless.
        if gapless, let outNumber = out.number, let inNumber = incoming.number,
           out.albumKey == incoming.albumKey, out.disc == incoming.disc,
           inNumber == outNumber + 1 {
            return "album"
        }
        if !enabled { return "off" }
        return nil
    }

    // The earliest second of the outgoing song where a blend may start:
    // the playhead + 45 s, or + 12 s when fewer than 90 s are left.
    static func earliest(position: Double, outgoingDuration: Double) -> Double {
        return (outgoingDuration - position) < 90 ? position + 12 : position + 45
    }

    // True when the song has `window` seconds or fewer left (150 unless the demo says otherwise).
    static func inWindow(position: Double, duration: Double, window: Double = windowSeconds) -> Bool {
        return duration - position <= window
    }
}
