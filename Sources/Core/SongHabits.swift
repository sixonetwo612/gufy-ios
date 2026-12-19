import Foundation

// What the listener does with songs, for the smart next song (NextSong.swift): skips and replays per song key.
// Pure rules here; the app keeps the counts in Application Support/song-habits.json (memory only with -FakePlex).
// Pinned by SongHabitsTests.

enum HabitRules {
    // A skip: the listener moved on by hand (next, or picked another song) before half of the song had played.
    // Unknown length (0 or less): before 30 s. Moving on because the song ended, or by the app (a failed file,
    // the sleep timer, stop after), is never a skip.
    // Examples: 40 s of 200 s by hand -> skip; 120 s of 200 s -> not; 20 s of unknown length -> skip;
    // 10 s of 200 s, not by hand -> not.
    static func isSkip(played: Double, duration: Double, byUser: Bool) -> Bool {
        guard byUser, played >= 0 else { return false }
        return duration > 0 ? played < duration * 0.5 : played < 30
    }

    // A replay: a song starts again less than 3 hours after its last counted play. Repeat-one never counts
    // (that is the repeat button, not a choice), and neither does a last play of 0 (never) or in the future.
    // Examples: last play 1 h ago -> replay; 4 h ago -> not; repeat one -> not.
    static func isReplay(lastPlayed: Int, now: Int, repeatOne: Bool) -> Bool {
        guard !repeatOne, lastPlayed > 0 else { return false }
        let age = now - lastPlayed
        return age >= 0 && age < 3 * 3600
    }
}

// Skips and replays per song key. Counts never go below 0; at most `cap` are kept per kind (more say nothing new).
struct SongHabits: Codable, Equatable, Sendable {
    static let cap = 20
    private(set) var byKey: [String: SongHabit] = [:]

    mutating func noteSkip(_ key: String) {
        var habit = byKey[key] ?? SongHabit()
        habit.skips = min(habit.skips + 1, Self.cap)
        byKey[key] = habit
    }

    mutating func noteReplay(_ key: String) {
        var habit = byKey[key] ?? SongHabit()
        habit.replays = min(habit.replays + 1, Self.cap)
        byKey[key] = habit
    }

    subscript(key: String) -> SongHabit? { byKey[key] }
}
