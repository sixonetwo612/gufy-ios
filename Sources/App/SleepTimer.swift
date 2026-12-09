import Foundation

// The sleep timer. Pick minutes (or "end of this song"): when the time is up the song playing is
// allowed to finish, then the music stops. The stopping itself is `PlayerModel.stopAfter`.
//
// Battery: one sleeping Task that wakes once, at `endsAt`. No repeating timer, no polling.
@MainActor
final class SleepTimer: ObservableObject {
    // When the minutes run out (nil when no countdown is running).
    @Published private(set) var endsAt: Date?
    // True once the time is up (or "end of this song" was chosen) and the song is being let finish.
    @Published private(set) var waitingForSongEnd = false

    // Set by PlayerModel. `arm` asks it to stop after this song (false when nothing is playing);
    // `disarm` takes that back.
    var arm: (@MainActor () -> Bool)?
    var disarm: (@MainActor () -> Void)?

    // Set by PlayerModel. Used when the soundbed is on: starts it and eases the song out (false when nothing plays).
    var meltIntoSoundbed: (@MainActor () -> Bool)?

    private var wait: Task<Void, Never>?

    var isActive: Bool { endsAt != nil || waitingForSongEnd }

    // Count down `minutes`, then let the song finish and stop.
    func start(minutes: Int) {
        guard minutes > 0 else { return }
        reset()
        let end = Date().addingTimeInterval(Double(minutes) * 60)
        endsAt = end
        wait = Task { [weak self] in
            let left = end.timeIntervalSinceNow
            if left > 0 { try? await Task.sleep(for: .seconds(left)) }
            guard let self = self, !Task.isCancelled else { return }
            self.timeIsUp()
        }
        WidgetSync.shared.sleepTimerChanged(endsAt)
    }

    // No countdown: just stop when the song playing now ends.
    func startEndOfSong() {
        reset()
        waitingForSongEnd = arm?() ?? false
        WidgetSync.shared.sleepTimerChanged(nil)    // no fixed stop time
    }

    // Turn it off (also takes back a "stop after this song" it asked for).
    func cancel() {
        reset()
        WidgetSync.shared.sleepTimerChanged(nil)
    }

    // The same as cancel, without telling the Live Activity (start tells it once, at the end).
    private func reset() {
        SoundbedPlayer.shared.stop()    // a new, changed or cancelled timer ends the soundbed
        wait?.cancel()
        wait = nil
        endsAt = nil
        let wasWaiting = waitingForSongEnd
        waitingForSongEnd = false
        if wasWaiting { disarm?() }
    }

    // PlayerModel calls this when the stop point was reached or cleared.
    func songEndWaitOver() {
        waitingForSongEnd = false
    }

    private func timeIsUp() {
        wait = nil
        endsAt = nil
        let soundbedOn = UserDefaults.standard.object(forKey: Batch9Keys.soundbed) as? Bool ?? Batch9Keys.soundbedDefault
        if soundbedOn, meltIntoSoundbed?() == true {
            waitingForSongEnd = false       // the song is easing out into the soundbed, nothing to wait for
        } else {
            waitingForSongEnd = arm?() ?? false
        }
        WidgetSync.shared.sleepTimerChanged(nil)    // time is up: the countdown is over
    }
}
