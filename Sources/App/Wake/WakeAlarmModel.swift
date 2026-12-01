import Foundation
import SwiftUI

// The wake-up alarms (phase 5b part C). The system rings them (AlarmKit, iOS 26+); Gufy saves
// them, makes each alarm's sound clip once when it is saved, and starts the music after Stop.
//
// Battery rules: no timers, no polling, nothing in the background. Work happens only when the
// person saves, switches or deletes an alarm, when the app opens (one quick check against the
// system's list), and when Stop is tapped.

enum WakeAuthorization: Equatable {
    case notAsked, allowed, denied
}

enum WakeScheduleError: Error, Equatable {
    case notAllowed      // the person said no to alarms
    case tooMany         // the system's own limit
    case failed          // anything else
}

// The system alarm service. The real one wraps AlarmKit (iOS 26+); the demo and tests use the fake.
@MainActor
protocol WakeScheduling: AnyObject {
    var isSupported: Bool { get }                        // false before iOS 26
    func authorization() -> WakeAuthorization
    func requestAuthorization() async -> WakeAuthorization
    // Schedules the alarm with the system, replacing one with the same id.
    func schedule(_ alarm: WakeAlarm) async throws       // throws WakeScheduleError
    func cancel(id: UUID)                                // unknown ids are ignored
    func scheduledIDs() -> Set<UUID>                     // the alarms the system still has
}

// For -FakePlex screenshots and tests: always allowed, remembers what was scheduled.
@MainActor
final class FakeWakeScheduler: WakeScheduling {
    var isSupported = true
    var state: WakeAuthorization = .allowed
    private(set) var scheduled: [UUID: WakeAlarm] = [:]

    func authorization() -> WakeAuthorization { state }
    func requestAuthorization() async -> WakeAuthorization { state }
    func schedule(_ alarm: WakeAlarm) async throws {
        guard state == .allowed else { throw WakeScheduleError.notAllowed }
        scheduled[alarm.id] = alarm
    }
    func cancel(id: UUID) { scheduled[id] = nil }
    func scheduledIDs() -> Set<UUID> { Set(scheduled.keys) }
}

// One thing an alarm can play, as offered in the editor.
struct WakeChoice: Identifiable, Hashable {
    let source: WakeSource
    let name: String
    var id: WakeSource { source }
}

@MainActor
final class WakeAlarmModel: ObservableObject {
    @Published private(set) var alarms: [WakeAlarm] = []          // in time order (hour, minute)
    @Published private(set) var authorization: WakeAuthorization = .notAsked
    @Published private(set) var message: String?                  // a problem to show, in plain words
    @Published private(set) var preparing: Set<UUID> = []         // alarms whose clip is being made

    let app: AppModel
    let player: PlayerModel
    let mixes: MixesModel
    let scheduler: WakeScheduling
    private let store: WakeAlarmStore

    // `scheduler`: nil picks the fake one in the demo (-FakePlex) and the AlarmKit one elsewhere
    // (which reports isSupported = false before iOS 26). `store`: nil uses the default file
    // (the demo uses a throw-away file and starts with one sample alarm for screenshots).
    init(app: AppModel, player: PlayerModel, mixes: MixesModel,
         scheduler: WakeScheduling? = nil, store: WakeAlarmStore? = nil) {
        self.app = app
        self.player = player
        self.mixes = mixes
        self.scheduler = scheduler ?? FakeWakeScheduler()   // TODO(builder-alarm): real one outside the demo
        self.store = store ?? WakeAlarmStore(file: WakeAlarmStore.defaultFile())
        // TODO(builder-alarm): load the saved alarms (demo: one sample), read the authorization.
    }

    // False before iOS 26: Settings hides the whole section then.
    var isSupported: Bool { scheduler.isSupported }

    // What can be picked in the editor: "My top mix", each mix (by its shown name), each
    // playlist, then "Shuffle everything".
    func choices() -> [WakeChoice] {
        return [] // TODO(builder-alarm)
    }

    // The soonest ring of the alarms that are on (for the "Rings in ..." line).
    func nextRing(now: Date = Date()) -> Date? {
        WakeAlarmMath.nextRing(of: alarms, after: now, calendar: .current)
    }

    // Adds a new alarm or changes one (same id). Asks for alarm permission the first time,
    // makes the sound clip (falls back to the standard sound if that fails), saves, and
    // schedules it when it is on. Sets `message` when something went wrong.
    func save(_ alarm: WakeAlarm) async {
        // TODO(builder-alarm)
    }

    // Switches an alarm on or off (on: schedules it again; off: cancels it).
    func setOn(_ id: UUID, _ on: Bool) async {
        // TODO(builder-alarm)
    }

    // Removes the alarm, cancels it with the system and deletes its sound clip.
    func delete(_ id: UUID) {
        // TODO(builder-alarm)
    }

    func clearMessage() { message = nil }

    // Called when the app comes to the front: a one-time alarm that already rang is shown
    // as off; an alarm that is on but missing from the system is scheduled again.
    func syncWithSystem() {
        // TODO(builder-alarm)
    }

    // Starts the alarm's music in the player (after Stop, when keepPlaying is on). Waits a
    // few seconds at most for the library when the app was just started for this.
    func startMusic(for id: UUID) async {
        // TODO(builder-alarm)
    }
}
