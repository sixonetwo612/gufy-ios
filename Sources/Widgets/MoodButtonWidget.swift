import SwiftUI
import WidgetKit

// Batch 8 (B2): lock screen mood button (accessory widget). Tapping it runs an App Intent that sends
// PlaybackCommand.playMood(<mood raw value>) through PlaybackBridge (the app plays the mix).
// The mood list must live in Sources/Shared (Mood itself is Core, which the extension does not compile).
struct GufyMoodButtonWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.moodButton, provider: NowPlayingProvider()) { _ in
            // TODO(B2): mood picker (AppIntentConfiguration) + Button(intent:).
            Image(systemName: "sparkles")
                .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        }
        .configurationDisplayName("Mood mix")
        .description("Starts a mix of one mood from the lock screen.")
        .supportedFamilies([.accessoryCircular])
    }
}
