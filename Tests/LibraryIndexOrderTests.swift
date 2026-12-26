import XCTest
@testable import GufyPlayer

// The faster LibraryIndex must give exactly what the first version gave. `Old` is that version, kept word for word.
final class LibraryIndexOrderTests: XCTestCase {
    private enum Old {
        static func fold(_ text: String) -> String {
            return text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        }

        static func albums(_ grouped: [Album]) -> [Album] {
            grouped.sorted { a, b in
                let (x, y) = (fold(a.title), fold(b.title))
                if x != y { return x < y }
                return fold(a.artist) < fold(b.artist)
            }
        }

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

        static func search(_ query: String, tracks: [Track], albums: [Album], artists: [Artist]) -> SearchResults {
            let needle = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
            func has(_ text: String) -> Bool { fold(text).contains(needle) }
            var results = SearchResults()
            results.artists = artists.filter { has($0.name) }
            results.albums = albums.filter { has($0.title) || has($0.artist) }
            results.tracks = Array(tracks.filter {
                has($0.title) || has($0.artist) || has($0.trackArtist) || has($0.album)
            }.prefix(100))
            return results
        }
    }

    private func check(_ library: MusicLibrary, file: StaticString = #filePath, line: UInt = #line) {
        let index = LibraryIndex(library: library)
        let grouped = Old.groupAlbums(library.tracks)
        let albums = Old.albums(grouped), artists = Old.groupArtists(grouped)
        // Bool compares: a failed XCTAssertEqual would print the whole library.
        XCTAssertTrue(index.albums == albums, "albums", file: file, line: line)
        XCTAssertTrue(index.artists == artists, "artists", file: file, line: line)
        XCTAssertTrue(index.recentlyAdded == Array(grouped.sorted { $0.addedAt > $1.addedAt }.prefix(20)),
                      "recently added", file: file, line: line)
        for query in ["midnight", "CAFÉ", "cafe", "ø", "a b", "zz-none"] {
            let new = index.search(query)
            let old = Old.search(query, tracks: library.tracks, albums: albums, artists: artists)
            XCTAssertTrue(new.artists == old.artists && new.albums == old.albums && new.tracks == old.tracks,
                          "search \(query)", file: file, line: line)
        }
    }

    func testSameOrderAndSearchOnTheSpeedLibrary() {
        check(SpeedLibrary.make(albums: 1500))
    }

    // Few different names, numbers, discs and years, so nearly everything ties.
    func testSameOrderWhenNearlyEverythingTies() {
        let names = ["Café", "cafe", "CAFE", "Cafe\u{301}", "Zoë", "zoe", "Straße", "strasse", "İstanbul", "", "日本", "Ød", "a_b", "A-B"]
        var random = SpeedRandom(seed: 7)
        func pick() -> String { names[random.below(names.count)] }
        let tracks = (0..<3000).map { n -> Track in
            let artist = pick(), album = pick(), title = pick()
            return Track(key: "\(n)", title: title, artist: artist, album: album,
                         albumKey: random.below(3) == 0 ? "" : "k\(random.below(300))",
                         number: random.below(4) == 0 ? nil : random.below(5),
                         disc: random.below(3) == 0 ? nil : random.below(3), durationMs: 1000,
                         year: random.below(3) == 0 ? nil : 2000 + random.below(3), addedAt: random.below(5))
        }
        check(MusicLibrary(tracks: tracks, playlists: [], fetchedAt: Date(timeIntervalSince1970: 0)))
    }

    func testFoldIsTheSameForEveryPlainCharacter() {
        for code in UInt8(0)..<128 {
            let text = "a" + String(UnicodeScalar(code)) + "B"
            XCTAssertEqual(LibraryIndex.fold(text), Old.fold(text), "character \(code)")
        }
    }

    func testSongsByKey() {
        func song(_ key: String, _ title: String) -> Track {
            Track(key: key, title: title, artist: "A", album: "B", albumKey: "c", number: 1, disc: 1, durationMs: 1, year: nil, addedAt: 0)
        }
        let index = LibraryIndex(library: MusicLibrary(tracks: [song("1", "one"), song("2", "two"), song("1", "again")],
                                                       playlists: [], fetchedAt: Date()))
        XCTAssertEqual(index.tracks(keys: ["2", "missing", "1", "2"]).map { $0.title }, ["two", "one", "two"])
        XCTAssertNil(index.track(key: "missing"))
    }

    func testOtherPlaylistsKeepTheSongs() {
        let index = LibraryIndex(library: SpeedLibrary.make(albums: 5))
        for album in index.albums { XCTAssertEqual(index.album(id: album.id), album) }
        XCTAssertNil(index.album(id: "no such album"))
        let list = Playlist(key: "new", title: "New", tracks: [], itemIDs: [])
        let other = index.with(playlists: [list])
        XCTAssertEqual(other.playlists, [list])
        XCTAssertEqual(other.songsID, index.songsID)
        XCTAssertEqual(other.library.fetchedAt, index.library.fetchedAt)
        XCTAssertTrue(other.tracks == index.tracks && other.albums == index.albums && other.artists == index.artists)
        XCTAssertNotEqual(LibraryIndex(library: index.library).songsID, index.songsID)
    }
}
