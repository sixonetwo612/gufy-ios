import SwiftUI
import WidgetKit
import AppIntents

// Batch 8 (B2): lock screen mood button (accessory widget). Tapping it runs an App Intent that sends
// PlaybackCommand.playMood(<mood raw value>) through PlaybackBridge (the app plays the mix).
// The mood list lives in Sources/Shared/MoodIntents.swift (Mood itself is Core, which the extension does not compile).
struct MoodButtonEntry: TimelineEntry {
    let date: Date
    let mood: MoodChoice
}

struct MoodButtonProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MoodButtonEntry {
        MoodButtonEntry(date: Date(), mood: .chill)
    }

    func snapshot(for configuration: MoodButtonConfigurationIntent, in context: Context) async -> MoodButtonEntry {
        MoodButtonEntry(date: Date(), mood: configuration.mood)
    }

    func timeline(for configuration: MoodButtonConfigurationIntent, in context: Context) async -> Timeline<MoodButtonEntry> {
        Timeline(entries: [MoodButtonEntry(date: Date(), mood: configuration.mood)], policy: .never)
    }
}

struct MoodButtonView: View {
    @Environment(\.widgetFamily) private var family
    let mood: MoodChoice

    var body: some View {
        Button(intent: PlayMoodIntent(mood: mood)) {
            switch family {
            case .accessoryRectangular:
                HStack(spacing: 8) {
                    Image(systemName: mood.symbol).font(.system(size: 20, weight: .semibold))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(mood.title).font(.headline).lineLimit(1)
                        Text("Play mood mix").font(.caption2).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            default:
                Image(systemName: mood.symbol).font(.system(size: 24, weight: .semibold))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mood.title)
        .accessibilityHint("Starts a \(mood.title.lowercased()) mix")
    }
}

struct GufyMoodButtonWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKinds.moodButton, intent: MoodButtonConfigurationIntent.self,
                               provider: MoodButtonProvider()) { entry in
            MoodButtonView(mood: entry.mood)
                .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        }
        .configurationDisplayName("Mood mix")
        .description("Starts a mix of one mood from the lock screen.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}
