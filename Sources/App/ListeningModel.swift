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
    // Batch 7 facts, worked out together with the stats (off the main thread, cached the same way).
    @Published private(set) var firstHeard = FirstHeardIndex()
    @Published private(set) var artistCount = 0
    @Published private(set) var reachedMilestones: [Milestone] = []
    @Published private(set) var nextMilestones: [Milestone] = []
    @Published private(set) var reviewYears: [Int] = []       // years with plays, newest first
    // A milestone reached since the user last saw the list (Home shows a banner for it).
    @Published private(set) var newMilestone: Milestone?
    // The history the facts were worked out from, for the artist and year pages.
    private var snapshot: FactsSnapshot?
    // The user's likes as they are now (a song missing here uses Plex's own rating).
    @Published private(set) var likes: [String: Bool] = [:]
    @Published private(set) var likeMessage: String?

    static let likedAtLeast = 8.0     // a Plex rating of 8 or more (4 stars+) counts as liked

    private let app: AppModel
    // Skips and replays per song, for the smart next song (memory only with -FakePlex).
    let habits: SongHabitsStore
    private let history: HistoryStore
    private let queue: SyncQueue
    private let sync: PlexSyncing
    private var session: PlaySession?
    private var pending: [PlayRecord] = []
    // How the song that plays now will end (set by the player just before it changes), and who to tell about a like.
    private var pendingEnding: (ListenEnding, Double?)?
    var onLiked: ((String) -> Void)?
    private var plexCounts: [String: Int] = [:]    // plays counted since the library was read
    private var computedKey: String?
    // How much each song was played, kept in memory so shuffle and mixes never wait for the disk.
    private(set) var usage: [String: TrackUsage] = [:]
    private var usageTask: Task<Void, Never>?
    private var seedTask: Task<Void, Never>?

    init(app: AppModel, folder: URL = LibraryCache.defaultFolder(), sync: PlexSyncing? = nil) {
        self.app = app
        habits = SongHabitsStore(fake: app.isFake)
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

    // The whole play history once it has finished loading (Home shelves read it).
    func historySnapshot() async -> HistorySnapshot {
        await seedTask?.value
        return await history.snapshot()
    }

    // Batch 9b: history import. Wrappers around the private store, so stats and usage refresh afterwards.
    func addImported(_ records: [PlayRecord]) async {
        await seedTask?.value
        await history.addImported(records, now: Date())
        historyVersion += 1
        reloadUsage()
    }

    func removeImported() async -> Int {
        await seedTask?.value
        let count = await history.removeImported()
        historyVersion += 1
        reloadUsage()
        return count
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

    // What the smart next song needs to know about the listener and the queue.
    func nextSongContext(queueKeys: Set<String>, recentArtists: [String], spread: TraitSpread,
                         habits habitList: SongHabits) -> NextSongContext {
        var liked = Set<String>()
        for (key, set) in likes where set { liked.insert(key) }
        for track in app.index.tracks where likes[track.key] == nil && isLiked(track) { liked.insert(track.key) }
        var last: [String: Int] = [:]
        for (key, use) in usage where use.lastPlayed > 0 { last[key] = use.lastPlayed }
        return NextSongContext(lastPlayed: last, habits: habitList.byKey, liked: liked, avoid: queueKeys,
                               recentArtists: recentArtists, now: Int(Date().timeIntervalSince1970),
                               spread: spread, jitter: NextSong.autoplayJitter,
                               seed: UInt64.random(in: 0...UInt64.max))
    }

    // MARK: following the song that plays

    // A song was loaded. The one before it (if any) ends here, unless this is a retry of the same song.
    func trackStarted(_ track: Track, playing: Bool, retry: Bool, repeatOne: Bool = false) {
        let now = Date()
        if retry, session?.track == track.key {
            session?.setPlaying(playing, at: now)
            return
        }
        // A replay: this song came back soon after its last counted play. Read BEFORE the old session is counted
        // below. The same song loading again (a resume) is not a replay.
        if playing, session?.track != track.key,
           HabitRules.isReplay(lastPlayed: usage[track.key]?.lastPlayed ?? 0,
                               now: Int(now.timeIntervalSince1970), repeatOne: repeatOne) {
            habits.noteReplay(track.key)
        }
        finishSession(ended: false, at: now)
        session = PlaySession(track: track.key, album: track.albumKey, artist: track.artist,
                              duration: track.durationMs.map { Double($0) / 1000 },
                              playing: playing, at: now)
    }

    // The key of the song being followed now (nil when none).
    var playingTrackKey: String? { session?.track }

    // Says how the song that plays now is about to end. The next trackStarted/trackFinished uses it
    // for the listen, once. `position` is seconds into the song (nil for finished: the song's length).
    func noteEnding(_ how: ListenEnding, position: Double?) {
        pendingEnding = (how, position)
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
        let how = pendingEnding
        pendingEnding = nil
        if let record = current.record(ended: ended, at: now) {
            var position = how?.1
            if position == nil, how?.0 == .finished { position = current.duration }
            counted(record, ending: how?.0, endPosition: position)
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

    private func counted(_ record: PlayRecord, ending: ListenEnding? = nil, endPosition: Double? = nil) {
        pending.append(record)
        MixMath.add(record.time, to: &usage[record.track, default: TrackUsage()],
                    now: Int(Date().timeIntervalSince1970))
        plexCounts[record.track, default: 0] += 1
        NotificationCenter.default.post(name: .gufyAutoKeepInputsChanged, object: nil)   // Batch 8: auto downloads
        // Also queue it for the user's own Gufy server (does nothing when signed out).
        if let song = app.index.tracks.first(where: { $0.key == record.track }) {
            AppServices.account?.recordListen(title: song.title,
                                              artist: song.trackArtist.isEmpty ? song.artist : song.trackArtist,
                                              album: song.album, seconds: record.seconds,
                                              playedAt: Date(timeIntervalSince1970: Double(record.time)),
                                              ended: ending, endPosition: endPosition)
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
        if !wasLiked { onLiked?(track.key) }     // a thumbs up for the transition into this song
        NotificationCenter.default.post(name: .gufyAutoKeepInputsChanged, object: nil)   // Batch 8: auto downloads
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
                NotificationCenter.default.post(name: .gufyAutoKeepInputsChanged, object: nil)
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
        let result = await Task.detached(priority: .utility) { () async -> FactsResult in
            let snap = await store.snapshot()
            let stats = StatsMath.compute(records: snap.records, archive: snap.archive,
                                          now: Date(), calendar: calendar)
            let count = ListeningFacts.artistCount(records: snap.records, archive: snap.archive)
            return FactsResult(
                stats: stats,
                firstHeard: ListeningFacts.firstHeard(records: snap.records, archive: snap.archive),
                artistCount: count,
                reached: ListeningFacts.reached(stats: stats, artistCount: count),
                next: ListeningFacts.next(stats: stats, artistCount: count),
                years: ListeningFacts.yearsWithPlays(records: snap.records, calendar: calendar),
                snapshot: FactsSnapshot(records: snap.records, archive: snap.archive))
        }.value
        snapshot = result.snapshot
        firstHeard = result.firstHeard
        artistCount = result.artistCount
        reachedMilestones = result.reached
        nextMilestones = result.next
        reviewYears = result.years
        noteMilestones(result.reached)
        stats = result.stats
        computedKey = key
        isComputing = false
    }

    // MARK: milestones, artist and year pages

    static let milestonesSeenKey = "milestones.seen"

    // First run after the update: remember what is already reached, say nothing.
    // Later: the highest rung not seen before becomes the banner.
    private func noteMilestones(_ reached: [Milestone]) {
        let defaults = UserDefaults.standard
        guard let seen = defaults.stringArray(forKey: ListeningModel.milestonesSeenKey) else {
            defaults.set(reached.map(\.id), forKey: ListeningModel.milestonesSeenKey)
            return
        }
        let fresh = reached.filter { !seen.contains($0.id) }
        // The list is in ladder order with values ascending, so the last new one is the highest.
        newMilestone = fresh.last
    }

    // The banner was dismissed (or opened): never show these again.
    func dismissMilestone() {
        let defaults = UserDefaults.standard
        var seen = defaults.stringArray(forKey: ListeningModel.milestonesSeenKey) ?? []
        for item in reachedMilestones where !seen.contains(item.id) { seen.append(item.id) }
        defaults.set(seen, forKey: ListeningModel.milestonesSeenKey)
        newMilestone = nil
    }

    // One artist's numbers for the artist page (worked out off the main thread).
    func artistListening(_ name: String) async -> ArtistListening {
        await refreshStats()
        guard let snap = snapshot else { return ArtistListening() }
        let calendar = Calendar.current
        return await Task.detached(priority: .utility) {
            ListeningFacts.artist(name, records: snap.records, archive: snap.archive,
                                  now: Date(), calendar: calendar)
        }.value
    }

    // One year in review (nil when that year has no plays).
    func yearReview(_ year: Int) async -> YearReview? {
        await refreshStats()
        guard let snap = snapshot else { return nil }
        let calendar = Calendar.current
        return await Task.detached(priority: .utility) {
            ListeningFacts.yearReview(year: year, records: snap.records, archive: snap.archive,
                                      calendar: calendar)
        }.value
    }
}

extension FirstHeard {
    // "12 Mar 2025", or "over 2 years ago" for plays from before rows kept dates.
    var dateText: String {
        switch self {
        case .at(let time):
            return Date(timeIntervalSince1970: Double(time)).formatted(.dateTime.day().month(.abbreviated).year())
        case .longAgo:
            return "over 2 years ago"
        }
    }

    // "First heard 12 Mar 2025".
    var sentence: String { "First heard " + dateText }
}

// What one stats pass works out (handed from the background task to the main actor in one piece).
private struct FactsResult: @unchecked Sendable {
    var stats: ListeningStats
    var firstHeard: FirstHeardIndex
    var artistCount: Int
    var reached: [Milestone]
    var next: [Milestone]
    var years: [Int]
    var snapshot: FactsSnapshot
}

// A copy of the history records and archive.
struct FactsSnapshot: @unchecked Sendable {
    var records: [PlayRecord]
    var archive: HistoryArchive
}

// The "Smart shuffle" choice in Settings (on unless switched off).
enum SmartShuffleSetting {
    static let key = "smartShuffle"

    static var isOn: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}
