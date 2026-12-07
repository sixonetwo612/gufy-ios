import Foundation

// Batch 5b: the library list and the library-wide lyrics search (gufy_server src/library.rs and src/lyrics.rs). Built by IF.
extension GufyServerClient {
    // GET /api/library/songs/count -> how many songs the server keeps for this account.
    func libraryCount() async throws -> Int {
        throw GufyError.server(501) // TODO(IF)
    }

    // PUT /api/library/songs {songs: [...]} -> (kept, skipped). Replaces the account's list. 404 -> GufyError.server(404): the server is
    // too old (no party-lyrics branch yet); callers then stop trying until the next launch.
    func libraryUpload(_ songs: [LibrarySongWire]) async throws -> (songs: Int, skipped: Int) {
        throw GufyError.server(501) // TODO(IF)
    }

    // GET /api/lyrics/search?q= (percent-encoded) -> at most 50 hits of this account's library. 404 -> [] (server too old).
    func lyricsSearch(_ query: String) async throws -> [ServerLyricHit] {
        throw GufyError.server(501) // TODO(IF)
    }

    // GET /api/lyrics/status. 404 -> nil (server too old).
    func lyricsStatus() async throws -> ServerLyricStatus? {
        throw GufyError.server(501) // TODO(IF)
    }
}
