import Foundation

// One song as the Plex server lists it.
struct Track: Codable, Hashable, Identifiable {
    var id: String { key }

    let key: String            // Plex's "ratingKey"
    let title: String
    let artist: String         // the album's artist
    let trackArtist: String    // set when the song's own artist differs ("A & B")
    let album: String
    let albumKey: String
    let number: Int?           // track number on its disc
    let disc: Int?
    let durationMs: Int?
    let part: String           // path of the audio file on the server
    let container: String
    let codec: String
    let bitrate: Int?
    let bitDepth: Int?
    let samplingRate: Int?
    let thumb: String?         // cover picture path on the server
    let year: Int?
    let addedAt: Int           // seconds since 1970, 0 when unknown
    let genre: String
    let viewCount: Int?        // how often Plex says it was played (nil in an older cache)
    let lastViewedAt: Int?     // when Plex says it was last played, seconds since 1970 (nil: never, or an older cache)
    let userRating: Double?    // the user's rating, 0 to 10 (10 = liked)
    // The song's file path on the Plex server (Media > Part > file). nil in a library saved by an
    // older app version; AutoMix then reads it from Plex when it needs it.
    let file: String?

    init(
        key: String, title: String, artist: String = "", trackArtist: String = "",
        album: String = "", albumKey: String = "", number: Int? = nil, disc: Int? = nil,
        durationMs: Int? = nil, part: String = "", container: String = "", codec: String = "",
        bitrate: Int? = nil, bitDepth: Int? = nil, samplingRate: Int? = nil,
        thumb: String? = nil, year: Int? = nil, addedAt: Int = 0, genre: String = "",
        viewCount: Int? = nil, lastViewedAt: Int? = nil, userRating: Double? = nil, file: String? = nil
    ) {
        self.key = key
        self.title = title
        self.artist = artist
        self.trackArtist = trackArtist
        self.album = album
        self.albumKey = albumKey
        self.number = number
        self.disc = disc
        self.durationMs = durationMs
        self.part = part
        self.container = container
        self.codec = codec
        self.bitrate = bitrate
        self.bitDepth = bitDepth
        self.samplingRate = samplingRate
        self.thumb = thumb
        self.year = year
        self.addedAt = addedAt
        self.genre = genre
        self.viewCount = viewCount
        self.lastViewedAt = lastViewedAt
        self.userRating = userRating
        self.file = file
    }

    // The artist line under a song's title.
    var shownArtist: String {
        return trackArtist.isEmpty ? artist : trackArtist
    }
}

// A playlist with its songs in playlist order.
// `itemIDs` runs alongside `tracks`: Plex's own id for each entry (needed to remove or move it).
// It is empty for a playlist saved by an older version of the app.
struct Playlist: Codable, Hashable, Identifiable {
    var id: String { key }
    let key: String
    var title: String
    var tracks: [Track]
    var itemIDs: [String] = []

    init(key: String, title: String, tracks: [Track], itemIDs: [String] = []) {
        self.key = key
        self.title = title
        self.tracks = tracks
        self.itemIDs = itemIDs
    }

    enum CodingKeys: String, CodingKey { case key, title, tracks, itemIDs }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        key = try box.decode(String.self, forKey: .key)
        title = try box.decode(String.self, forKey: .title)
        tracks = try box.decode([Track].self, forKey: .tracks)
        itemIDs = try box.decodeIfPresent([String].self, forKey: .itemIDs) ?? []
    }

    // True when every song has its Plex entry id, so it can be edited.
    var isEditable: Bool { itemIDs.count == tracks.count }
}

// Everything read from the server; this is what gets cached as JSON.
struct MusicLibrary: Codable {
    var tracks: [Track]
    var playlists: [Playlist]
    var fetchedAt: Date

    static let empty = MusicLibrary(tracks: [], playlists: [], fetchedAt: Date(timeIntervalSince1970: 0))
}

// A Plex server the app talks to.
// The token is kept out of the saved JSON on purpose: it lives in the Keychain.
struct PlexServer: Codable, Hashable, Identifiable {
    var id: String { machine.isEmpty ? uri : machine }

    var name: String
    var uri: String           // best address that answered, without a trailing "/"
    var machine: String       // the server's own id ("clientIdentifier"), may be empty
    var remote: Bool          // true when reached from outside its home network
    var token: String = ""

    enum CodingKeys: String, CodingKey {
        case name, uri, machine, remote
    }

    init(name: String, uri: String, machine: String, remote: Bool, token: String) {
        self.name = name
        self.uri = uri
        self.machine = machine
        self.remote = remote
        self.token = token
    }
}

// A sign-in PIN from plex.tv.
struct PlexPin: Equatable {
    let id: Int
    let code: String
}

// A server as plex.tv lists it, with its addresses best first.
struct ListedServer: Equatable {
    let name: String
    let token: String
    let machine: String?
    let connections: [String]
    let local: [Bool]          // whether each address is on the server's own network
}

// An error with a plain message that never holds a token.
struct PlexError: Error, LocalizedError, Equatable {
    let message: String
    let status: Int?          // the HTTP status, when the server answered with an error
    init(_ message: String, status: Int? = nil) {
        self.message = message
        self.status = status
    }
    var errorDescription: String? { message }
}
