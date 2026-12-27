import Foundation

// Asks Apple's public iTunes catalogue (no key) for an artist's music videos. Apple is sent the artist's name,
// then Apple's own id for them, and nothing else. What it says ("none" too) is kept on disk for a day.
actor AppleVideoClient {
    static let shared = AppleVideoClient()

    private struct Kept: Codable {
        var savedAt: Double
        var videos: [AppleVideo]
    }

    private let session: URLSession
    private let folder: URL
    private let now: @Sendable () -> Date
    private var running: [String: Task<[AppleVideo], Never>] = [:]   // one request at a time per artist

    // The session is the same kind as Deezer's: Wi-Fi only, no mobile data.
    init(session: URLSession = DeezerClient.makeSession(), folder: URL = AppleVideoClient.defaultFolder(),
         now: @escaping @Sendable () -> Date = { Date() }) {
        self.session = session
        self.folder = folder
        self.now = now
        try? FileManager.default.createDirectory(at: folder.appendingPathComponent("pics"), withIntermediateDirectories: true)
    }

    static func defaultFolder() -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("applevideos", isDirectory: true)
    }

    // The artist's videos; empty when there are none or Apple could not be asked.
    func videos(for name: String) async -> [AppleVideo] {
        let key = ArtistExtras.key(name)
        if let task = running[key] { return await task.value }
        let task = Task { await self.load(name, key: key) }
        running[key] = task
        let found = await task.value
        running[key] = nil
        return found
    }

    private func load(_ name: String, key: String) async -> [AppleVideo] {
        let path = folder.appendingPathComponent(Format.fnv1a64Hex("videos|" + key) + ".json")
        if let data = try? Data(contentsOf: path), let kept = try? JSONDecoder().decode(Kept.self, from: data),
           AppleVideos.isFresh(savedAt: kept.savedAt, now: now().timeIntervalSince1970) {
            return kept.videos
        }
        // A failed or unreadable answer is not kept, so it is asked again next time.
        guard let search = await get("https://itunes.apple.com/search",
                                     query: [("term", name), ("entity", "musicArtist"), ("limit", "10")]),
              AppleVideos.rows(search) != nil else { return [] }
        var videos: [AppleVideo] = []
        if let id = AppleVideos.artistID(searchJSON: search, name: name) {
            guard let list = await get("https://itunes.apple.com/lookup",
                                       query: [("id", "\(id)"), ("entity", "musicVideo"), ("limit", "200")]),
                  AppleVideos.rows(list) != nil else { return [] }
            videos = AppleVideos.videos(lookupJSON: list)
        }
        let kept = Kept(savedAt: now().timeIntervalSince1970, videos: videos)
        if let data = try? JSONEncoder().encode(kept) { try? data.write(to: path, options: .atomic) }
        return videos
    }

    // The bytes of a video's picture, from the disk or Apple's picture store; nil when unavailable.
    func pictureData(_ address: String) async -> Data? {
        guard AppleVideos.isApplePicture(address), let url = URL(string: address) else { return nil }
        let path = folder.appendingPathComponent("pics").appendingPathComponent(Format.fnv1a64Hex(address) + ".img")
        if let data = try? Data(contentsOf: path), ArtistExtras.looksLikePicture(data) { return data }
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              ArtistExtras.looksLikePicture(data) else { return nil }
        try? data.write(to: path, options: .atomic)
        return data
    }

    private func get(_ base: String, query: [(String, String)]) async -> Data? {
        guard var parts = URLComponents(string: base) else { return nil }
        parts.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        // A "+" left as it is would be read as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { return nil }
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
