import Foundation

// Picks the songs for a mood mix (lock screen mood button). Pure: no player, no network.
enum MoodMix {
    // A mix never has more songs than this.
    static let maxSongs = 50

    // The mood for a raw value ("chill", ...), or nil when it is not a known mood.
    static func mood(fromRaw raw: String) -> Mood? {
        return Mood(rawValue: raw)
    }

    // The keys of songs whose mood is `mood`, in random order, at most `maxSongs`.
    // `rng` is passed in so tests can use a seeded one.
    static func pick<G: RandomNumberGenerator>(_ songs: [(key: String, mood: Mood)], mood: Mood,
                                               using rng: inout G) -> [String] {
        let matching = songs.filter { $0.mood == mood }.map { $0.key }
        return Array(matching.shuffled(using: &rng).prefix(maxSongs))
    }
}
