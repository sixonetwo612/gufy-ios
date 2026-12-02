import Foundation

// Small, testable rules that keep the song change (and AutoMix blend arrival) free of glitches.

// Runs heavy work (unpacking a download, building a WAV, writing a file) on a background thread
// at low priority, so it never takes the main thread or competes with the audio.
enum OffMain {
    static func run<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        return try await Task.detached(priority: .utility) { try work() }.value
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
        if secondsLeft <= 1.5 { return "late" }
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

    static func isHeld(_ url: URL) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return held.contains(url)
    }
}
