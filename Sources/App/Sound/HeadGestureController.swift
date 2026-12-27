import Foundation
import Combine

// Nod to like, shake to skip (PLAN-head-gestures.md). Listens to the AirPods only while the Settings switch is
// on AND music is playing; paused, stopped or switched off = the tracker is stopped, nothing runs.
// No timers, no polling: it reacts to "playing changed" and "a setting changed", and CoreMotion calls it.
// Nod = like the playing song (never unlikes). Shake = next song. Both give a light tap and the Undo banner.

// The detector is a plain value and not thread-safe: it lives in this box, behind a lock, and is only used
// on the tracker's thread (and reset from the main thread).
private final class HeadDetectorBox: @unchecked Sendable {
    private let lock = NSLock()
    private var detector = HeadGestureDetector()

    func feed(_ sample: HeadSample) -> HeadGesture? {
        lock.lock()
        defer { lock.unlock() }
        return detector.feed(sample)
    }

    func reset() {
        lock.lock()
        detector.reset()
        lock.unlock()
    }
}

@MainActor
final class HeadGestureController: ObservableObject {
    private let player: PlayerModel
    private let listening: ListeningModel
    private let tracker = HeadTracker()
    private let box = HeadDetectorBox()
    private var isPlaying = false
    private var tracking = false
    private var cancellables = Set<AnyCancellable>()

    init(player: PlayerModel, listening: ListeningModel) {
        self.player = player
        self.listening = listening
        Self.wire(tracker, box: box, owner: self)
        // Music started or stopped.
        player.$isPlaying
            .removeDuplicates()
            .sink { [weak self] playing in
                // $isPlaying announces the new value before it is stored, so take it from the event.
                self?.isPlaying = playing
                self?.update()
            }
            .store(in: &cancellables)
        // The Settings switch changed (UserDefaults tells us; nothing else wakes us).
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.update() }
            .store(in: &cancellables)
    }

    // The tracker's callbacks run on its own thread, so they are made outside the main actor.
    private nonisolated static func wire(_ tracker: HeadTracker, box: HeadDetectorBox, owner: HeadGestureController) {
        tracker.onSample = { [weak owner] sample in
            guard let gesture = box.feed(sample) else { return }
            Task { @MainActor in owner?.fired(gesture) }
        }
        tracker.onDisconnect = { box.reset() }
    }

    private var switchIsOn: Bool {
        // bool(forKey:) also reads "YES" from a launch argument (UI tests); `as? Bool` would not.
        let d = UserDefaults.standard
        return d.object(forKey: HeadGestureRules.settingKey) == nil ? HeadGestureRules.defaultOn : d.bool(forKey: HeadGestureRules.settingKey)
    }

    // Start or stop the tracker so it matches "switch on and playing".
    private func update() {
        let want = switchIsOn && isPlaying
        if want == tracking { return }
        tracking = want
        box.reset()
        if want { tracker.start() } else { tracker.stop() }
    }

    // A gesture was recognised.
    private func fired(_ gesture: HeadGesture) {
        guard tracking, let track = player.currentTrack else { return }
        switch gesture {
        case .nod:
            let liked = listening.likeIfNeeded(track)
            Haptics.lightTap()
            if liked {
                Log.shared.write("headgesture: nod -> liked \(track.title)")
                UndoCenter.shared.offer(gesture.bannerText) { [weak listening] in
                    // Undo only takes back our like: unlike if it is liked now.
                    if let listening = listening, listening.isLiked(track) { listening.toggleLike(track) }
                }
            } else {
                // Already liked: just a soft tap, no banner.
                Log.shared.write("headgesture: nod -> already liked \(track.title)")
            }
        case .shake:
            let before = player.queue.current?.id
            player.next()
            Haptics.lightTap()
            Log.shared.write("headgesture: shake -> next")
            // The last song: nothing was skipped, so there is nothing to undo.
            guard let landed = player.queue.current?.id, landed != before else { return }
            UndoCenter.shared.offer(gesture.bannerText) { [weak player] in player?.undoSkip(landed: landed) }
        }
    }
}
