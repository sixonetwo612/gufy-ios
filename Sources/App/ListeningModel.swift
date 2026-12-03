import Foundation
import SwiftUI

// Listening history, Plex sync, likes and the cached stats, in one place.
//
// Battery rules: no timers, no polling. Plays are collected in memory and written in
// batches (when a song changes and when the app goes to the background), always on the
// history actor, never on the main thread. Plex is told about a play, a like or an
// unlike only when it happens, or once when the network comes back.
@MainActor
final class ListeningModel: ObservableObject {
    // Goes up whenever plays were written; the stats page recomputes only when it changed.
    @Published private(set) var historyVersion = 0
    @Published private(set) var stats: ListeningStats?
    @Published private(set) var isComputing = false
    // The user's likes as they are now (a song missing here uses Plex's own rating).
    @Published private(set) var likes: [String: Bool] = [:]
    @Published private(set) var likeMessage: String?

    static let likedAtLeast = 8.0     // a Plex rating of 8 or more (4 stars+) counts as liked

    private let app: AppModel
    private let history: HistoryStore
    private let queue: SyncQueue
    private let sync: PlexSyncing
    private var session: PlaySession?
    private var pending: [PlayRecord] = []
    private var plexCounts: [String: Int] = [:]    // plays counted since the library was read
    private var computedKey: String?
    // How much each song was played, kept in memory so shuffle and mixes never wait for the disk.
    private(set) var usage: [String: TrackUsage] = [:]
    private var usageTask: Task<Void, Never>?
    private var seedTask: Task<Void, Never>?

    init(app: AppModel, folder: URL = LibraryCache.defaultFolder(), sync: PlexSyncing? = nil) {
        self.app = app
        if app.isFake {
            // The demo gets its own throw-away history so screenshots have something to show.
            let fake = FileManager.default.temporaryDirectory
                .appendingPathComponent("gufy-fake-history", isDirectory: true)
            try? FileManager.default.removeItem(at: fake)
            let store = HistoryStore(folder: fake)
            history = store
            queue = SyncQueue(file: nil)
            let seeded = FakeHistory.records(tracks: app.index.tracks, now: Date())
            seedTask = Task.detached { await store.append(seeded) }
        } else {
            let store = HistoryStore(folder: folder)
            history = store
            queue = SyncQueue(file: folder.appendingPathComponent("sync-queue.json"))
            Task.detached(priority: .utility) { await store.compact(now: Date()) }
        }
        self.sync = sync ?? app.plexSync
        app.onOnline = { [weak self] in self?.flushSync() }
        // Likes that never reached Plex still show as they were set.
        let waiting = queue
        Task { [weak self] in
            for item in await waiting.pending() where item.kind == "rate" {
                self?.likes[item.key] = item.rating >= 0
            }
        }
        reloadUsage()
    }

    // MARK: usage (for smart shuffle and mixes)

    // Reads the history once, off the main thread, and works out the plays per song.
    func reloadUsage() {
        let store = history
        let seed = seedTask
        usageTask = Task { [weak self] in
            await seed?.value
            let now = Int(Date().timeIntervalSince1970)
            let result = await Task.detached(priority: .utility) { () async -> [String: TrackUsage] in
                let snapshot = await store.snapshot()
                return MixMath.usage(records: snapshot.records, archive: snapshot.archive, now: now)
            }.value
            self?.usage = result
        }
    }

    // The usage once it has finished loading.
    func usageSnapshot() async -> [String: TrackUsage] {
        await usageTask?.value
        return usage
    }

    // What smart shuffle needs for these songs, or nil when the user chose plain shuffle.
    func shuffleContext(for tracks: [Track]) -> SmartShuffleContext? {
        guard SmartShuffleSetting.isOn else { return nil }
        var last: [String: Int] = [:]
        var liked = Set<String>()
        for track in tracks {
            if let at = usage[track.key]?.lastPlayed, at > 0 { last[track.key] = at }
            if isLiked(track) { liked.insert(track.key) }
        }
        return SmartShuffleContext(lastPlayed: last, liked: liked,
                                   now: Int(Date().timeIntervalSince1970),
                                   seed: UInt64.random(in: 0...UInt64.max))
    }

    // MARK: following the song that plays

    // A song was loaded. The one before it (if any) ends here, unless this is a retry of the same song.
    func trackStarted(_ track: Track, playing: Bool, retry: Bool) {
        let now = Date()
        if retry, session?.track == track.key {
            session?.setPlaying(playing, at: now)
            return
        }
        finishSession(ended: false, at: now)
        session = PlaySession(track: track.key, album: track.albumKey, artist: track.artist,
                              duration: track.durationMs.map { Double($0) / 1000 },
                              playing: playing, at: now)
    }

    func setPlaying(_ playing: Bool) {
        session?.setPlaying(playing, at: Date())
    }

    // The song stopped being the current one (`ended`: it played to its end by itself).
    func trackFinished(ended: Bool) {
        finishSession(ended: ended, at: Date())
        flushPending()
    }

    private func finishSession(ended: Bool, at now: Date) {
        guard var current = session else { return }
        session = nil
        if let record = current.record(ended: ended, at: now) {
            counted(record)
        }
        if !pending.isEmpty { flushPending() }
    }

    // The app goes to the background: write what is waiting, and count the song that is
    // playing now when it already earned it (so a killed app does not lose it).
    func appBackgrounded() {
        if var current = session, let record = current.record(ended: false, at: Date()) {
            session = current
            counted(record)
        }
        flushPending()
    }

    private func counted(_ record: PlayRecord) {
        pending.append(record)
        MixMath.add(record.time, to: &usage[record.track, default: TrackUsage()],
                    now: Int(Date().timeIntervalSince1970))
        plexCounts[record.track, default: 0] += 1
        // Also queue it for the user's own Gufy server (does nothing when signed out).
        if let song = app.index.tracks.first(where: { $0.key == record.track }) {
            AppServices.account?.recordListen(title: song.title,
                                              artist: song.trackArtist.isEmpty ? song.artist : song.trackArtist,
                                              album: song.album, seconds: record.seconds,
                                              playedAt: Date(timeIntervalSince1970: Double(record.time)))
        }
        guard !app.isFake, let server = app.server else { return }
        let queue = queue
        let sync = sync
        Task.detached {
            _ = await queue.send(.scrobble(record.track), server: server, using: sync)
        }
    }

    // Writes the waiting plays in one batch, off the main thread.
    private func flushPending() {
        guard !pending.isEmpty else { return }
        let batch = pending
        pending = []
        let store = history
        Task { [weak self] in
            await store.append(batch)
            self?.historyVersion += 1
        }
    }

    // MARK: Plex sync

    // Sends whatever is waiting (called when the network comes back and when the app opens).
    func flushSync() {
        guard !app.isFake, let server = app.server else { return }
        let queue = queue
        let sync = sync
        Task.detached {
            await queue.flush(server: server, using: sync)
        }
    }

    // MARK: likes and play counts

    func isLiked(_ track: Track) -> Bool {
        if let set = likes[track.key] { return set }
        return (track.userRating ?? 0) >= ListeningModel.likedAtLeast
    }

    // Plex's play count plus the plays counted since the library was last read.
    func playCount(_ track: Track) -> Int {
        return (track.viewCount ?? 0) + (plexCounts[track.key] ?? 0)
    }

    // Heart on or off at once; if Plex refuses, it goes back.
    func toggleLike(_ track: Track) {
        let wasLiked = isLiked(track)
        likes[track.key] = !wasLiked
        likeMessage = nil
        WidgetSync.shared.likeChanged(key: track.key, liked: !wasLiked)
        guard !app.isFake, let server = app.server else { return }
        let rating = wasLiked ? -1 : 10
        let queue = queue
        let sync = sync
        Task { [weak self] in
            let outcome = await queue.send(.rate(track.key, rating), server: server, using: sync)
            guard let self = self else { return }
            if outcome == .rejected {
                self.likes[track.key] = wasLiked
                WidgetSync.shared.likeChanged(key: track.key, liked: wasLiked)
                self.likeMessage = "Could not save that rating."
                Log.shared.write("rating rejected by the server, reverted")
            }
        }
    }

    // MARK: stats

    // Works the stats out (off the main thread) when the history changed since last time,
    // or the day changed. Otherwise the cached result stays.
    func refreshStats() async {
        let calendar = Calendar.current
        let today = StatsMath.dayIndex(Date(), calendar: calendar)
        let key = "\(historyVersion)-\(today)"
        if key == computedKey, stats != nil { return }
        isComputing = true
        let store = history
        // Demo mode: wait for the made-up history, or the stats come out empty and get cached.
        await seedTask?.value
        let result = await Task.detached(priority: .utility) { () async -> ListeningStats in
            let snapshot = await store.snapshot()
            return StatsMath.compute(records: snapshot.records, archive: snapshot.archive,
                                     now: Date(), calendar: calendar)
        }.value
        stats = result
        computedKey = key
        isComputing = false
    }
}

// The "Smart shuffle" choice in Settings (on unless switched off).
enum SmartShuffleSetting {
    static let key = "smartShuffle"

    static var isOn: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}
