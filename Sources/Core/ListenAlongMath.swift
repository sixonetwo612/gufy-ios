import Foundation

// Batch 9c: the sums behind Listen along. Pure, no clocks read here: callers pass the times in.
// Server times are ms since 1970 (TogetherSeen.serverMs / atMs); phone times are the phone's own ms since 1970.
enum ListenAlongMath {
    /// Seek only when this far off the host (seconds).
    static let tolerance: Double = 0.75
    /// At most one seek per this many seconds (a seek itself makes a small jump; this stops a seek loop).
    static let minSeekGap: Double = 6
    /// Seek this far ahead of the host's position, as starting playback after a seek takes about this long.
    static let seekLead: Double = 0.15
    /// Reactions older than this (server ms) are dropped, not shown.
    static let reactionMaxAgeMs: Int64 = 10_000
    /// A reaction waits for the next beat only when it is at most this many seconds away.
    static let maxBeatWait: Double = 1.0

    /// How far the server clock is ahead of the phone clock (ms): serverMs - (sentMs + receivedMs) / 2,
    /// where sentMs/receivedMs are the phone times the request left and the answer came back (integer halving).
    /// clockOffset(sentMs: 1000, receivedMs: 1200, serverMs: 50_000) == 48_900.
    static func clockOffset(sentMs: Int64, receivedMs: Int64, serverMs: Int64) -> Int64 {
        serverMs - (sentMs + receivedMs) / 2
    }

    /// The host's play head in seconds at phone time nowMs. Server time now = nowMs + offsetMs.
    /// Playing: (positionMs + max(0, serverNow - atMs) * speed) / 1000. Paused: positionMs / 1000.
    /// hostPosition(positionMs: 30_000, atMs: 100_000, playing: true,  offsetMs: 48_900, nowMs: 51_600) == 30.5
    /// hostPosition(positionMs: 30_000, atMs: 100_000, playing: false, offsetMs: 48_900, nowMs: 51_600) == 30.0
    /// hostPosition(positionMs: 30_000, atMs: 100_000, playing: true,  offsetMs: 48_900, nowMs: 50_000) == 30.0 (never backwards)
    static func hostPosition(positionMs: Int, atMs: Int64, playing: Bool, offsetMs: Int64, nowMs: Int64,
                             speed: Double = 1) -> Double {
        guard playing else { return Double(positionMs) / 1000 }
        let elapsed = max(0, nowMs + offsetMs - atMs)
        return (Double(positionMs) + Double(elapsed) * speed) / 1000
    }

    /// True when |mine - host| > tolerance and secondsSinceLastSeek >= minSeekGap.
    /// (10, 10.5, 20) -> false; (10, 11, 20) -> true; (10, 11, 3) -> false; (12, 10.9, 6) -> true; (10, 10.75, 20) -> false.
    static func needsSeek(mine: Double, host: Double, secondsSinceLastSeek: Double) -> Bool {
        abs(mine - host) > tolerance && secondsSinceLastSeek >= minSeekGap
    }

    /// Seconds to wait so a reaction lands on a beat: grid.nextBeat(after: now) - now when the grid isUsable and that
    /// wait is <= maxBeatWait; else 0 (show at once). nil grid -> 0.
    /// Even grid at 120 BPM (beats every 0.5 s from 0): now 10.1 -> 0.4; now 10.0 -> 0.5 (next beat is strictly after).
    /// Even grid at 30 BPM (beats every 2 s): now 10.1 -> 0 (1.9 s is too long). Grid with 3 beats (not usable) -> 0.
    static func beatDelay(grid: BeatGrid?, now: Double) -> Double {
        guard let grid, grid.isUsable, let next = grid.nextBeat(after: now) else { return 0 }
        let wait = next - now
        return wait <= maxBeatWait ? wait : 0
    }

    /// The reactions to show: lines with kind == "react", from someone else (case-blind compare with `me`),
    /// nowServerMs - atMs <= reactionMaxAgeMs, and text a Reaction raw value. Keeps the lines' order.
    /// Pairs each line's id with its Reaction.
    static func freshReactions(lines: [TogetherLine], me: String, nowServerMs: Int64) -> [(id: Int, reaction: Reaction)] {
        let mine = me.lowercased()
        return lines.compactMap { line in
            guard line.kind == "react", line.from.lowercased() != mine, nowServerMs - line.atMs <= reactionMaxAgeMs,
                  let reaction = Reaction(rawValue: line.text) else { return nil }
            return (id: line.id, reaction: reaction)
        }
    }
}
