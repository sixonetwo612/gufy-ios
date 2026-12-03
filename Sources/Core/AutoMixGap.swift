import Foundation

// Small rules that keep the music from going silent between songs (AutoMix gaps).
// Pure maths and decisions only, so they are easy to test. Nothing here holds a name or id.
enum AutoMixGap {
    // How many seconds BEFORE the normal AutoMix window we already ask the server for a blend,
    // so the blend is normally queued well before the splice.
    static let askLeadSeconds = 45.0
    // Never ask earlier than this many seconds into the song.
    static let minAskPosition = 20.0
    // A blend that arrives with fewer seconds than this left is dropped (the plain next song plays).
    static let lateSeconds = 4.0
    // When the next song is not on disk yet, queue it as a streaming item this many seconds before the end.
    static let streamLeadSeconds = 30.0

    // How much earlier than the window to ask. Short songs get less (or none).
    static func askLead(duration: Double, window: Double) -> Double {
        return min(askLeadSeconds, max(0, duration - window - minAskPosition))
    }

    // The second (in the song) where the server is asked: duration - window - lead, never before 0.1 s.
    static func askAt(duration: Double, window: Double) -> Double {
        return max(0.1, duration - window - askLead(duration: duration, window: window))
    }

    // True once the playhead has reached the ask point.
    static func shouldAsk(position: Double, duration: Double, window: Double) -> Bool {
        return duration - position <= window + askLead(duration: duration, window: window)
    }

    // The playhead handed to the blend maker. Asking early must not move the blend earlier,
    // so the position is never earlier than where the normal window starts.
    static func serverPosition(position: Double, duration: Double, window: Double) -> Double {
        return max(position, duration - window)
    }

    // True when a blend arrived too late to be spliced safely.
    static func isLate(secondsLeft: Double) -> Bool {
        return secondsLeft < lateSeconds
    }

    // Should the next song be queued as a streaming item now?
    static func shouldStreamNext(secondsLeft: Double, fileReady: Bool, alreadyQueued: Bool, hasNext: Bool) -> Bool {
        guard hasNext, !alreadyQueued, !fileReady else { return false }
        return secondsLeft <= streamLeadSeconds
    }

    // Why nothing was queued when the player ran dry. A short plain word for the log.
    static func ranOutCause(hasUpcoming: Bool, badItem: Bool, fileReady: Bool,
                            attachPending: Bool, blendDropped: Bool) -> String {
        if !hasUpcoming { return "no next song" }
        if badItem { return "next item failed" }
        if attachPending { return "attach pending" }
        if blendDropped { return "blend dropped" }
        if !fileReady { return "file not on disk" }
        return "other"
    }
}
