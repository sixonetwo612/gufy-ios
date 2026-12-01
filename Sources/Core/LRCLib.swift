import Foundation

// The public LRCLIB lyrics service (lrclib.net). It is asked only when the user opens the
// lyrics view, only with the song's artist, title, album and length, and a generic User-Agent.
struct LRCLibClient {
    static let host = "https://lrclib.net"
    static let userAgent = "Gufy/1.0"

    let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    // The address of an exact lookup. Every value is percent-encoded (letters, digits and -._~ stay),
    // so a "&" or "+" in a title can never split the query.
    static func getURL(artist: String, title: String, album: String, durationSeconds: Int) -> URL? {
        let query = "artist_name=\(PlexClient.encode(artist))&track_name=\(PlexClient.encode(title))"
            + "&album_name=\(PlexClient.encode(album))&duration=\(durationSeconds)"
        return URL(string: host + "/api/get?" + query)
    }

    // What LRCLIB knows about a song, or nil when it has nothing (HTTP 404 or empty lyrics).
    // Throws on network trouble, so the caller does not remember "none" for a failed try.
    func lyrics(for track: Track) async throws -> LyricsDocument? {
        let seconds = Int(((Double(track.durationMs ?? 0)) / 1000).rounded())
        guard let url = LRCLibClient.getURL(artist: track.artist, title: track.title,
                                            album: track.album, durationSeconds: seconds) else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue(LRCLibClient.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 404 { return nil }
            if !(200..<300).contains(http.statusCode) { throw PlexError("lyrics service answered \(http.statusCode)") }
        }
        return LRCLibClient.document(from: data)
    }

    // Reads LRCLIB's JSON: syncedLyrics is preferred, plainLyrics is the fallback.
    static func document(from data: Data, now: Date = Date()) -> LyricsDocument? {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        if object["instrumental"] as? Bool == true { return nil }
        let synced = (object["syncedLyrics"] as? String) ?? ""
        if !LRC.parse(synced).isEmpty {
            return LyricsDocument(kind: .synced, text: synced, source: "lrclib", savedAt: now)
        }
        let plain = (object["plainLyrics"] as? String) ?? ""
        if !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return LyricsDocument(kind: .plain, text: plain, source: "lrclib", savedAt: now)
        }
        return nil
    }
}
