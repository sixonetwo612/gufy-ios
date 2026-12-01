import SwiftUI
import WidgetKit
import ActivityKit
#if canImport(AlarmKit)
import AlarmKit
#endif

// The wake-up alarm on the lock screen and in the Dynamic Island (iOS 26+). The system shows it
// while the alarm rings and while it is snoozing; the countdown is drawn by the system itself,
// so nothing here updates on a timer.

@available(iOS 26, *)
struct GufyWakeAlarmActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<WakeAlarmMetadata>.self) { context in
            WakeAlarmBannerView(mode: context.state.mode, sourceName: context.attributes.metadata?.sourceName)
                .background(WidgetBackground(tint: nil))
        } dynamicIsland: { context in
            let mode = context.state.mode
            let name = context.attributes.metadata?.sourceName
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "alarm.fill").font(.title2).foregroundColor(WidgetStyle.primary)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(WakeAlarmLook.title(for: mode)).font(WidgetStyle.serif(17)).lineLimit(1)
                        if let name = name {
                            Text(name).font(WidgetStyle.medium(12)).foregroundColor(WidgetStyle.muted).lineLimit(1)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    WakeAlarmTime(mode: mode, size: 20)
                }
            } compactLeading: {
                Image(systemName: "alarm.fill").foregroundColor(WidgetStyle.primary)
            } compactTrailing: {
                WakeAlarmTime(mode: mode, size: 13)
                    .frame(maxWidth: 48)
            } minimal: {
                Image(systemName: "alarm.fill").foregroundColor(WidgetStyle.primary)
            }
        }
    }
}

@available(iOS 26, *)
enum WakeAlarmLook {
    static func title(for mode: AlarmPresentationState.Mode) -> String {
        switch mode {
        case .alert: return "Wake up"
        case .countdown: return "Snoozing"
        case .paused: return "Paused"
        @unknown default: return "Wake up"
        }
    }
}

// The time that matters: counting down while snoozing, the time left when paused, nothing when ringing.
@available(iOS 26, *)
struct WakeAlarmTime: View {
    let mode: AlarmPresentationState.Mode
    var size: CGFloat = 20

    var body: some View {
        switch mode {
        case .countdown(let countdown):
            Text(timerInterval: Date.now...max(countdown.fireDate, Date.now), countsDown: true)
                .font(WidgetStyle.bold(size))
                .monospacedDigit()
                .foregroundColor(WidgetStyle.text)
        case .paused(let paused):
            let left = max(0, Int(paused.totalCountdownDuration - paused.previouslyElapsedDuration))
            Text(String(format: "%d:%02d", left / 60, left % 60))
                .font(WidgetStyle.bold(size))
                .monospacedDigit()
                .foregroundColor(WidgetStyle.text)
        default:
            Image(systemName: "bell.fill").font(.system(size: size * 0.8)).foregroundColor(WidgetStyle.primary)
        }
    }
}

@available(iOS 26, *)
struct WakeAlarmBannerView: View {
    let mode: AlarmPresentationState.Mode
    let sourceName: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "alarm.fill")
                .font(.system(size: 26))
                .foregroundColor(WidgetStyle.primary)
            VStack(alignment: .leading, spacing: 2) {
                Text(WakeAlarmLook.title(for: mode))
                    .font(WidgetStyle.serif(20))
                    .foregroundColor(WidgetStyle.text)
                if let sourceName = sourceName {
                    Text(sourceName)
                        .font(WidgetStyle.medium(13))
                        .foregroundColor(WidgetStyle.muted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            WakeAlarmTime(mode: mode, size: 28)
        }
        .padding(16)
    }
}
