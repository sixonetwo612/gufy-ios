import Foundation

// Batch 5b: the party queue. The wire shapes of the Gufy server's party routes (gufy_server branch `party-lyrics`, src/party.rs),
// the library list the phone sends (src/library.rs) and the lyrics search (src/lyrics.rs). All JSON is snake_case on the wire.
//
// A party is a listening-together session (`/api/together`) whose host turned the party on. People add songs of the HOST's library
// (searched on the server, from the list the host's phone sent) and vote; the most votes play first. Guests without the app use the
// server's page `/party/CODE`; people with the app join with their Gufy account.

// What the server's `together::Song` is: the song the host plays, as the host names it.
struct PartySong: Codable, Equatable {
    var title: String
    var artist: String
    var album: String = ""
    var durationMs: Int?

    enum CodingKeys: String, CodingKey {
        case title, artist, album
        case durationMs = "duration_ms"
    }
}

// One song in the party queue.
struct PartyItem: Codable, Equatable, Identifiable {
    let id: Int
    let key: String           // the HOST's Track.key (Plex ratingKey)
    let title: String
    let artist: String
    let album: String
    let durationMs: Int?
    let by: String            // who added it
    let atMs: Int64
    let votes: Int
    let voted: Bool           // the caller voted for it
    let mine: Bool            // the caller added it (may take it back)

    enum CodingKeys: String, CodingKey {
        case id, key, title, artist, album, by, votes, voted, mine
        case durationMs = "duration_ms"
        case atMs = "at_ms"
    }
}

struct PartyMe: Codable, Equatable {
    let name: String
    let guest: Bool
    let host: Bool
    let open: Int             // open songs the caller added
    let left: Int?            // how many more they may add; nil = no limit (the host)
}

// GET /api/together/{code}/party, and the answer of most party calls.
struct PartyView: Codable, Equatable {
    let code: String
    let hostName: String
    let on: Bool
    let perGuest: Int
    let song: PartySong?
    let positionMs: Int
    let playing: Bool
    let atMs: Int64
    let serverMs: Int64
    let items: [PartyItem]    // already in the server's order: most votes, then oldest, then lowest id
    let guests: [String]
    let me: PartyMe

    enum CodingKeys: String, CodingKey {
        case code, on, song, playing, items, guests, me
        case hostName = "host_name"
        case perGuest = "per_guest"
        case positionMs = "position_ms"
        case atMs = "at_ms"
        case serverMs = "server_ms"
    }
}

// The server's `together::Session` (POST /api/together and the start of PUT /api/together/{code}).
struct TogetherSession: Codable, Equatable {
    let code: String
    let hostName: String

    enum CodingKeys: String, CodingKey {
        case code
        case hostName = "host_name"
    }
}

// One song of a library as the server keeps it (src/library.rs LibrarySong): what the phone sends, and what a party search answers.
struct LibrarySongWire: Codable, Equatable {
    let key: String
    var file: String = ""
    let title: String
    var artist: String = ""
    var album: String = ""
    var durationMs: Int?

    enum CodingKeys: String, CodingKey {
        case key, file, title, artist, album
        case durationMs = "duration_ms"
    }
}

// One hit of GET /api/lyrics/search: a song of the caller's own library (by the caller's own key) and the line that matched.
struct ServerLyricHit: Codable, Equatable {
    let key: String
    let file: String
    let title: String
    let artist: String
    let album: String
    let line: String
}

// GET /api/lyrics/status.
struct ServerLyricStatus: Codable, Equatable {
    let songs: Int
    let checked: Int
    let found: Int
    let online: Bool
}

// Party codes and links. A code is six of "ABCDEFGHJKLMNPQRSTUVWXYZ23456789" (no 0, O, 1, I), read in any case.
enum PartyLink {
    static let alphabet = Set("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    // A typed code made what the server keeps, or nil. " abc234 " -> "ABC234"; "ABC10O" -> nil; "ABC23" -> nil.
    static func code(_ typed: String) -> String? {
        let code = typed.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.count == 6, code.allSatisfy({ alphabet.contains($0) }) else { return nil }
        return code
    }

    // The code in a party link, or nil: gufy://party/ABC234, and the web page's own address https://host/party/ABC234 (any host,
    // any case, an optional trailing slash). Anything else -> nil.
    static func code(from url: URL) -> String? {
        let scheme = url.scheme?.lowercased()
        var parts = url.pathComponents.filter { $0 != "/" }
        if scheme == "gufy" {
            guard url.host?.lowercased() == "party" else { return nil }
        } else if scheme == "https" || scheme == "http" {
            guard parts.first?.lowercased() == "party" else { return nil }
            parts.removeFirst()
        } else {
            return nil
        }
        guard parts.count == 1 else { return nil }
        return code(parts[0])
    }

    // The guests' page for a party on a server address: base "https://gufy.example.com" (with or without a trailing slash or path)
    // -> "https://gufy.example.com/party/ABC234". This is what the QR code holds.
    static func page(base: URL, code: String) -> URL {
        base.appendingPathComponent("party").appendingPathComponent(code)
    }

    // The app's own link for a party: gufy://party/ABC234.
    static func appLink(code: String) -> URL {
        URL(string: "gufy://party/\(code)")!
    }
}
