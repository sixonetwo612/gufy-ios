import Foundation

// Batch 9a (B4): asks Deezer's public catalogue (no key needed) about an artist: their fan count and the artists
// Deezer relates to them. Deezer is sent the artist's name and nothing else.
// What it says is kept on disk (Caches/deezer) for a week. One shared URLSession that never uses mobile data or
// Low Data Mode, short bursts only, no timers.
actor DeezerClient {
    static let shared = DeezerClient()

    private let session: URLSession
    private let folder: URL
    private let now: @Sendable () -> Date

    init(session: URLSession = DeezerClient.makeSession(), folder: URL = DeezerClient.defaultFolder(),
         now: @escaping @Sendable () -> Date = { Date() }) {
        self.session = session
        self.folder = folder
        self.now = now
        try? FileManager.default.createDirectory(at: folder.appendingPathComponent("pics"), withIntermediateDirectories: true)
    }

    // Wi-Fi only: no mobile data, no Low Data Mode (the same rule the app's other optional fetches follow).
    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.allowsExpensiveNetworkAccess = false
        config.allowsConstrainedNetworkAccess = false
        config.timeoutIntervalForRequest = 10
        config.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: config)
    }

    static func defaultFolder() -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("deezer", isDirectory: true)
    }

    private func file(for name: String) -> URL {
        folder.appendingPathComponent(Format.fnv1a64Hex("deezer|" + ArtistExtras.key(name)) + ".json")
    }

    // The artist and their related artists: from the disk when kept less than a week ago, else from Deezer.
    // nil when Deezer could not be asked (offline, Low Data Mode, an error); that is not kept, so it is tried again later.
    func extras(for name: String) async -> DeezerExtras? {
        let path = file(for: name)
        if let data = try? Data(contentsOf: path), let kept = try? JSONDecoder().decode(DeezerExtras.self, from: data),
           ArtistExtras.isFresh(savedAt: kept.savedAt, now: now().timeIntervalSince1970) {
            return kept
        }
        guard let found = await get("https://api.deezer.com/search/artist", query: [("q", name), ("limit", "10")]) else { return nil }
        var made = DeezerExtras(savedAt: now().timeIntervalSince1970, artist: nil, related: [])
        if let artist = ArtistExtras.bestMatch(searchJSON: found, name: name) {
            guard let list = await get("https://api.deezer.com/artist/\(artist.id)/related", query: [("limit", "20")]) else { return nil }
            made.artist = artist
            made.related = ArtistExtras.related(json: list)
        }
        if let data = try? JSONEncoder().encode(made) { try? data.write(to: path, options: .atomic) }
        return made
    }

    // The bytes of a Deezer picture, from the disk or Deezer's picture store (never anywhere else); nil when unavailable.
    func pictureData(_ address: String) async -> Data? {
        guard ArtistExtras.isDeezerPicture(address), let url = URL(string: address) else { return nil }
        let path = folder.appendingPathComponent("pics").appendingPathComponent(Format.fnv1a64Hex(address) + ".img")
        if let data = try? Data(contentsOf: path), ArtistExtras.looksLikePicture(data) { return data }
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              ArtistExtras.looksLikePicture(data) else { return nil }
        try? data.write(to: path, options: .atomic)
        return data
    }

    // Removes kept pictures older than two weeks (called once at launch of the first use).
    func prunePictures() {
        let pics = folder.appendingPathComponent("pics")
        let old = now().addingTimeInterval(-14 * 24 * 3600)
        let files = (try? FileManager.default.contentsOfDirectory(
            at: pics, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for url in files {
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let date, date < old { try? FileManager.default.removeItem(at: url) }
        }
    }

    private func get(_ base: String, query: [(String, String)]) async -> Data? {
        guard var parts = URLComponents(string: base) else { return nil }
        parts.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        guard let url = parts.url else { return nil }
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
