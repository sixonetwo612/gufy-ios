import Foundation

// Batch 8 (B2): the lock-screen mood button's intent ends up here (PlaybackCommand.playMood),
// in the app's process. Starts a mix of library songs whose Mood matches `moodRaw` (a Mood raw value).
@MainActor
enum MoodMixStarter {
    static func start(moodRaw: String) async throws {
        // TODO(B2): build and play the mood mix; throw GufyIntentError.notSignedIn / .notFound / .emptyMix like playTopMix.
    }
}
