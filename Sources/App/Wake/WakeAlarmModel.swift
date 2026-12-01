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
    private let soundMaker: WakeSoundMaker

    static let deniedText = "Alarms are turned off for Gufy. You can turn them on in the Settings app."
    static let tooManyText = "You have too many alarms. Delete one first."
    static let failedText = "The alarm could not be set. Please try again."

    // `scheduler`: nil picks the fake one in the demo (-FakePlex) and the AlarmKit one elsewhere
    // (which reports isSupported = false before iOS 26). `store`: nil uses the default file
    // (the demo uses a throw-away file and starts with one sample alarm for screenshots).
    init(app: AppModel, player: PlayerModel, mixes: MixesModel,
         scheduler: WakeScheduling? = nil, store: WakeAlarmStore? = nil) {
        self.app = app
        self.player = player
        self.mixes = mixes
        self.soundMaker = WakeSoundMaker(app: app, mixes: mixes)
        if let scheduler = scheduler {
            self.scheduler = scheduler
        } else if app.isFake {
            self.scheduler = FakeWakeScheduler()
        } else {
            self.scheduler = AlarmKitScheduler()
        }
        if let store = store {
            self.store = store
        } else if app.isFake {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("gufy-fake-wake-alarms.json")
            try? FileManager.default.removeItem(at: file)
            self.store = WakeAlarmStore(file: file)
        } else {
            self.store = WakeAlarmStore(file: WakeAlarmStore.defaultFile())
        }

        alarms = Self.sorted(self.store.load())
        if app.isFake && alarms.isEmpty {
            alarms = [WakeAlarm(id: UUID(), hour: 7, minute: 0, weekdays: [2, 3, 4, 5, 6],
                                source: .mix(id: "onrepeat"), sourceName: "On repeat", snooze: true,
                                keepPlaying: true, isOn: true, soundFile: nil)]
        }
        authorization = self.scheduler.authorization()
        if !app.isFake { removeOrphanClips() }

        // After Stop: the music goes on when the alarm asks for it.
        WakeBridge.handler = { [weak self] id in
            guard let self = self else { return }
            self.syncWithSystem()
            guard self.alarms.first(where: { $0.id == id })?.keepPlaying == true else { return }
            await self.startMusic(for: id)
        }
    }

    // False before iOS 26: Settings hides the whole section then.
    var isSupported: Bool { scheduler.isSupported }

    // What can be picked in the editor: "My top mix", each mix (by its shown name), each
    // playlist, then "Shuffle everything".
    func choices() -> [WakeChoice] {
        var list = [WakeChoice(source: .topMix, name: "My top mix")]
        for mix in mixes.mixes {
            list.append(WakeChoice(source: .mix(id: mix.id), name: mixes.name(of: mix)))
        }
        for playlist in app.index.playlists {
            list.append(WakeChoice(source: .playlist(id: playlist.key), name: playlist.title))
        }
        list.append(WakeChoice(source: .shuffleAll, name: "Shuffle everything"))
        return list
    }

    // The soonest ring of the alarms that are on (for the "Rings in ..." line).
    func nextRing(now: Date = Date()) -> Date? {
        WakeAlarmMath.nextRing(of: alarms, after: now, calendar: .current)
    }

    // Adds a new alarm or changes one (same id). Asks for alarm permission the first time,
    // makes the sound clip (falls back to the standard sound if that fails), saves, and
    // schedules it when it is on. Sets `message` when something went wrong.
    func save(_ alarm: WakeAlarm) async {
        message = nil
        guard scheduler.isSupported else { return }
        let old = alarms.first(where: { $0.id == alarm.id })
        if old == nil && alarms.count >= WakeAlarmRules.maxAlarms {
            message = Self.tooManyText
            return
        }
        guard await allowed() else { return }

        // Make the clip again only when the music changed or the file is gone.
        var alarm = alarm
        let current = alarm.soundFile ?? old?.soundFile
        let fileThere = current.map { FileManager.default.fileExists(atPath: Self.clipURL($0).path) } ?? false
        if old?.source != alarm.source || !fileThere {
            preparing.insert(alarm.id)
            let made = await soundMaker.makeClip(for: alarm)
            preparing.remove(alarm.id)
            if made == nil {
                Log.shared.write("alarm: using the standard sound")
                if let current = current { try? FileManager.default.removeItem(at: Self.clipURL(current)) }
            }
            alarm.soundFile = made
        } else {
            alarm.soundFile = current
        }

        // Tell the system first, so the saved "on" is true.
        if alarm.isOn {
            if let problem = await scheduleReportingProblem(alarm) {
                message = problem
                alarm.isOn = false
            }
        } else {
            scheduler.cancel(id: alarm.id)
        }
        replace(alarm)
    }

    // Switches an alarm on or off (on: schedules it again; off: cancels it).
    func setOn(_ id: UUID, _ on: Bool) async {
        message = nil
        guard var alarm = alarms.first(where: { $0.id == id }), alarm.isOn != on else { return }
        if on {
            guard await allowed() else { return }
            if let problem = await scheduleReportingProblem(alarm) {
                message = problem
                return
            }
        } else {
            scheduler.cancel(id: id)
        }
        alarm.isOn = on
        replace(alarm)
    }

    // Removes the alarm, cancels it with the system and deletes its sound clip.
    func delete(_ id: UUID) {
        scheduler.cancel(id: id)
        if let file = alarms.first(where: { $0.id == id })?.soundFile {
            try? FileManager.default.removeItem(at: Self.clipURL(file))
        }
        alarms.removeAll { $0.id == id }
        store.save(alarms)
    }

    func clearMessage() { message = nil }

    // Called when the app comes to the front: a one-time alarm that already rang is shown
    // as off; an alarm that is on but missing from the system is scheduled again.
    func syncWithSystem() {
        guard scheduler.isSupported, !alarms.isEmpty else { return }
        authorization = scheduler.authorization()
        // Without permission the system's list cannot be read, so do not guess.
        guard authorization == .allowed else { return }
        let live = scheduler.scheduledIDs()
        var again: [WakeAlarm] = []
        var changed = false
        for index in alarms.indices where alarms[index].isOn && !live.contains(alarms[index].id) {
            if alarms[index].weekdays.isEmpty {
                alarms[index].isOn = false
                changed = true
            } else {
                again.append(alarms[index])
            }
        }
        if changed { store.save(alarms) }
        guard !again.isEmpty else { return }
        Log.shared.write("alarm: scheduling \(again.count) missing alarm(s) again")
        Task { [weak self] in
            for alarm in again { try? await self?.scheduler.schedule(alarm) }
        }
    }

    // Starts the alarm's music in the player (after Stop, when keepPlaying is on). Waits a
    // few seconds at most for the library when the app was just started for this.
    func startMusic(for id: UUID) async {
        guard let alarm = alarms.first(where: { $0.id == id }) else { return }
        var steps = 0
        while app.phase != .ready && steps < 20 {
            try? await Task.sleep(nanoseconds: 250_000_000)
            steps += 1
        }
        guard app.phase == .ready else {
            Log.shared.write("alarm: music not started, library not ready")
            return
        }
        var songs: [Track] = []
        var shuffle = false
        switch alarm.source {
        case .topMix:
            await mixes.ensureLoaded()
            if let first = mixes.mixes.first { songs = mixes.tracks(of: first) }
        case .mix(let mixID):
            await mixes.ensureLoaded()
            if let found = mixes.mixes.first(where: { $0.id == mixID }) { songs = mixes.tracks(of: found) }
        case .playlist(let key):
            songs = app.index.playlists.first(where: { $0.key == key })?.tracks ?? []
        case .shuffleAll:
            songs = app.index.tracks
            shuffle = true
        }
        guard !songs.isEmpty else {
            Log.shared.write("alarm: music not started, nothing to play")
            return
        }
        if shuffle {
            player.playShuffled(tracks: songs)
        } else {
            player.play(tracks: songs, from: 0, shuffle: false)
        }
        Log.shared.write("alarm: music started")
    }

    // MARK: helpers

    private static func sorted(_ list: [WakeAlarm]) -> [WakeAlarm] {
        return list.sorted {
            ($0.hour, $0.minute, $0.id.uuidString) < ($1.hour, $1.minute, $1.id.uuidString)
        }
    }

    // Puts the alarm into the list (new or changed), keeps the time order and saves the file.
    private func replace(_ alarm: WakeAlarm) {
        if let index = alarms.firstIndex(where: { $0.id == alarm.id }) {
            alarms[index] = alarm
        } else {
            alarms.append(alarm)
        }
        alarms = Self.sorted(alarms)
        store.save(alarms)
    }

    // True when alarms may be set. Asks the person the first time.
    private func allowed() async -> Bool {
        authorization = scheduler.authorization()
        if authorization == .notAsked {
            authorization = await scheduler.requestAuthorization()
        }
        if authorization != .allowed {
            message = Self.deniedText
            return false
        }
        return true
    }

    // Schedules the alarm; returns the plain-words problem, or nil when it worked.
    private func scheduleReportingProblem(_ alarm: WakeAlarm) async -> String? {
        do {
            try await scheduler.schedule(alarm)
            return nil
        } catch WakeScheduleError.notAllowed {
            return Self.deniedText
        } catch WakeScheduleError.tooMany {
            return Self.tooManyText
        } catch {
            return Self.failedText
        }
    }

    nonisolated private static func clipURL(_ name: String) -> URL {
        return WakeSoundMaker.soundsFolder().appendingPathComponent(name)
    }

    // Deletes clip files that no alarm uses any more (for example after a crash while deleting).
    private func removeOrphanClips() {
        let keep = Set(alarms.compactMap { $0.soundFile })
        Task.detached(priority: .utility) {
            let folder = WakeSoundMaker.soundsFolder()
            let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            for name in files where name.hasPrefix("gufy-wake-") && name.hasSuffix(".caf") && !keep.contains(name) {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            }
        }
    }
}
