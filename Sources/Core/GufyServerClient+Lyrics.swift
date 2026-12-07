import Foundation

// Batch 5b: the library list and the library-wide lyrics search (gufy_server src/library.rs and src/lyrics.rs).
extension GufyServerClient {
    // Letters, digits and - . _ ~ stay as they are; everything else is %-encoded (so "/", "?", "&", "#" and spaces are safe).
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func percentEncoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    // What the server answers to the count and upload calls.
    private struct CountAnswer: Decodable {
        let songs: Int
        let skipped: Int
    }

    private struct SongsBody: Encodable {
        let songs: [LibrarySongWire]
    }

    // GET /api/library/songs/count -> how many songs the server keeps for this account.
    func libraryCount() async throws -> Int {
        let (status, data) = try await authorized("/api/library/songs/count", body: nil, method: "GET")
        guard status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
        guard let answer = try? JSONDecoder().decode(CountAnswer.self, from: data) else { throw GufyError.server(status) }
        return answer.songs
    }

    // PUT /api/library/songs {songs: [...]} -> (kept, skipped). Replaces the account's list. 404 -> GufyError.server(404): the server is
    // too old (no party-lyrics branch yet); callers then stop trying until the next launch.
    func libraryUpload(_ songs: [LibrarySongWire]) async throws -> (songs: Int, skipped: Int) {
        // Encoded here, on the client's own actor, so a 20,000-song list never touches the main thread.
        let body = try JSONEncoder().encode(SongsBody(songs: songs))
        let (status, data) = try await authorized("/api/library/songs", body: body, method: "PUT")
        if status == 404 { throw GufyError.server(404) }
        guard status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
        guard let answer = try? JSONDecoder().decode(CountAnswer.self, from: data) else { throw GufyError.server(status) }
        return (answer.songs, answer.skipped)
    }

    // GET /api/lyrics/search?q= (percent-encoded) -> at most 50 hits of this account's library. 404 -> [] (server too old).
    func lyricsSearch(_ query: String) async throws -> [ServerLyricHit] {
        let text = Self.percentEncoded(query)
        let (status, data) = try await authorized("/api/lyrics/search?q=\(text)", body: nil, method: "GET")
        if status == 404 { return [] }
        guard status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
        guard let hits = try? JSONDecoder().decode([ServerLyricHit].self, from: data) else { throw GufyError.server(status) }
        return hits
    }

    // GET /api/lyrics/status. 404 -> nil (server too old).
    func lyricsStatus() async throws -> ServerLyricStatus? {
        let (status, data) = try await authorized("/api/lyrics/status", body: nil, method: "GET")
        if status == 404 { return nil }
        guard status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
        guard let answer = try? JSONDecoder().decode(ServerLyricStatus.self, from: data) else { throw GufyError.server(status) }
        return answer
    }
}
