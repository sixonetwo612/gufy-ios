import Foundation

// Batch 5 contract: every library song's traits (SongTraits), by its Plex file path (Track.part).
// Builder "traits" fills in loading, saving and refreshing; other code only uses `traits(for:)`, `known`
// and `objectWillChange`.
//
// Rules that must always hold:
// - With -FakePlex, traits(for:) is SongTraits.fake(id: track.key) for every song, and nothing touches the network.
// - Battery (DESIGN.md "Performance and battery"): traits are fetched in one burst of POST /api/analysis/features
//   calls (500 paths each), only on Wi-Fi without Low Data Mode, only while signed in to the Gufy server with the
//   analyse right, and only for songs not asked about in the last 7 days. They are kept on disk (Caches) and read
//   back at launch off the main thread. No timers or polling.
// - traits(for:) is a dictionary lookup: cheap enough to call from a list row.

// What is kept on disk: the traits found, and when each song was last asked about.
// Both are keyed by Track.part (the key of `byFile`); the server itself is asked with Track.file.
struct TraitsCache: Codable, Equatable {
    var traits: [String: SongTraits] = [:]
    var asked: [String: Date] = [:]

    // A song unknown to the server is asked again only after this many days.
    static let recheckDays = 7

    // True when the song should go in the next ask: no traits yet, and never asked or asked over 7 days ago.
    func isDue(_ key: String, now: Date) -> Bool {
        if traits[key] != nil { return false }
        guard let last = asked[key] else { return true }
        return now.timeIntervalSince(last) >= Double(Self.recheckDays) * 86_400
    }

    static func read(_ file: URL) -> TraitsCache {
        guard let data = try? Data(contentsOf: file),
              let saved = try? JSONDecoder().decode(TraitsCache.self, from: data) else { return TraitsCache() }
        return saved
    }

    func write(to file: URL) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: file, options: .atomic)
    }

    // Caches/traits.json
    static var defaultFile: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("traits.json")
    }
}

// The server's answer to POST /api/analysis/features, keeping the sound of each song.
struct FeatureTraitsAnswer: Decodable {
    struct Song: Decodable {
        let file: String
        let traits: SongTraits?

        private enum Keys: String, CodingKey { case file, sound }

        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: Keys.self)
            file = try box.decode(String.self, forKey: .file)
            // A song without "sound", or with a sound that can not be read, simply has no traits.
            let wire = try? box.decodeIfPresent(SongTraits.Wire.self, forKey: .sound)
            traits = wire.flatMap { SongTraits(wire: $0) }
        }
    }
    let songs: [Song]
}

// A copy of the traits that can be handed to a background task (the store itself lives on the main thread).
struct TraitsSnapshot: Sendable {
    let fake: Bool
    let byFile: [String: SongTraits]

    func traits(for track: Track) -> SongTraits? {
        if fake { return SongTraits.fake(id: track.key) }
        return byFile[track.part]
    }
}

@MainActor
final class TraitsStore: ObservableObject {
    static let shared = TraitsStore(fake: ProcessInfo.processInfo.arguments.contains("-FakePlex"))

    let fake: Bool
    @Published private(set) var byFile: [String: SongTraits] = [:]

    private let cacheFile: URL?
    private let now: () -> Date
    private var asked: [String: Date] = [:]
    private var loaded = false
    private var refreshing = false
    // Set after a 403: the account may not analyse songs, until the next sign-in.
    private var notAllowed = false
    // Set by GufyApp (the demo never sets them).
    private var client: GufyServerClient?
    private var isSignedIn: () -> Bool = { false }
    private var network: () -> NetworkState = { NetworkState(isOnline: false) }

    // Songs per ask (the server takes up to 500).
    static let chunkSize = 500

    // `cacheFile`: where the traits are kept (nil = nowhere; the demo and most tests).
    init(fake: Bool, cacheFile: URL? = nil, now: @escaping () -> Date = { Date() }) {
        self.fake = fake
        self.cacheFile = fake ? nil : cacheFile
        self.now = now
    }

    // Called once at launch: what the store needs to ask the server.
    func configure(client: GufyServerClient, isSignedIn: @escaping () -> Bool, network: @escaping () -> NetworkState) {
        self.client = client
        self.isSignedIn = isSignedIn
        self.network = network
    }

    func traits(for track: Track) -> SongTraits? {
        if fake { return SongTraits.fake(id: track.key) }
        return byFile[track.part]
    }

    // How many library songs have traits (shown on Build a set / search when few are known yet).
    var known: Int { byFile.count }

    // For background work: the traits as they are now.
    var snapshot: TraitsSnapshot { TraitsSnapshot(fake: fake, byFile: byFile) }

    // The same rule as AutoMix without "mobile data": online, on Wi-Fi, not a hotspot, not Low Data Mode.
    static func mayFetch(_ state: NetworkState) -> Bool {
        return state.isOnline && state.onWiFi && !state.isExpensive && !state.isConstrained
    }

    // MARK: disk

    // Reads the saved traits (off the main thread). Safe to call again; it reads once.
    func loadFromDisk() async {
        guard !loaded else { return }
        loaded = true
        guard let file = cacheFile else { return }
        let saved = await Task.detached(priority: .utility) { TraitsCache.read(file) }.value
        // Anything fetched while reading wins.
        byFile = saved.traits.merging(byFile) { _, fresh in fresh }
        asked = saved.asked.merging(asked) { _, fresh in fresh }
        Log.shared.write("traits cache read songs=\(saved.traits.count)")
    }

    // Writes the cache off the main thread and waits for it.
    private func saveToDisk() async {
        guard let file = cacheFile else { return }
        let copy = TraitsCache(traits: byFile, asked: asked)
        await Task.detached(priority: .utility) { copy.write(to: file) }.value
    }

    // MARK: asking the server

    // The library was loaded or changed: ask about songs that are due (see the rules at the top).
    func libraryChanged(tracks: [Track]) {
        guard !fake else { return }
        Task { await refresh(tracks: tracks) }
    }

    // A sign-in worked: a new account may be allowed, so try again.
    func accountSignedIn(tracks: [Track]) {
        notAllowed = false
        libraryChanged(tracks: tracks)
    }

    // Reads the disk cache, then fetches what is missing for `tracks` in bursts of 500.
    func refresh(tracks: [Track]) async {
        guard !fake else { return }
        await loadFromDisk()
        guard !refreshing, !notAllowed, let client = client, isSignedIn(), Self.mayFetch(network()) else { return }
        refreshing = true
        defer { refreshing = false }

        // Songs due, by their server file path. Songs saved by an older app version have no path yet.
        let cache = TraitsCache(traits: byFile, asked: asked)
        let at = now()
        var due: [(file: String, part: String)] = []
        var seen = Set<String>()
        for track in tracks {
            guard let file = track.file, !file.isEmpty, !track.part.isEmpty,
                  seen.insert(track.part).inserted, cache.isDue(track.part, now: at) else { continue }
            due.append((file, track.part))
        }
        guard !due.isEmpty else { return }

        var asks = 0
        var found = 0
        var start = 0
        while start < due.count {
            // Stop at once when the network stops being Wi-Fi.
            guard Self.mayFetch(network()), isSignedIn() else { break }
            let chunk = Array(due[start..<min(start + Self.chunkSize, due.count)])
            start += Self.chunkSize
            do {
                let answer = try await client.featureTraits(files: chunk.map { $0.file })
                asks += 1
                var added = byFile
                for song in chunk {
                    asked[song.part] = at
                    if let traits = answer[song.file] {
                        added[song.part] = traits
                        found += 1
                    }
                }
                byFile = added
            } catch GufyError.notAllowed {
                notAllowed = true
                Log.shared.write("traits: not allowed")
                break
            } catch {
                // Not reachable now; the songs stay due and are tried at the next library load.
                Log.shared.write("traits ask failed")
                break
            }
        }
        await saveToDisk()
        Log.shared.write("traits refreshed asks=\(asks) due=\(due.count) found=\(found) known=\(byFile.count)")
    }
}
