import Foundation

// One counted play in the listening history. Short JSON keys keep the file small.
struct PlayRecord: Codable, Equatable {
    let time: Int         // seconds since 1970 when the play counted
    let track: String     // Plex ratingKey of the song
    let album: String     // Plex key of its album
    let artist: String    // the album's artist
    let seconds: Int      // how long it was really played
    // Batch 9b: true for a play read from another service's history export (HistoryImport). nil for the app's own
    // plays, and then left out of the JSON line, so own lines are byte for byte what they were before.
    var imported: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case time = "t", track = "k", album = "a", artist = "r", seconds = "s", imported = "i"
    }
}

// When does a play count? At least 30 seconds, or half the song when the song is
// shorter than a minute, or when the song ends by itself.
enum PlayRules {
    static let minSeconds = 30.0

    static func counts(played: Double, duration: Double?, ended: Bool) -> Bool {
        if ended { return true }
        guard played > 0 else { return false }
        let half = (duration ?? 0) > 0 ? (duration ?? 0) / 2 : minSeconds
        return played >= min(minSeconds, half)
    }
}

// Follows one song while it plays. Time is counted from the moments the song starts,
// pauses or resumes (events), never from a timer.
struct PlaySession {
    let track: String
    let album: String
    let artist: String
    let duration: Double?        // seconds, when known
    private var banked = 0.0     // seconds played before the current run
    private var runningSince: Date?
    private(set) var recorded = false

    init(track: String, album: String, artist: String, duration: Double?, playing: Bool, at now: Date) {
        self.track = track
        self.album = album
        self.artist = artist
        self.duration = duration
        runningSince = playing ? now : nil
    }

    mutating func setPlaying(_ playing: Bool, at now: Date) {
        if playing {
            if runningSince == nil { runningSince = now }
        } else if let since = runningSince {
            banked += max(0, now.timeIntervalSince(since))
            runningSince = nil
        }
    }

    func played(at now: Date) -> Double {
        var total = banked
        if let since = runningSince { total += max(0, now.timeIntervalSince(since)) }
        return total
    }

    // The record for this play, once, when it counts (nil when it does not, or already was made).
    mutating func record(ended: Bool, at now: Date) -> PlayRecord? {
        if recorded { return nil }
        let seconds = played(at: now)
        guard PlayRules.counts(played: seconds, duration: duration, ended: ended) else { return nil }
        recorded = true
        return PlayRecord(time: Int(now.timeIntervalSince1970), track: track, album: album,
                          artist: artist, seconds: Int(seconds.rounded()))
    }
}
