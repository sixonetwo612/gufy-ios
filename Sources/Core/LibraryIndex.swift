import Foundation

// Songs grouped into one album.
struct Album: Identifiable, Hashable {
    let id: String
    let title: String
    let artist: String
    let year: Int?
    let thumb: String?
    let addedAt: Int          // newest song's addedAt
    let tracks: [Track]       // in disc, then track-number order

    var durationMs: Int { tracks.reduce(0) { $0 + ($1.durationMs ?? 0) } }
}

// Albums grouped by their artist.
struct Artist: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let albums: [Album]       // oldest first
    var thumb: String? { albums.first(where: { $0.thumb != nil })?.thumb }
    var tracks: [Track] { albums.flatMap { $0.tracks } }
}

// What a search found.
struct SearchResults {
    var artists: [Artist] = []
    var albums: [Album] = []
    var tracks: [Track] = []
    var isEmpty: Bool { artists.isEmpty && albums.isEmpty && tracks.isEmpty }
}

// The library ready for the screens: albums, artists, recently added and search.
struct LibraryIndex {
    let library: MusicLibrary
    let albums: [Album]           // A to Z by title
    let artists: [Artist]         // A to Z by name
    let recentlyAdded: [Album]    // newest first, at most 20
    // Changes whenever any song's play count changes (made once here, so a screen can compare it cheaply).
    let playsStamp: Int

    var tracks: [Track] { library.tracks }
    var playlists: [Playlist] { library.playlists }

    init(library: MusicLibrary) {
        self.library = library
        var hasher = Hasher()
        for track in library.tracks { hasher.combine(track.viewCount ?? 0) }
        playsStamp = hasher.finalize()
        let grouped = LibraryIndex.groupAlbums(library.tracks)
        albums = grouped.sorted { a, b in
            let (x, y) = (LibraryIndex.fold(a.title), LibraryIndex.fold(b.title))
            if x != y { return x < y }
            return LibraryIndex.fold(a.artist) < LibraryIndex.fold(b.artist)
        }
        artists = LibraryIndex.groupArtists(grouped)
        recentlyAdded = Array(grouped.sorted { $0.addedAt > $1.addedAt }.prefix(20))
    }

    // Lower-case without accents, so "Beyoncé" sorts and matches like "beyonce".
    static func fold(_ text: String) -> String {
        return text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    // Groups songs by album (Plex's album key, else artist + title), keeping first-seen order.
    static func groupAlbums(_ tracks: [Track]) -> [Album] {
        var order: [String] = []
        var groups: [String: [Track]] = [:]
        for track in tracks {
            let key = track.albumKey.isEmpty ? "\(track.artist)|\(track.album)" : track.albumKey
            if groups[key] == nil {
                order.append(key)
                groups[key] = []
            }
            groups[key]?.append(track)
        }
        return order.map { key in
            let songs = (groups[key] ?? []).sorted { a, b in
                let (da, db) = (a.disc ?? 1, b.disc ?? 1)
                if da != db { return da < db }
                let (na, nb) = (a.number ?? Int.max, b.number ?? Int.max)
                if na != nb { return na < nb }
                return fold(a.title) < fold(b.title)
            }
            let first = songs[0]
            return Album(
                id: key,
                title: first.album.isEmpty ? "Unknown album" : first.album,
                artist: first.artist.isEmpty ? "Unknown artist" : first.artist,
                year: songs.compactMap { $0.year }.first,
                thumb: songs.compactMap { $0.thumb }.first,
                addedAt: songs.map { $0.addedAt }.max() ?? 0,
                tracks: songs
            )
        }
    }

    // Groups albums by artist name (ignoring case and accents).
    static func groupArtists(_ albums: [Album]) -> [Artist] {
        var order: [String] = []
        var names: [String: String] = [:]
        var groups: [String: [Album]] = [:]
        for album in albums {
            let key = fold(album.artist)
            if groups[key] == nil {
                order.append(key)
                names[key] = album.artist
                groups[key] = []
            }
            groups[key]?.append(album)
        }
        let artists = order.map { key -> Artist in
            let list = (groups[key] ?? []).sorted { a, b in
                let (ya, yb) = (a.year ?? Int.max, b.year ?? Int.max)
                if ya != yb { return ya < yb }
                return fold(a.title) < fold(b.title)
            }
            return Artist(name: names[key] ?? key, albums: list)
        }
        return artists.sorted { fold($0.name) < fold($1.name) }
    }

    // Finds artists, albums and songs whose names hold the query (ignoring case and accents).
    func search(_ query: String) -> SearchResults {
        let needle = LibraryIndex.fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        if needle.isEmpty { return SearchResults() }
        func has(_ text: String) -> Bool { LibraryIndex.fold(text).contains(needle) }

        var results = SearchResults()
        results.artists = artists.filter { has($0.name) }
        results.albums = albums.filter { has($0.title) || has($0.artist) }
        results.tracks = Array(tracks.filter {
            has($0.title) || has($0.artist) || has($0.trackArtist) || has($0.album)
        }.prefix(100))
        return results
    }
}

// Small text helpers shared by the screens.
enum Format {
    // 183500 ms -> "3:03"; an hour or more -> "1:02:05"; nil -> "".
    static func duration(ms: Int?) -> String {
        guard let ms = ms, ms >= 0 else { return "" }
        let total = ms / 1000
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        let ss = seconds < 10 ? "0\(seconds)" : "\(seconds)"
        if hours > 0 {
            let mm = minutes < 10 ? "0\(minutes)" : "\(minutes)"
            return "\(hours):\(mm):\(ss)"
        }
        return "\(minutes):\(ss)"
    }

    // FNV-1a 64-bit hash, used for cache file names (stable across launches).
    static func fnv1a64(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return hash
    }

    // The same hash as 16 hex digits.
    static func fnv1a64Hex(_ text: String) -> String {
        let hex = String(fnv1a64(text), radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }
}
