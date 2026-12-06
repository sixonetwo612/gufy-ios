import Foundation

// How the Albums page is ordered. The raw text is what gets saved.
enum AlbumSort: String, CaseIterable, Codable {
    case title, artist, year, recentlyAdded, mostPlayed

    var label: String {
        switch self {
        case .title: return "Title"
        case .artist: return "Artist"
        case .year: return "Year"
        case .recentlyAdded: return "Recently added"
        case .mostPlayed: return "Most played"
        }
    }
}

// How the Artists page is ordered.
enum ArtistSort: String, CaseIterable, Codable {
    case name, mostPlayed, recentlyAdded

    var label: String {
        switch self {
        case .name: return "Name"
        case .mostPlayed: return "Most played"
        case .recentlyAdded: return "Recently added"
        }
    }
}

// The saved choices live under these keys.
enum LibrarySortKeys {
    static let albumSort = "library.albumSort"
    static let albumGenre = "library.albumGenre"
    static let albumDecade = "library.albumDecade"
    static let albumDownloaded = "library.albumDownloaded"
    static let artistSort = "library.artistSort"
}

// The album filters. All that are on must match (AND).
struct AlbumFilter: Equatable {
    var genre: String? = nil          // nil = any genre
    var decade: Int? = nil            // 1990 = the 1990s; nil = any
    var downloadedOnly = false

    var isActive: Bool { genre != nil || decade != nil || downloadedOnly }

    // Short text for the "Filtered: ..." label.
    var summary: String {
        var parts: [String] = []
        if let genre = genre { parts.append(genre) }
        if let decade = decade { parts.append(LibrarySort.decadeLabel(decade)) }
        if downloadedOnly { parts.append("Downloaded") }
        return parts.joined(separator: " · ")
    }
}

// Pure sorting and filtering of albums and artists (no screens in here).
enum LibrarySort {
    // 1994 -> 1990.
    static func decade(of year: Int) -> Int { return (year / 10) * 10 }

    static func decadeLabel(_ decade: Int) -> String { return "\(decade)s" }

    // The genres in these albums, A to Z, without blanks.
    static func genres(in albums: [Album]) -> [String] {
        var seen = Set<String>()
        for album in albums {
            for track in album.tracks where !track.genre.isEmpty { seen.insert(track.genre) }
        }
        return seen.sorted { natural($0, $1) == .orderedAscending }
    }

    // The decades that have an album, oldest first.
    static func decades(in albums: [Album]) -> [Int] {
        var seen = Set<Int>()
        for album in albums { if let year = album.year { seen.insert(decade(of: year)) } }
        return seen.sorted()
    }

    static func filter(_ albums: [Album], by filter: AlbumFilter, downloaded: Set<String> = []) -> [Album] {
        guard filter.isActive else { return albums }
        return albums.filter { album in
            if let genre = filter.genre, !album.tracks.contains(where: { $0.genre == genre }) { return false }
            if let decade = filter.decade {
                guard let year = album.year, LibrarySort.decade(of: year) == decade else { return false }
            }
            if filter.downloadedOnly && !downloaded.contains(album.id) { return false }
            return true
        }
    }

    static func sort(_ albums: [Album], by sort: AlbumSort) -> [Album] {
        let rows = albums.enumerated().map { (index: $0.offset, album: $0.element, plays: plays($0.element)) }
        let sorted = rows.sorted { a, b in
            let byTitle = { natural(a.album.title, b.album.title) }
            let byArtist = { natural(a.album.artist, b.album.artist) }
            var result = ComparisonResult.orderedSame
            switch sort {
            case .title:
                result = byTitle()
                if result == .orderedSame { result = byArtist() }
            case .artist:
                result = byArtist()
                if result == .orderedSame { result = byTitle() }
            case .year:
                // Newest first; albums without a year go last.
                let (ya, yb) = (a.album.year ?? Int.min, b.album.year ?? Int.min)
                result = ya == yb ? .orderedSame : (ya > yb ? .orderedAscending : .orderedDescending)
                if result == .orderedSame { result = byTitle() }
            case .recentlyAdded:
                let (x, y) = (a.album.addedAt, b.album.addedAt)
                result = x == y ? .orderedSame : (x > y ? .orderedAscending : .orderedDescending)
                if result == .orderedSame { result = byTitle() }
            case .mostPlayed:
                result = a.plays == b.plays ? .orderedSame : (a.plays > b.plays ? .orderedAscending : .orderedDescending)
                if result == .orderedSame { result = byTitle() }
            }
            if result == .orderedSame { return a.index < b.index }
            return result == .orderedAscending
        }
        return sorted.map { $0.album }
    }

    static func sort(_ artists: [Artist], by sort: ArtistSort) -> [Artist] {
        let rows = artists.enumerated().map { (index: $0.offset, artist: $0.element, plays: plays($0.element), added: added($0.element)) }
        let sorted = rows.sorted { a, b in
            var result = ComparisonResult.orderedSame
            switch sort {
            case .name: break
            case .mostPlayed:
                result = a.plays == b.plays ? .orderedSame : (a.plays > b.plays ? .orderedAscending : .orderedDescending)
            case .recentlyAdded:
                result = a.added == b.added ? .orderedSame : (a.added > b.added ? .orderedAscending : .orderedDescending)
            }
            if result == .orderedSame { result = natural(a.artist.name, b.artist.name) }
            if result == .orderedSame { return a.index < b.index }
            return result == .orderedAscending
        }
        return sorted.map { $0.artist }
    }

    // Plays added up over all songs (a song with no count adds 0).
    static func plays(_ album: Album) -> Int { return album.tracks.reduce(0) { $0 + ($1.viewCount ?? 0) } }
    static func plays(_ artist: Artist) -> Int { return artist.albums.reduce(0) { $0 + plays($1) } }
    static func added(_ artist: Artist) -> Int { return artist.albums.map { $0.addedAt }.max() ?? 0 }

    // Ignores case and accents; numbers count by value ("2" before "10").
    private static func natural(_ a: String, _ b: String) -> ComparisonResult {
        return a.localizedStandardCompare(b)
    }
}
