import Foundation

// Batch 8 (B2): the lock-screen mood button's intent ends up here (PlaybackCommand.playMood),
// in the app's process. Starts a mix of library songs whose Mood matches `moodRaw` (a Mood raw value).
@MainActor
enum MoodMixStarter {
    static func start(moodRaw: String) async throws {
        guard let app = AppServices.app, app.phase == .ready, let player = AppServices.player else {
            throw GufyIntentError.notSignedIn
        }
        guard let mood = MoodMix.mood(fromRaw: moodRaw) else { throw GufyIntentError.notFound }
        // The mood of every song that has traits; songs without traits are skipped.
        let tracks = SuggestLessStore.shared.allowed(app.index.tracks)
        var moods: [(key: String, mood: Mood)] = []
        for track in tracks {
            if let traits = TraitsStore.shared.traits(for: track) {
                moods.append((key: track.key, mood: Mood.of(traits)))
            }
        }
        var rng = SystemRandomNumberGenerator()
        let keys = MoodMix.pick(moods, mood: mood, using: &rng)
        guard !keys.isEmpty else { throw GufyIntentError.emptyMix }
        let byKey = Dictionary(tracks.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let picked = keys.compactMap { byKey[$0] }
        guard !picked.isEmpty else { throw GufyIntentError.emptyMix }
        // Already shuffled above, so play in this order.
        player.play(tracks: picked, from: 0, shuffle: false)
    }
}
