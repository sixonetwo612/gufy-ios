import Foundation

// Batch 8 (L3): the mood tiles on Home. One tile per Mood that has songs.
struct MoodTile: Equatable, Identifiable {
    let mood: Mood
    let count: Int
    var id: String { mood.rawValue }
}

enum MoodTiles {
    // Counts each mood in `moods` (one entry per song), keeps those with count >= minCount,
    // in Mood.allCases order (energetic, intense, happy, chill, calm, melancholy, dark).
    // Examples: [.chill, .happy, .chill] -> [happy 1, chill 2]; [] -> [];
    //   [.dark, .dark, .calm] with minCount 2 -> [dark 2].
    static func tiles(moods: [Mood], minCount: Int = 1) -> [MoodTile] {
        [] // TODO(L3)
    }
}
