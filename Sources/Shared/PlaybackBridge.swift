import AppIntents
import Foundation

// The buttons on widgets, the Live Activity and Control Center are App Intents. They are
// compiled into the app AND the widget extension (this file), but a playback intent always
// runs in the APP's process (AudioPlaybackIntent). The app plugs its player in here at launch;
// inside the extension nothing is plugged in, so `perform` there does nothing.

enum PlaybackCommand {
    case play, pause, toggle, next, previous, playTopMix
}

@MainActor
enum PlaybackBridge {
    static var handler: ((PlaybackCommand) async throws -> Void)?

    static func run(_ command: PlaybackCommand) async throws {
        try await handler?(command)
    }
}

// Play/pause button on the widgets and the Live Activity.
struct TogglePlayIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or pause"
    static let description = IntentDescription("Plays or pauses the music.")

    init() {}

    @MainActor func perform() async throws -> some IntentResult {
        try await PlaybackBridge.run(.toggle)
        return .result()
    }
}

struct WidgetNextIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next song"
    static let description = IntentDescription("Skips to the next song.")

    init() {}

    @MainActor func perform() async throws -> some IntentResult {
        try await PlaybackBridge.run(.next)
        return .result()
    }
}

struct WidgetPreviousIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Previous song"
    static let description = IntentDescription("Goes back to the previous song.")

    init() {}

    @MainActor func perform() async throws -> some IntentResult {
        try await PlaybackBridge.run(.previous)
        return .result()
    }
}

// Starts the first "Made for you" mix.
struct PlayTopMixIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play my mix"
    static let description = IntentDescription("Plays the first of your Made for you mixes.")

    init() {}

    @MainActor func perform() async throws -> some IntentResult {
        try await PlaybackBridge.run(.playTopMix)
        return .result()
    }
}

// On when playing, off when paused. The Control Center toggle uses this.
struct SetPlayingIntent: SetValueIntent, AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause"
    static let description = IntentDescription("Plays or pauses the music.")

    @Parameter(title: "Playing") var value: Bool

    init() {}

    @MainActor func perform() async throws -> some IntentResult {
        try await PlaybackBridge.run(value ? .play : .pause)
        return .result()
    }
}
