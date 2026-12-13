import Foundation

// Small, testable rules that keep the song change (and AutoMix blend arrival) free of glitches.

// Runs heavy work (unpacking a download, building a WAV, writing a file) on a background thread,
// so it never takes the main thread. Normal work runs at low priority (.utility). Deadline work
// (a join that is needed before the song ends) passes .userInitiated so it is not left waiting.
// Audio render threads are real-time, so this does not compete with them.
enum OffMain {
    static func run<T: Sendable>(priority: TaskPriority = .utility,
                                 _ work: @escaping @Sendable () throws -> T) async throws -> T {
        return try await Task.detached(priority: priority) { try work() }.value
    }
}

// When should the equalizer give a song its audio mix (the tap)? Giving a song a mix that
// already has one makes the player rebuild its audio chain, which is a dropout if it is playing.
enum EQMixPolicy {
    static func shouldAssign(needsTap: Bool, hasMix: Bool, tokenKnown: Bool) -> Bool {
        return needsTap && !hasMix && tokenKnown
    }
}

// Decides whether a finished blend may still be applied. Returns nil when it may, else a short
// reason for the log. Nothing here holds a name or id.
enum BlendApplyCheck {
    static func staleReason(runMatches: Bool, cancelled: Bool, currentIsOutgoing: Bool,
                            outgoingIdMatches: Bool, nextIdMatches: Bool, alreadyQueued: Bool,
                            secondsLeft: Double) -> String? {
        if !runMatches || cancelled { return "changed" }
        if alreadyQueued { return "duplicate" }
        if !currentIsOutgoing || !outgoingIdMatches || !nextIdMatches { return "changed" }
        if AutoMixGap.isLate(secondsLeft: secondsLeft) { return "late" }
        return nil
    }
}

// Blend files that are queued or playing must never be deleted by the old-file clean-up.
enum BlendFileGuard {
    private static let lock = NSLock()
    private static var held: Set<URL> = []

    // Only one blend is in flight at a time: holding a new file lets go of the previous one.
    static func hold(_ url: URL?) {
        lock.lock()
        defer { lock.unlock() }
        held = url.map { [$0] } ?? []
    }

    // Holds exactly these files (a playing blend and a lined-up one can both be in use).
    static func set(_ urls: Set<URL>) {
        lock.lock()
        defer { lock.unlock() }
        held = urls
    }

    static func isHeld(_ url: URL) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return held.contains(url)
    }
}

// Fail-open rules for the audio tap: when anything is unexpected, the song's own audio must pass
// through untouched. A tap that does not understand a format must never mute the song.
enum EQTapFormat {
    // True only for 32-bit float, one buffer per channel, 1...maxChannels channels.
    static func isSupported(isLinearPCM: Bool, isFloat: Bool, bitsPerChannel: Int, nonInterleaved: Bool,
                            channels: Int, maxChannels: Int) -> Bool {
        return isLinearPCM && isFloat && bitsPerChannel == 32 && nonInterleaved
            && channels >= 1 && channels <= maxChannels
    }
}

enum EQSafety {
    // Replaces NaN and infinite samples by silence (a broken filter would otherwise mute the song).
    // Returns how many were replaced. No allocation: safe on the audio thread.
    static func scrub(_ samples: UnsafeMutablePointer<Float>, count: Int) -> Int {
        var bad = 0
        var i = 0
        while i < count {
            if !samples[i].isFinite {
                samples[i] = 0
                bad += 1
            }
            i += 1
        }
        return bad
    }
}
