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
// Plain values only, so it can be built on any thread and handed to the main one.
struct LibraryIndex: Sendable {
    private(set) var library: MusicLibrary
    let albums: [Album]           // A to Z by title
    let artists: [Artist]         // A to Z by name
    let recentlyAdded: [Album]    // newest first, at most 20
    // Changes whenever any song's play count changes (made once here, so a screen can compare it cheaply).
    let playsStamp: Int
    // New for every build, kept by `with(playlists:)`: the same id means the same songs, albums and artists.
    // Screens use it to remember what they worked out from them.
    let songsID = UUID()
    private let place: [String: Int]    // Track.key -> its place in `tracks` (the first one when a key repeats)
    private let albumPlace: [String: Int]   // Album.id -> its place in `albums`

    var tracks: [Track] { library.tracks }
    var playlists: [Playlist] { library.playlists }

    init(library: MusicLibrary) {
        self.library = library
        var hasher = Hasher()
        for track in library.tracks { hasher.combine(track.viewCount ?? 0) }
        playsStamp = hasher.finalize()
        var place: [String: Int] = [:]
        place.reserveCapacity(library.tracks.count)
        for (i, track) in library.tracks.enumerated() where place[track.key] == nil { place[track.key] = i }
        self.place = place
        let grouped = LibraryIndex.groupAlbums(library.tracks)
        // Every name is folded once, before the sort: folding is the slow part.
        albums = grouped
            .map { (title: LibraryIndex.fold($0.title), artist: LibraryIndex.fold($0.artist), album: $0) }
            .sorted { a, b in a.title != b.title ? a.title < b.title : a.artist < b.artist }
            .map { $0.album }
        albumPlace = Dictionary(albums.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        artists = LibraryIndex.groupArtists(grouped)
        recentlyAdded = Array(grouped.sorted { $0.addedAt > $1.addedAt }.prefix(20))
    }

    // The same songs with other playlists. Nothing is sorted again, so it is instant.
    func with(playlists: [Playlist]) -> LibraryIndex {
        var copy = self
        copy.library.playlists = playlists
        return copy
    }

    // One song by its key.
    func track(key: String) -> Track? { place[key].map { library.tracks[$0] } }

    // One album by its id. (Asked once per album cell on screen, so it must not search the list.)
    func album(id: String) -> Album? { albumPlace[id].map { albums[$0] } }

    // The songs with these keys, in this order; keys that are not in the library are left out.
    func tracks(keys: [String]) -> [Track] { keys.compactMap { track(key: $0) } }

    // Lower-case without accents, so "Beyoncé" sorts and matches like "beyonce".
    static func fold(_ text: String) -> String {
        // Plain English letters need no accent work: the same answer, many times faster.
        if text.utf8.allSatisfy({ $0 < 0x80 }) { return text.lowercased() }
        var folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        folded.makeContiguousUTF8()
        return folded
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
            let songs = inAlbumOrder(groups[key] ?? [])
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

    // Disc, then track number, then title. Titles are only needed (and folded) when two songs share a number.
    private static func inAlbumOrder(_ songs: [Track]) -> [Track] {
        struct Slot: Hashable { let disc: Int; let number: Int }
        let slots = songs.map { Slot(disc: $0.disc ?? 1, number: $0.number ?? Int.max) }
        let titles = Set(slots).count == slots.count ? nil : songs.map { fold($0.title) }
        return songs.indices.sorted { a, b in
            if slots[a].disc != slots[b].disc { return slots[a].disc < slots[b].disc }
            if slots[a].number != slots[b].number { return slots[a].number < slots[b].number }
            guard let titles else { return false }
            return titles[a] < titles[b]
        }.map { songs[$0] }
    }

    // Groups albums by artist name (ignoring case and accents).
    static func groupArtists(_ albums: [Album]) -> [Artist] {
        var order: [String] = []
        var names: [String: String] = [:]
        var groups: [String: [(title: String, album: Album)]] = [:]
        for album in albums {
            let key = fold(album.artist)
            if groups[key] == nil {
                order.append(key)
                names[key] = album.artist
                groups[key] = []
            }
            groups[key]?.append((title: fold(album.title), album: album))
        }
        // `key` is the folded name, so the artists sort by it directly.
        return order.sorted().map { key -> Artist in
            let list = (groups[key] ?? []).sorted { a, b in
                let (ya, yb) = (a.album.year ?? Int.max, b.album.year ?? Int.max)
                return ya != yb ? ya < yb : a.title < b.title
            }
            return Artist(name: names[key] ?? key, albums: list.map { $0.album })
        }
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
