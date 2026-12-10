import Foundation

// The Song info sheet's data: what the Gufy server worked out about the song playing
// (tempo, key, sections, where the singing is, energy per bar). See SongMap.
//
// Only for songs played from their Original file (the server knows a song by its file's hash).
// The map is small, so it is fetched on any network. Nothing runs until the sheet asks.
// The demo (-FakePlex) shows a fixed made-up map (FakeSongMap) and never calls the server.
//
// How the server makes a map: the full analysis job (`POST /api/analysis/request`) writes map.json
// next to the song's other analysis files; `GET /api/analysis/{hash}/wait` says when that job is
// done. A song analysed before maps existed gets its map from a slow catch-up, so a map can still
// be missing for a while after the job reads "ready".
@MainActor
final class SongInfoModel: ObservableObject {
    enum Status: Equatable {
        case idle                 // nothing asked yet
        case loading
        case ready(SongMap)
        case waiting              // the server is still working the song out (asked it to)
        case unavailable(String)  // a short reason to show, e.g. "Play the Original file to see song info."
    }

    @Published private(set) var status: Status = .idle
    // The song (BlendSong.identity) the last load was for, so a screen can tell whether `status` is about the song now playing.
    private(set) var loadedIdentity: String?

    // Set by GufyApp: true while signed in to the Gufy server.
    var isSignedIn: () -> Bool = { true }

    let isFake: Bool
    private let client: GufyServerClient
    private let hashes: HashBook

    // Maps already fetched, by song hash, so reopening the sheet is instant.
    private var cache: [String: SongMap] = [:]
    // Set after a 403: the account may not analyse songs, until the next sign-in.
    private var notAllowed = false
    // The newest load; an older one must not publish its answer.
    private var generation = 0
    private var running: Task<Void, Never>?
    // How long to wait between rounds when the map is still missing though the job is done.
    private let pause: UInt64

    private static let signInText = "Sign in to your Gufy server in Settings to see song info."
    private static let originalText = "Song info needs the song's Original file. Play it on Wi-Fi once."
    private static let deniedText = "Your Gufy account can't use song analysis."
    private static let noSongText = "Your Gufy server doesn't have this song."
    private static let failedText = "Your Gufy server couldn't work this song out."
    private static let unreachableText = "Couldn't reach your Gufy server."

    init(client: GufyServerClient, hashes: HashBook,
         isFake: Bool = ProcessInfo.processInfo.arguments.contains("-FakePlex"),
         pauseSeconds: Double = 5) {
        self.client = client
        self.hashes = hashes
        self.isFake = isFake
        self.pause = UInt64(pauseSeconds * 1_000_000_000)
    }

    // For the mini player edge: the map of a song, fetched once and kept. It never asks the server to make
    // a map and never shows an error; nil means "no map" and the edge just carries on without one.
    // Songs that failed are remembered too, so there is one try per song.
    private var quietMisses = Set<String>()

    func quietMap(for song: BlendSong?) async -> SongMap? {
        if isFake { return FakeSongMap.make(duration: song?.duration ?? 200) }
        guard isSignedIn(), !notAllowed, let song = song,
              let hash = await hashes.hash(identity: song.identity, file: song.file, isOriginal: song.isOriginal) else { return nil }
        if let cached = cache[hash] { return cached }
        if quietMisses.contains(hash) { return nil }
        do {
            if let map = try await client.songMap(hash: hash) {
                cache[hash] = map
                return map
            }
        } catch {
            if Task.isCancelled || error is CancellationError { return nil }
        }
        quietMisses.insert(hash)
        return nil
    }

    // Batch 9e (Beat pads): the beat grid of a song, quietly like quietMap. Fake mode -> an even
    // 120 bpm grid. Else the server's /beats (kept in beatCache), falling back to BeatGrid.fromMap of
    // the song's map. nil when neither gives a usable grid; the pads then stay off.
    private var beatCache: [String: BeatGrid] = [:]

    func beatGrid(for song: BlendSong?) async -> BeatGrid? {
        if isFake { return BeatGrid.even(bpm: 120, duration: song?.duration ?? 200) }
        guard isSignedIn(), !notAllowed, let song = song,
              let hash = await hashes.hash(identity: song.identity, file: song.file, isOriginal: song.isOriginal) else { return nil }
        if let cached = beatCache[hash] { return cached }
        if let grid = try? await client.beats(hash: hash), grid.isUsable {
            beatCache[hash] = grid
            return grid
        }
        if Task.isCancelled { return nil }
        if let map = await quietMap(for: song), let grid = BeatGrid.fromMap(map), grid.isUsable {
            beatCache[hash] = grid
            return grid
        }
        return nil
    }

    // The 403 rule, as AutoMix: the account may not analyse songs until the next sign-in.
    func accountSignedIn() {
        notAllowed = false
    }

    // Loads the map for `song` (PlayerModel.currentSong). Called when the sheet opens and when
    // the song changes while it is open. A newer call replaces an older one's answer.
    func load(_ song: BlendSong?) async {
        generation += 1
        let mine = generation
        loadedIdentity = song?.identity
        running?.cancel()
        let task = Task { [weak self] () -> Void in
            guard let model = self else { return }
            await model.run(song, generation: mine)
        }
        running = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    // True while this run is still the newest one and not cancelled.
    private func current(_ mine: Int) -> Bool {
        return mine == generation && !Task.isCancelled
    }

    private func publish(_ new: Status, generation mine: Int) {
        guard current(mine) else { return }
        status = new
        switch new {
        case .ready: Log.shared.write("song info ready")
        case .waiting: Log.shared.write("song info waiting")
        case .unavailable(let text): Log.shared.write("song info unavailable reason=\(reason(of: text))")
        default: break
        }
    }

    // A short code for the log (never the text's wording, never anything about the song).
    private func reason(of text: String) -> String {
        if text == Self.signInText { return "signed-out" }
        if text == Self.originalText { return "no-original" }
        if text == Self.deniedText { return "not-allowed" }
        if text == Self.noSongText { return "not-on-server" }
        if text == Self.failedText { return "analysis-failed" }
        return "unreachable"
    }

    private func run(_ song: BlendSong?, generation mine: Int) async {
        if isFake {
            publish(.ready(FakeSongMap.make(duration: song?.duration ?? 200)), generation: mine)
            return
        }
        guard isSignedIn() else {
            publish(.unavailable(Self.signInText), generation: mine)
            return
        }
        guard let song = song else {
            publish(.unavailable(Self.originalText), generation: mine)
            return
        }
        if notAllowed {
            publish(.unavailable(Self.deniedText), generation: mine)
            return
        }
        publish(.loading, generation: mine)
        guard let hash = await hashes.hash(identity: song.identity, file: song.file, isOriginal: song.isOriginal) else {
            publish(.unavailable(Self.originalText), generation: mine)
            return
        }
        guard current(mine) else { return }
        if let cached = cache[hash] {
            publish(.ready(cached), generation: mine)
            return
        }
        do {
            let answer = try await fetch(hash: hash, generation: mine)
            publish(answer, generation: mine)
        } catch GufyError.notAllowed {
            notAllowed = true
            publish(.unavailable(Self.deniedText), generation: mine)
        } catch {
            if Task.isCancelled || error is CancellationError { return }
            publish(.unavailable(Self.unreachableText), generation: mine)
        }
    }

    // Fetches the map, asking the server to make it when it is missing.
    private func fetch(hash: String, generation mine: Int) async throws -> Status {
        let rate = AutoMixEngine.preferredRates[0]
        if let map = try await client.songMap(hash: hash) {
            cache[hash] = map
            return .ready(map)
        }
        let asked = try await client.requestAnalysis(hash: hash, rate: rate, priority: "soon")
        if asked.needsUpload { return .unavailable(Self.noSongText) }
        publish(.waiting, generation: mine)
        for _ in 0..<15 {
            let known = try await client.waitAnalysis(hash: hash, rate: rate, timeout: 20)
            if !current(mine) { return .idle }
            if known.needsUpload { return .unavailable(Self.noSongText) }
            if !known.ready && !known.isBusy && known.state != "missing" {
                return .unavailable(Self.failedText)
            }
            if let map = try await client.songMap(hash: hash) {
                cache[hash] = map
                return .ready(map)
            }
            // The job is done but the map is not there yet (an older song): don't hammer the server.
            if known.ready { try await Task.sleep(nanoseconds: pause) }
        }
        return .unavailable(Self.unreachableText)
    }
}
