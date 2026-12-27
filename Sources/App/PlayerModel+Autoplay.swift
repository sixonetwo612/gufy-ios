import Foundation

// Smart next song (2026-12-19). Autoplay and the playlist Shuffle button; scoring in Sources/Core/NextSong.swift.
// The playlist page (PlaylistViews.swift) calls playSmartShuffled.
extension PlayerModel {
    /// Plays `tracks` in a smart order: the first song is the freshest (not played lately, not skipped, liked),
    /// then each next song is the best fit after the one before (NextSong.order with NextSong.autoplayJitter and a
    /// random seed). With smart shuffle off in Settings it is the plain shuffle (`playShuffled`).
    /// The queue is marked shuffled, so the shuffle button shows on.
    func playSmartShuffled(tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        guard SmartShuffleSetting.isOn, let listening = listening else {
            playShuffled(tracks: tracks)
            return
        }
        Task { [weak self] in
            // The pool is built for exactly these songs (not the library cache), off the main thread.
            let snapshot = TraitsStore.shared.snapshot
            let built = await Task.detached(priority: .userInitiated) { NextSongPool.build(tracks, snapshot) }.value
            guard let self = self else { return }
            let context = listening.nextSongContext(queueKeys: [], recentArtists: [], spread: built.spread,
                                                    habits: listening.habits.habits)
            let pool = built.pool
            let order = await Task.detached(priority: .userInitiated) {
                NextSong.order(pool, first: nil, context: context)
            }.value
            // Songs the order lacks still play (PlayQueue.start adds them at the end).
            self.startFreshQueue(PlayQueue.start(tracks: tracks, order: order))
        }
    }

    // Autoplay: when the playing song is the last in the queue, pick the best-fitting next song and add it at the
    // end, so the normal prefetch and gapless join take it before this song ends. Looks at each queue place once.
    func autoplayCheck() {
        guard AutoplaySetting.isOn, stopAfter == nil, let current = queue.current,
              queue.itemAfterEnd() == nil, autoplayHandledID != current.id,
              listening != nil else { return }
        autoplayHandledID = current.id
        pickAutoplaySong(after: current)
    }

    private func pickAutoplaySong(after current: QueueItem) {
        let startedAt = Date()
        let currentID = current.id
        Task { [weak self] in
            guard let self = self, let listening = self.listening else { return }
            let tracks = self.app.index.tracks
            let store = TraitsStore.shared
            let data = await NextSongPool.shared.candidates(for: tracks, store: store)
            // Worked out again now: the queue may have changed while the pool was being built.
            guard self.queue.current?.id == currentID, self.queue.itemAfterEnd() == nil else {
                self.autoplayLookedAgain(currentID)
                return
            }
            let from = NextSongCandidate(track: current.track, traits: store.traits(for: current.track))
            let recent = self.queue.history.suffix(3).map { $0.track.shownArtist } + [current.track.shownArtist]
            let context = listening.nextSongContext(queueKeys: Set(self.queue.items.map { $0.track.key }),
                                                    recentArtists: recent, spread: data.spread,
                                                    habits: listening.habits.habits)
            // Songs held back from suggestions (Core/SuggestLess.swift) are not in the running.
            let suggest = SuggestLessStore.shared.list
            let picked = await Task.detached(priority: .userInitiated) { () -> Track? in
                let pool = suggest.allowed(data.pool, tracks: tracks, day: SuggestLess.day())
                guard let key = NextSong.pick(after: from, pool: pool, context: context) else { return nil }
                return tracks.first(where: { $0.key == key })
            }.value
            guard let track = picked else {
                Log.shared.write("autoplay none")
                return
            }
            if self.autoplayAdd(track, after: currentID) {
                Log.shared.write("autoplay add ms=\(Int(Date().timeIntervalSince(startedAt) * 1000))")
            } else {
                self.autoplayLookedAgain(currentID)
            }
        }
    }

    // The queue changed before the pick could be used: let the next check try this place again.
    private func autoplayLookedAgain(_ id: Int) {
        if autoplayHandledID == id { autoplayHandledID = nil }
        Log.shared.write("autoplay none reason=queue changed")
    }
}
