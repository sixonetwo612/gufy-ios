import ActivityKit
import Foundation

// The Live Activity / Dynamic Island. The app updates it only when the song changes, play/pause
// flips or the person seeks, never for progress: the progress bar is drawn by the system from
// the start and end dates (ProgressView(timerInterval:)). Compiled into the app and the extension.
struct GufyActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        var coverFile: String?       // a file in the shared folder (the widget cannot fetch anything)
        var tint: WidgetTint?
        var isPlaying: Bool
        var elapsed: Double          // seconds into the song when this was written
        var duration: Double         // length of the song in seconds (0 = unknown)
        var start: Date              // when the song began, assuming it plays on: now - elapsed
        var liked: Bool?             // the heart; nil = not known (or an activity from an older version)
        var mixAt: Date? = nil       // when the lined-up AutoMix blend starts (the island counts down to it); nil = none, or an older version
    }
}

extension GufyActivityAttributes.ContentState {
    // The song's end, for the timer.
    var end: Date { start.addingTimeInterval(max(duration, 1)) }
}
