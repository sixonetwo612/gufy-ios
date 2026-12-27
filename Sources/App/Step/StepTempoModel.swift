import Foundation
import CoreMotion
import Combine

// Batch 9e (Step tempo): steps from CMPedometer, songs that fit them.
// No timers: the step rate is read as updates arrive, and the queue is looked at only when the song changes.
@MainActor
final class StepTempoModel: ObservableObject {
    static let shared = StepTempoModel()

    // "-FakeSteps" skips CoreMotion: Start goes straight to 168 steps a minute.
    static let isFake = ProcessInfo.processInfo.arguments.contains("-FakeSteps")

    @Published var state: StepState = .off
    // True when the last pick found no song that fits the pace.
    @Published private(set) var noSongsFit = false

    private let pedometer = CMPedometer()
    private var readings: [Double] = []        // recent steps-a-minute readings, newest last
    private var pickedFor: Double?             // the step rate the queue was picked for
    private var player: PlayerModel?
    private var automix: AutoMixModel?
    private var libraryTracks: () -> [Track] = { [] }
    private var songWatch: AnyCancellable?
    private var skipNextChange = false
    private var startedAt = Date()
    private var run = 0                        // goes up on Stop, so a pick still being made is dropped
    private var picking = false                // the first pick is being made

    // Called by the card each time it appears, so the model can reach the player and the library.
    func attach(player: PlayerModel, automix: AutoMixModel, tracks: @escaping () -> [Track]) {
        self.player = player
        self.automix = automix
        self.libraryTracks = tracks
    }

    // MARK: start and stop

    func start() {
        guard state == .off || state == .needsPermission || state == .unavailable else { return }
        pickedFor = nil
        noSongsFit = false
        readings = []
        if Self.isFake {
            reachedRunning(spm: 168)
            return
        }
        guard CMPedometer.isCadenceAvailable() else { state = .unavailable; return }
        switch CMPedometer.authorizationStatus() {
        case .denied, .restricted: state = .needsPermission; return
        default: break
        }
        state = .waiting
        startedAt = Date()
        pedometer.startUpdates(from: startedAt) { [weak self] data, error in
            // Updates arrive off the main thread: take the numbers out here, then hop over.
            let cadence = data?.currentCadence?.doubleValue
            let failed = error != nil
            Task { @MainActor in self?.gotUpdate(cadence: cadence, failed: failed) }
        }
    }

    func stop() {
        pedometer.stopUpdates()
        songWatch = nil
        readings = []
        pickedFor = nil
        noSongsFit = false
        run += 1
        picking = false
        state = .off
    }

    // MARK: live readings

    private func gotUpdate(cadence: Double?, failed: Bool) {
        guard state != .off else { return }
        if failed, CMPedometer.authorizationStatus() == .denied || CMPedometer.authorizationStatus() == .restricted {
            pedometer.stopUpdates()
            state = .needsPermission
            return
        }
        guard let spm = StepTempo.stepsPerMinute(cadence: cadence) else { return }
        readings.append(spm)
        if readings.count > 20 { readings.removeFirst(readings.count - 20) }
        guard let smooth = StepTempo.smoothed(readings) else { return }
        let shown = Int(smooth.rounded())
        if state != .running(spm: shown) { state = .running(spm: shown) }
        // Nothing playing yet (first time, or no song fitted): try to pick now.
        if pickedFor == nil { reachedRunning(spm: smooth) }
    }

    // MARK: picking songs

    private func halfTime() -> Bool {
        UserDefaults.standard.object(forKey: Batch9Keys.stepHalfTime) as? Bool ?? Batch9Keys.stepHalfTimeDefault
    }

    // Held-back songs are left out; filtered off the main thread because the library is big.
    private func candidates() async -> [(track: Track, bpm: Double?)] {
        let held = SuggestLessStore.shared.list
        let all = libraryTracks()
        let open = await Task.detached(priority: .userInitiated) { held.allowed(all, day: SuggestLess.day()) }.value
        return open.map { track in
            (track: track, bpm: TraitsStore.shared.traits(for: track)?.bpm)
        }
    }

    // The step rate is steady: play songs that fit it (the first time) and start watching song changes.
    private func reachedRunning(spm: Double) {
        state = .running(spm: Int(spm.rounded()))
        guard pickedFor == nil, !picking, player != nil else { return }
        picking = true
        Task { await pickFirst(spm: spm) }
    }

    private func pickFirst(spm: Double) async {
        let mine = run
        let pool = await candidates()
        guard mine == run, let player = player else { return }   // stopped meanwhile
        picking = false
        let songs = StepTempo.pick(pool, spm: spm, halfTime: halfTime(), avoid: [], count: 25)
        if songs.isEmpty {
            noSongsFit = true
            return
        }
        noSongsFit = false
        pickedFor = spm
        skipNextChange = true
        player.play(tracks: songs, from: 0, shuffle: false)
        keepBeat()
        watchSongs(player)
    }

    private func watchSongs(_ player: PlayerModel) {
        songWatch = player.$queue
            .map { $0.current?.id }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in self?.songChanged() }
            }
    }

    // On a new song: look at the pace again, and pick again only if it moved a lot.
    private func songChanged() {
        guard case .running = state else { return }
        if skipNextChange { skipNextChange = false; keepBeat(); return }
        keepBeat()
        if Self.isFake { return }
        let now = Date()
        pedometer.queryPedometerData(from: now.addingTimeInterval(-60), to: now) { [weak self] data, _ in
            let steps = data?.numberOfSteps.doubleValue
            Task { @MainActor in self?.gotMinute(steps: steps) }
        }
    }

    // `steps` is the step count of the last 60 seconds, which is the steps a minute.
    private func gotMinute(steps: Double?) {
        guard case .running = state else { return }
        let fromQuery = steps.flatMap { StepTempo.stepsPerMinute(cadence: $0 / 60) }
        guard let spm = fromQuery ?? StepTempo.smoothed(readings) else { return }
        state = .running(spm: Int(spm.rounded()))
        guard let old = pickedFor, StepTempo.shouldRepick(old: old, new: spm) else { return }
        Task { await repick(spm: spm, old: old) }
    }

    private func repick(spm: Double, old: Double) async {
        let mine = run
        let pool = await candidates()
        // Stopped, or picked again, meanwhile: leave the queue alone.
        guard mine == run, pickedFor == old, let player = player else { return }
        // Keep the song playing; keys of songs already played are not picked again.
        let queue = player.queue
        let played = Set(queue.items.prefix(queue.index + 1).map { $0.track.key })
        let songs = StepTempo.pick(pool, spm: spm, halfTime: halfTime(), avoid: played, count: 25)
        guard !songs.isEmpty else { return }
        let upcoming = queue.upcoming.count
        if upcoming > 0 { player.removeUpcoming(atOffsets: IndexSet(0..<upcoming)) }
        player.addToQueue(songs, next: true)
        pickedFor = spm
    }

    // A blend in the Natural style may change the tempo; Smooth keeps the beat. Other styles already keep it.
    private func keepBeat() {
        guard let automix = automix, automix.enabled, automix.style == .natural, automix.nextMixStyle == nil else { return }
        automix.nextMixStyle = .smooth
    }
}
