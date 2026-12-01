import SwiftUI
import WidgetKit
import ActivityKit
import AppIntents

// The one widget extension: home and lock screen widgets, the Live Activity / Dynamic Island,
// and the Control Center / Action Button controls. Nothing here polls: timelines never expire
// (`.never`) and the app asks for a reload when the song, play/pause or the mixes change.
@main
struct GufyWidgetsBundle: WidgetBundle {
    @WidgetBundleBuilder
    var body: some Widget {
        GufyNowPlayingWidget()
        GufyLiveActivityWidget()
        GufyPlayPauseControl()
        GufyPlayMixControl()
        // The wake-up alarm's lock screen look needs iOS 26.
        if #available(iOS 26, *) {
            GufyWakeAlarmActivity()
        }
    }
}

// MARK: Now Playing widget (home screen small and medium, lock screen)

struct NowPlayingEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let folder: URL?
}

struct NowPlayingProvider: TimelineProvider {
    private func entry() -> NowPlayingEntry {
        let store = WidgetStore.shared
        return NowPlayingEntry(date: Date(), snapshot: store?.read() ?? .empty, folder: store?.folder)
    }

    func placeholder(in context: Context) -> NowPlayingEntry {
        NowPlayingEntry(date: Date(), snapshot: .sample, folder: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        if context.isPreview {
            completion(NowPlayingEntry(date: Date(), snapshot: .sample, folder: nil))
        } else {
            completion(entry())
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        completion(Timeline(entries: [entry()], policy: .never))
    }
}

struct NowPlayingEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NowPlayingEntry

    var body: some View {
        switch family {
        case .accessoryRectangular:
            LockRectangularView(snapshot: entry.snapshot)
        case .accessoryCircular:
            LockCircularView()
        case .systemMedium:
            NowPlayingMediumView(snapshot: entry.snapshot, folder: entry.folder)
        default:
            NowPlayingSmallView(snapshot: entry.snapshot, folder: entry.folder)
        }
    }
}

struct GufyNowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.nowPlaying, provider: NowPlayingProvider()) { entry in
            NowPlayingEntryView(entry: entry)
                .containerBackground(for: .widget) {
                    NowPlayingBackground(snapshot: entry.snapshot)
                }
        }
        .configurationDisplayName("Now Playing")
        .description("The song playing now, or the last one, with a play button.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

// The plum wash on the home screen; the lock screen keeps its own look.
private struct NowPlayingBackground: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: WidgetSnapshot

    var body: some View {
        switch family {
        case .accessoryRectangular, .accessoryCircular:
            AccessoryWidgetBackground()
        default:
            WidgetBackground(tint: snapshot.current?.tint)
        }
    }
}

// MARK: Live Activity and Dynamic Island

struct GufyLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GufyActivityAttributes.self) { context in
            LiveActivityBannerView(state: context.state, folder: WidgetStore.shared?.folder)
                .background(WidgetBackground(tint: context.state.tint))
        } dynamicIsland: { context in
            let folder = WidgetStore.shared?.folder
            let song = WidgetSong(id: "", title: context.state.title, artist: context.state.artist, album: "",
                                  coverFile: context.state.coverFile, tint: context.state.tint)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    WidgetCover(song: song, folder: folder, corner: 8).frame(width: 52)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(context.state.title).font(WidgetStyle.serif(17)).lineLimit(1)
                        Text(context.state.artist).font(WidgetStyle.medium(12)).foregroundColor(WidgetStyle.muted).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        ActivityProgress(state: context.state)
                        ActivityButtons(state: context.state)
                    }
                }
            } compactLeading: {
                WidgetCover(song: song, folder: folder, corner: 5).frame(width: 22)
            } compactTrailing: {
                Image(systemName: "waveform").foregroundColor(WidgetStyle.accent(context.state.tint))
            } minimal: {
                Image(systemName: "waveform").foregroundColor(WidgetStyle.accent(context.state.tint))
            }
        }
    }
}

// MARK: Controls (Control Center, lock screen, Action Button)

struct PlayingProvider: ControlValueProvider {
    var previewValue: Bool { false }

    func currentValue() async throws -> Bool {
        return WidgetStore.shared?.read()?.isPlaying ?? false
    }
}

struct GufyPlayPauseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKinds.playPauseControl, provider: PlayingProvider()) { playing in
            ControlWidgetToggle("Play", isOn: playing, action: SetPlayingIntent()) { isOn in
                Label(isOn ? "Playing" : "Paused", systemImage: isOn ? "pause.fill" : "play.fill")
            }
        }
        .displayName("Play or pause")
        .description("Plays or pauses Gufy.")
    }
}

struct GufyPlayMixControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKinds.playMixControl) {
            ControlWidgetButton(action: PlayTopMixIntent()) {
                Label("Play my mix", systemImage: "sparkles")
            }
        }
        .displayName("Play my mix")
        .description("Starts your first Made for you mix.")
    }
}
