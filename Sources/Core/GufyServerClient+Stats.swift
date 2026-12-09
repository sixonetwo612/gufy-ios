import Foundation

// Batch 9a (B4): the two stats calls behind the fire badge and "Fans also like".
// Both are quiet: not signed in, or a server that is too old (404), gives an empty list.
extension GufyServerClient {
    // GET /api/stats/hot?days=30 -> the server's most played songs (at most ten), a JSON list.
    func hotSongs(days: Int = 30) async throws -> [HotSong] {
        guard isSignedIn else { return [] }
        let (status, data) = try await authorized("/api/stats/hot?days=\(days)", body: nil, method: "GET")
        if status == 404 { return [] }
        guard status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
        // This runs on the client's own actor, not the main thread.
        guard let songs = try? JSONDecoder().decode([HotSong].self, from: data) else { throw GufyError.server(status) }
        return songs
    }

    // GET /api/stats/also?artist=<name> -> what the fans of that artist on this server also play.
    func alsoArtists(for artist: String) async throws -> [ServerArtist] {
        guard isSignedIn else { return [] }
        let text = Self.percentEncoded(artist)
        let (status, data) = try await authorized("/api/stats/also?artist=\(text)", body: nil, method: "GET")
        if status == 404 { return [] }
        guard status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
        return ArtistExtras.serverArtists(from: data)
    }
}
