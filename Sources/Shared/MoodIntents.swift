import AppIntents
import Foundation

// Batch 8 (B2): the mood list for the lock screen button. Mirrors Core's `Mood` (same raw values),
// because the widget extension does not compile Core.
enum MoodChoice: String, AppEnum, CaseIterable {
    case energetic, intense, happy, chill, calm, melancholy, dark

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Mood"
    static let caseDisplayRepresentations: [MoodChoice: DisplayRepresentation] = [
        .energetic: "Energetic",
        .intense: "Intense",
        .happy: "Happy",
        .chill: "Chill",
        .calm: "Calm",
        .melancholy: "Melancholy",
        .dark: "Dark",
    ]

    var title: String {
        switch self {
        case .energetic: return "Energetic"
        case .intense: return "Intense"
        case .happy: return "Happy"
        case .chill: return "Chill"
        case .calm: return "Calm"
        case .melancholy: return "Melancholy"
        case .dark: return "Dark"
        }
    }

    var symbol: String {
        switch self {
        case .energetic: return "bolt.fill"
        case .intense: return "flame.fill"
        case .happy: return "sun.max.fill"
        case .chill: return "leaf.fill"
        case .calm: return "moon.zzz.fill"
        case .melancholy: return "cloud.rain.fill"
        case .dark: return "moon.stars.fill"
        }
    }
}

// The widget's setting: which mood the button plays.
struct MoodButtonConfigurationIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Mood mix"
    static let description = IntentDescription("Choose the mood this button plays.")

    @Parameter(title: "Mood", default: .chill) var mood: MoodChoice

    init() {}
}

// The button itself: starts a mix of the chosen mood in the app.
struct PlayMoodIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play a mood mix"
    static let description = IntentDescription("Plays a mix of songs with one mood.")
    static let isDiscoverable = false

    @Parameter(title: "Mood", default: .chill) var mood: MoodChoice

    init() {}

    init(mood: MoodChoice) {
        self.mood = mood
    }

    @MainActor func perform() async throws -> some IntentResult {
        try await PlaybackBridge.run(.playMood(mood.rawValue))
        return .result()
    }
}
