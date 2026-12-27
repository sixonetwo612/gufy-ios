import Foundation

// Asks MusicBrainz (no key) for the watched artists' releases: one request at a time, at most one a second.
// MusicBrainz is sent artist names and its own ids, and the app's name "Gufy/1.0". Covers come from the
// Cover Art Archive. The rules are in ReleaseRadar.swift. Kept on disk (Caches/releaseradar).
actor ReleaseRadarClient {
    static let shared = ReleaseRadarClient()

    private let session: URLSession
    private let folder: URL
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Double) async throws -> Void
    private var state: RadarState
    private var running = false
    private var lastRequest: Double?
    private var noCover: Set<String> = []

    // The session is the same kind as Deezer's: Wi-Fi only, no mobile data.
    init(session: URLSession = DeezerClient.makeSession(), folder: URL = ReleaseRadarClient.defaultFolder(),
         now: @escaping @Sendable () -> Date = { Date() },
         sleep: @escaping @Sendable (Double) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        self.session = session
        self.folder = folder
        self.now = now
        self.sleep = sleep
        try? FileManager.default.createDirectory(at: folder.appendingPathComponent("covers"),
                                                 withIntermediateDirectories: true)
        let kept = try? Data(contentsOf: folder.appendingPathComponent("state.json"))
        state = kept.flatMap { try? JSONDecoder().decode(RadarState.self, from: $0) } ?? RadarState()
    }

    static func defaultFolder() -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("releaseradar", isDirectory: true)
    }

    func current() -> RadarState { state }

    // Asks what is due. Stops when cancelled, offline or told MusicBrainz is busy; what was fetched stays.
    func round(artists: [RadarArtist]) async {
        guard !running, !artists.isEmpty else { return }
        running = true
        defer { running = false }
        var skipped: Set<String> = []
        while !Task.isCancelled {
            let time = now().timeIntervalSince1970
            guard let step = ReleaseRadar.nextStep(artists: artists, state: state, now: time, skipped: skipped) else {
                let done = state.roundDoneAt.map { ReleaseRadar.isFresh($0, now: time, for: ReleaseRadar.day) } ?? false
                if !done && !ReleaseRadar.isBlocked(state, now: time) {
                    state.roundDoneAt = time
                    save()
                }
                return
            }
            guard await ask(step, skipped: &skipped) else { return }
        }
    }

    // One request. False ends the round.
    private func ask(_ step: RadarStep, skipped: inout Set<String>) async -> Bool {
        let artist: RadarArtist
        let path: String
        let query: [(String, String)]
        switch step {
        case .findArtist(let found):
            artist = found
            path = "artist"
            query = [("query", ReleaseRadar.artistQuery(found.name)), ("limit", "5")]
        case .releases(let found, let id):
            artist = found
            path = "release-group"
            query = [("artist", id), ("type", "album|ep|single"), ("limit", "100")]
        }
        guard var parts = URLComponents(string: "https://musicbrainz.org/ws/2/" + path) else { return false }
        parts.queryItems = (query + [("fmt", "json")]).map { URLQueryItem(name: $0.0, value: $0.1) }
        // A "+" left as it is would be read as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { return false }

        if let last = lastRequest {
            let wait = min(ReleaseRadar.spacing, last + ReleaseRadar.spacing - now().timeIntervalSince1970)
            if wait > 0 {
                do { try await sleep(wait) } catch { return false }
            }
        }
        lastRequest = now().timeIntervalSince1970
        guard let (data, response) = try? await session.data(for: request(url)),
              let status = (response as? HTTPURLResponse)?.statusCode else { return false }
        let time = now().timeIntervalSince1970
        if status == 503 || status == 429 {
            state.blockedUntil = time + ReleaseRadar.backOffSeconds
            save()
            return false
        }
        let field = path == "artist" ? "artists" : "release-groups"
        // A failed or unreadable answer is not kept.
        guard status == 200, let rows = ReleaseRadar.rows(data, field) else {
            skipped.insert(artist.key)
            return true
        }
        switch step {
        case .findArtist:
            state.ids[artist.key] = .init(id: ReleaseRadar.artistID(rows, name: artist.name), at: time)
        case .releases:
            let today = CoverOfDay.day(now())
            let recent = ReleaseRadar.releases(rows).filter { ReleaseRadar.isRecent($0.date, today: today) }
            state.fetched[artist.key] = .init(at: time, releases: recent)
        }
        save()
        return true
    }

    private func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("Gufy/1.0", forHTTPHeaderField: "User-Agent")
        return request
    }

    private func save() {
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: folder.appendingPathComponent("state.json"), options: .atomic)
        }
    }

    // A release group's cover, from the disk or the Cover Art Archive; nil when there is none.
    func coverData(_ id: String) async -> Data? {
        guard ReleaseRadar.isID(id), !noCover.contains(id),
              let url = URL(string: "https://coverartarchive.org/release-group/\(id)/front-500") else { return nil }
        let path = folder.appendingPathComponent("covers").appendingPathComponent(id + ".img")
        if let data = try? Data(contentsOf: path), ArtistExtras.looksLikePicture(data) { return data }
        guard let (data, response) = try? await session.data(for: request(url)) else { return nil }
        guard (response as? HTTPURLResponse)?.statusCode == 200, ArtistExtras.looksLikePicture(data) else {
            noCover.insert(id)   // asked again after the next start
            return nil
        }
        try? data.write(to: path, options: .atomic)
        return data
    }
}
