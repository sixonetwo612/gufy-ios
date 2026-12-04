import Foundation

// A link that opens a song or an album in Gufy, for sharing: gufy://album?title=...&artist=...
// It names the music only by its title and artist. It never holds a Plex token, a server
// address, a song or album id of the server, or anything about the account, so it is safe to
// post anywhere. Whoever opens it finds the album in their own library, by name.
enum GufyLink: Equatable {
    case album(title: String, artist: String)
    case song(title: String, artist: String, album: String)

    static let scheme = "gufy"
    // Names longer than this are cut (a link stays short).
    static let maxLength = 200

    var url: URL {
        var parts = URLComponents()
        parts.scheme = Self.scheme
        switch self {
        case .album(let title, let artist):
            parts.host = "album"
            parts.queryItems = [Self.item("title", title), Self.item("artist", artist)]
        case .song(let title, let artist, let album):
            parts.host = "song"
            parts.queryItems = [Self.item("title", title), Self.item("artist", artist), Self.item("album", album)]
        }
        return parts.url ?? URL(string: "\(Self.scheme)://album")!
    }

    // Reads a link. nil for anything that is not a Gufy album or song link.
    static func parse(_ url: URL) -> GufyLink? {
        guard url.scheme?.lowercased() == scheme,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = parts.host?.lowercased() else { return nil }
        func value(_ name: String) -> String {
            let found = parts.queryItems?.first(where: { $0.name == name })?.value ?? ""
            return String(found.prefix(maxLength))
        }
        switch host {
        case "album":
            let title = value("title")
            return title.isEmpty ? nil : .album(title: title, artist: value("artist"))
        case "song":
            let title = value("title")
            return title.isEmpty ? nil : .song(title: title, artist: value("artist"), album: value("album"))
        default:
            return nil
        }
    }

    private static func item(_ name: String, _ value: String) -> URLQueryItem {
        URLQueryItem(name: name, value: String(value.prefix(maxLength)))
    }

    // MARK: finding it in a library

    // Lower case, no accents, no spare spaces: "Beyoncé " matches "beyonce".
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // The album this link points to: a song link points to the album the song is on.
    // A matching title and artist wins; a matching title with another artist is the fallback.
    func findAlbum(in albums: [Album]) -> Album? {
        let wantedTitle: String
        let wantedArtist: String
        switch self {
        case .album(let title, let artist): wantedTitle = title; wantedArtist = artist
        case .song(let title, let artist, let album):
            if album.isEmpty {
                // No album name: look for an album holding a song with this title and artist.
                let song = Self.fold(title), who = Self.fold(artist)
                return albums.first { album in
                    album.tracks.contains { Self.fold($0.title) == song && (who.isEmpty || Self.fold($0.shownArtist) == who) }
                }
            }
            wantedTitle = album; wantedArtist = artist
        }
        let title = Self.fold(wantedTitle), artist = Self.fold(wantedArtist)
        let sameTitle = albums.filter { Self.fold($0.title) == title }
        return sameTitle.first(where: { Self.fold($0.artist) == artist }) ?? sameTitle.first
    }
}
