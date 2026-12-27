import Combine
import Foundation
import SwiftUI
import UIKit

// The "Made for you" mixes and the weekly recap.
//
// Battery rules: nothing runs on a timer. A rebuild is tried when the app opens or Home
// appears, only when it is due (mixes once a day, the recap once a week), only while the
// app is on screen, and never right after a song was started. The work itself runs off
// the main thread and the result is cached on disk.
@MainActor
final class MixesModel: ObservableObject {
    @Published private(set) var mixes: [Mix] = [] {
        didSet { if mixes != oldValue { pushTopMix() } }
    }
    @Published private(set) var recap: WeeklyRecap? {
        didSet { pushTopMix() }       // the AI may rename the mixes
    }
    @Published private(set) var radioAvailable = false

    // The player tells us when a song has just been started (set by the app).
    var isPlayerBusy: () -> Bool = { false }

    fileprivate let app: AppModel
    private let listening: ListeningModel
    private let folder: URL
    private let writer: RecapWriter?
    private var cache: MixCache?
    private var loaded = false
    private var working = false
    private var askedAgain = false
    private var heldWatch: AnyCancellable?

    init(app: AppModel, listening: ListeningModel, folder: URL? = nil, writer: RecapWriter? = nil) {
        self.app = app
        self.listening = listening
        if app.isFake {
            let fake = FileManager.default.temporaryDirectory.appendingPathComponent("gufy-fake-mixes", isDirectory: true)
            try? FileManager.default.removeItem(at: fake)
            self.folder = fake
            self.writer = writer ?? FakeRecapWriter()
        } else {
            self.folder = folder ?? LibraryCache.defaultFolder()
            self.writer = writer ?? RecapWriters.make()
        }
        // A song held back or put back changes what the mixes show.
        heldWatch = SuggestLessStore.shared.$version.dropFirst().sink { [weak self] _ in self?.objectWillChange.send() }
    }

    // The name to show: the AI's fun name when there is one.
    func name(of mix: Mix) -> String {
        MixMath.shownName(id: mix.id, title: mix.title, aiNames: recap?.mixNames ?? [:])
    }

    // Without the songs held back from suggestions today. Liked songs is the listener's own list: all of it.
    func tracks(of mix: Mix) -> [Track] {
        let index = app.index
        if mix.id == "liked" { return index.tracks(keys: mix.trackKeys) }
        return SuggestLessStore.shared.allowed(mix: mix.id, keys: mix.trackKeys, songsID: index.songsID) {
            index.tracks(keys: mix.trackKeys)
        }
    }

    // Tells the widgets which mix is first (only does anything when it really changed).
    private func pushTopMix() {
        let top = mixes.first
        WidgetSync.shared.mixesChanged(id: top?.id, name: top.map { name(of: $0) })
    }

    // Loads the saved mixes if that has not happened yet (a widget button can start the app in the background).
    func ensureLoaded() async { await loadFromDisk() }

    // True when the AI recap can exist on this phone (so its cards may be shown at all).
    var recapSupported: Bool { writer != nil }

    // MARK: the daily and weekly work

    func refreshIfDue() {
        // Asked again while busy: remember it and look once more when the first pass ends.
        guard !working else { askedAgain = true; return }
        working = true
        Task { [weak self] in
            await self?.run()
            self?.working = false
            if self?.askedAgain == true {
                self?.askedAgain = false
                self?.refreshIfDue()
            }
        }
    }

    private var mixFile: URL { folder.appendingPathComponent("mixes.json") }
    private var recapFile: URL { folder.appendingPathComponent("recap.json") }

    private func loadFromDisk() async {
        guard !loaded else { return }
        loaded = true
        let mixFile = mixFile, recapFile = recapFile
        let found = await Task.detached(priority: .utility) { () -> (MixCache?, WeeklyRecap?) in
            let decoder = JSONDecoder()
            let cache = (try? Data(contentsOf: mixFile)).flatMap { try? decoder.decode(MixCache.self, from: $0) }
            let recap = (try? Data(contentsOf: recapFile)).flatMap { try? decoder.decode(WeeklyRecap.self, from: $0) }
            return (cache, recap)
        }.value
        cache = found.0
        mixes = found.0?.mixes ?? []
        radioAvailable = found.0?.radioAvailable == true
        recap = found.1
    }

    private var appIsOnScreen: Bool { app.isFake || UIApplication.shared.applicationState == .active }

    private func run() async {
        await loadFromDisk()
        guard appIsOnScreen, !app.index.tracks.isEmpty else { return }
        let now = Int(Date().timeIntervalSince1970)
        let mixesDue = MixSchedule.shouldRebuild(builtAt: cache?.builtAt, mixCount: mixes.count, now: now)
            || cache.map { MixSchedule.isOutdated($0, now: now, calendar: .current) } == true
        let radioUnknown = cache?.radioAvailable == nil && app.server != nil
        let recapDue = writer != nil && RecapSchedule.isDue(generatedAt: recap?.generatedAt, now: now)
        guard mixesDue || radioUnknown || recapDue else { return }

        // Wait a moment, then make sure no song is just starting: playback comes first.
        if !app.isFake {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard appIsOnScreen, !isPlayerBusy() else { return }
        }

        let usage = await listening.usageSnapshot()
        let tracks = app.index.tracks
        if mixesDue {
            let likes = listening.likes
            let suggest = SuggestLessStore.shared.list
            let built = await Task.detached(priority: .utility) {
                MixMath.build(tracks: tracks, usage: usage, likes: likes, now: now, suggest: suggest)
            }.value
            mixes = built
            cache = MixCache(builtAt: now, mixes: built, radioAvailable: cache?.radioAvailable,
                             version: MixSchedule.version)
        }
        if mixesDue || radioUnknown {
            if let answer = await probeRadio(tracks: tracks, usage: usage) {
                cache?.radioAvailable = answer
                radioAvailable = answer
            }
        }
        if let cache = cache { save(cache, to: mixFile) }
        if recapDue { await writeRecap(now: now, tracks: tracks) }
    }

    // Asks Plex once whether "nearest" gives anything, using the most played song.
    private func probeRadio(tracks: [Track], usage: [String: TrackUsage]) async -> Bool? {
        guard let server = app.server,
              let seed = tracks.max(by: { MixMath.plays($0, usage: usage) < MixMath.plays($1, usage: usage) })
        else { return nil }
        do {
            let found = try await app.radio.nearest(server: server, trackKey: seed.key, limit: 5)
            return !found.isEmpty
        } catch {
            return nil     // unknown (offline?): ask again next time
        }
    }

    private func writeRecap(now: Int, tracks: [Track]) async {
        guard let writer = writer else { return }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return }
        await listening.refreshStats()
        guard let stats = listening.stats, stats.weekPlays > 0 else { return }
        let titles = Dictionary(tracks.map { ($0.key, $0.title) }, uniquingKeysWith: { first, _ in first })
        let summary = RecapPrompt.summary(
            weekSeconds: stats.weekSeconds, weekPlays: stats.weekPlays, streak: stats.currentStreak,
            busiestHour: RecapPrompt.busiestHour(stats.grid),
            artists: stats.topArtists.map { $0.id },
            songs: stats.topSongs.compactMap { titles[$0.id] })
        let current = mixes.filter { !MixMath.keepsOwnName($0.id) }
        // Low priority: this must never slow down anything the person is doing. (Not .background:
        // on a busy phone or CI machine that level can wait a very long time before it runs at all.
        // The demo needs the card quickly, so it uses a normal level.)
        let level: TaskPriority = app.isFake ? .userInitiated : .utility
        let result = await Task.detached(priority: level) { () -> (text: String, names: [String: String])? in
            try? await writer.write(summary: summary, mixes: current)
        }.value
        guard let result = result, !result.text.isEmpty else { return }
        let fresh = WeeklyRecap(generatedAt: now, text: result.text, mixNames: result.names)
        recap = fresh
        save(fresh, to: recapFile)
    }

    private func save<T: Encodable & Sendable>(_ value: T, to file: URL) {
        let folder = folder
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(value) { try? data.write(to: file, options: .atomic) }
        }
    }
}

// A fixed recap for the -FakePlex screenshots.
struct FakeRecapWriter: RecapWriter {
    func write(summary: String, mixes: [Mix]) async throws -> (text: String, names: [String: String]) {
        let names = ["onrepeat": "Late-night loop", "deepcuts": "Hidden gems", "liked": "Pure hearts",
                     "rediscover": "Blast from the past"]
        return ("You lived in your headphones this week, mostly after dark. Your favourites kept coming back, and a few quiet gems slipped into the mix.",
                names.filter { key, _ in mixes.contains { $0.id == key } })
    }
}

enum RecapWriters {
    // The Apple model writer, or nil when this phone cannot run it (then no recap is shown).
    static func make() -> RecapWriter? {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) { return AppleRecapWriter.makeIfAvailable() }
        #endif
        return nil
    }
}

extension MixesModel {
    // Plays the song, then songs that sound like it (from Plex's "nearest").
    func startRadio(from seed: Track, player: PlayerModel) async {
        guard let server = app.server else { return }
        let found = (try? await app.radio.nearest(server: server, trackKey: seed.key, limit: 60)) ?? []
        let near = app.index.tracks(keys: found.map { $0.key }).filter { $0.key != seed.key }
        let similar = SuggestLessStore.shared.allowed(near)
        guard !similar.isEmpty else { return }
        player.play(tracks: [seed] + similar, from: 0, shuffle: false)
    }
}
