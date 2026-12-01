import Foundation
import SwiftUI
import ActivityKit
#if canImport(AlarmKit)
import AlarmKit
#endif

// The real wake-up alarm service: the system rings the alarm (AlarmKit, iOS 26+). Before
// iOS 26 it reports "not supported" and does nothing. Nothing here runs on a timer.
@MainActor
final class AlarmKitScheduler: WakeScheduling {
    var isSupported: Bool {
        if #available(iOS 26, *) { return true }
        return false
    }

    func authorization() -> WakeAuthorization {
        if #available(iOS 26, *) {
            switch AlarmManager.shared.authorizationState {
            case .notDetermined: return .notAsked
            case .authorized: return .allowed
            case .denied: return .denied
            @unknown default: return .denied
            }
        }
        return .denied
    }

    func requestAuthorization() async -> WakeAuthorization {
        if #available(iOS 26, *) {
            do {
                let state = try await AlarmManager.shared.requestAuthorization()
                return state == .authorized ? .allowed : .denied
            } catch {
                Log.shared.write("alarm permission request failed")
                return .denied
            }
        }
        return .denied
    }

    func schedule(_ alarm: WakeAlarm) async throws {
        guard #available(iOS 26, *) else { throw WakeScheduleError.failed }
        let manager = AlarmManager.shared
        guard manager.authorizationState == .authorized else { throw WakeScheduleError.notAllowed }
        // Start clean so the same id is never scheduled twice.
        try? manager.cancel(id: alarm.id)
        let configuration = makeConfiguration(for: alarm)
        do {
            _ = try await manager.schedule(id: alarm.id, configuration: configuration)
        } catch AlarmManager.AlarmError.maximumLimitReached {
            throw WakeScheduleError.tooMany
        } catch {
            Log.shared.write("alarm schedule failed")
            throw WakeScheduleError.failed
        }
    }

    func cancel(id: UUID) {
        if #available(iOS 26, *) {
            try? AlarmManager.shared.cancel(id: id)
        }
    }

    func scheduledIDs() -> Set<UUID> {
        if #available(iOS 26, *) {
            let found = (try? AlarmManager.shared.alarms) ?? []
            return Set(found.map { $0.id })
        }
        return []
    }

    // 1 = Sunday ... 7 = Saturday, as in the alarm data.
    nonisolated static func weekday(_ number: Int) -> Locale.Weekday? {
        switch number {
        case 1: return .sunday
        case 2: return .monday
        case 3: return .tuesday
        case 4: return .wednesday
        case 5: return .thursday
        case 6: return .friday
        case 7: return .saturday
        default: return nil
        }
    }

    // Everything the system needs to ring one alarm: when, what it looks like, its sound.
    @available(iOS 26, *)
    private func makeConfiguration(for alarm: WakeAlarm) -> AlarmManager.AlarmConfiguration<WakeAlarmMetadata> {
        let days = alarm.weekdays.compactMap { AlarmKitScheduler.weekday($0) }
        let repeats: Alarm.Schedule.Relative.Recurrence = days.isEmpty ? .never : .weekly(days)
        let time = Alarm.Schedule.Relative.Time(hour: alarm.hour, minute: alarm.minute)
        let schedule = Alarm.Schedule.relative(.init(time: time, repeats: repeats))

        let stop = AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill")
        var snoozeButton: AlarmButton?
        var behavior: AlarmPresentation.Alert.SecondaryButtonBehavior?
        var countdown: AlarmPresentation.Countdown?
        var duration: Alarm.CountdownDuration?
        if alarm.snooze {
            snoozeButton = AlarmButton(text: "Snooze", textColor: .white, systemImageName: "zzz")
            behavior = .countdown
            countdown = AlarmPresentation.Countdown(title: "Snoozing")
            duration = Alarm.CountdownDuration(preAlert: nil, postAlert: Double(WakeAlarmRules.snoozeMinutes * 60))
        }
        let alert = AlarmPresentation.Alert(title: "Wake up: \(alarm.sourceName)", stopButton: stop,
                                            secondaryButton: snoozeButton, secondaryButtonBehavior: behavior)
        let attributes = AlarmAttributes(presentation: AlarmPresentation(alert: alert, countdown: countdown),
                                         metadata: WakeAlarmMetadata(sourceName: alarm.sourceName),
                                         tintColor: Velvet.Color.primary)
        let sound: AlertConfiguration.AlertSound = alarm.soundFile.map { .named($0) } ?? .default
        return AlarmManager.AlarmConfiguration(countdownDuration: duration, schedule: schedule,
                                               attributes: attributes,
                                               stopIntent: WakeStopIntent(alarmID: alarm.id.uuidString),
                                               secondaryIntent: nil, sound: sound)
    }
}
