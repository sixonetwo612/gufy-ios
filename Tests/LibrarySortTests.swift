import XCTest
@testable import GufyPlayer

final class LibrarySortTests: XCTestCase {
    private func track(_ key: String, album: String, artist: String, year: Int?, added: Int, plays: Int?, genre: String) -> Track {
        return Track(key: key, title: "t\(key)", artist: artist, album: album, albumKey: "k-\(album)",
                     year: year, addedAt: added, genre: genre, viewCount: plays)
    }

    // Five albums: id is "k-<title>".
    private func library() -> [Album] {
        let tracks = [
            track("1", album: "beta", artist: "The Xs", year: 1999, added: 100, plays: 5, genre: "Rock"),
            track("2", album: "beta", artist: "The Xs", year: 1999, added: 300, plays: 5, genre: "Rock"),
            track("3", album: "Alpha", artist: "Zed", year: 2000, added: 200, plays: 1, genre: "Pop"),
            track("4", album: "Émile", artist: "abe", year: 1994, added: 50, plays: nil, genre: "Rock"),
            track("5", album: "Track 10", artist: "Mo", year: nil, added: 400, plays: 20, genre: ""),
            track("6", album: "Track 2", artist: "Mo", year: 1991, added: 200, plays: 0, genre: "Pop"),
        ]
        return LibraryIndex.groupAlbums(tracks)
    }

    private func titles(_ albums: [Album]) -> [String] { albums.map { $0.title } }

    func testAlbumSorts() {
        let a = library()
        XCTAssertEqual(titles(LibrarySort.sort(a, by: .title)), ["Alpha", "beta", "Émile", "Track 2", "Track 10"])
        XCTAssertEqual(titles(LibrarySort.sort(a, by: .artist)), ["Émile", "Track 2", "Track 10", "beta", "Alpha"])
        XCTAssertEqual(titles(LibrarySort.sort(a, by: .year)), ["Alpha", "beta", "Émile", "Track 2", "Track 10"])
        XCTAssertEqual(titles(LibrarySort.sort(a, by: .recentlyAdded)), ["Track 10", "beta", "Alpha", "Track 2", "Émile"])
        XCTAssertEqual(titles(LibrarySort.sort(a, by: .mostPlayed)), ["Track 10", "beta", "Alpha", "Émile", "Track 2"])
    }

    func testFilters() {
        let a = LibrarySort.sort(library(), by: .title)
        var f = AlbumFilter()
        XCTAssertEqual(titles(LibrarySort.filter(a, by: f)), titles(a))
        f.genre = "Rock"
        XCTAssertEqual(titles(LibrarySort.filter(a, by: f)), ["beta", "Émile"])
        f = AlbumFilter(decade: 1990)
        XCTAssertEqual(titles(LibrarySort.filter(a, by: f)), ["beta", "Émile", "Track 2"])
        f = AlbumFilter(decade: 2000)
        XCTAssertEqual(titles(LibrarySort.filter(a, by: f)), ["Alpha"])
        f = AlbumFilter(downloadedOnly: true)
        XCTAssertEqual(titles(LibrarySort.filter(a, by: f, downloaded: ["k-Alpha", "k-Track 10"])), ["Alpha", "Track 10"])
        f = AlbumFilter(genre: "Pop", decade: 1990, downloadedOnly: true)
        XCTAssertEqual(titles(LibrarySort.filter(a, by: f, downloaded: ["k-Alpha", "k-Track 2"])), ["Track 2"])
        XCTAssertEqual(f.summary, "Pop · 1990s · Downloaded")
    }

    func testGenresAndDecades() {
        XCTAssertEqual(LibrarySort.genres(in: library()), ["Pop", "Rock"])
        XCTAssertEqual(LibrarySort.decades(in: library()), [1990, 2000])
        XCTAssertEqual(LibrarySort.decade(of: 1999), 1990)
        XCTAssertEqual(LibrarySort.decade(of: 2000), 2000)
    }

    func testArtistSorts() {
        let artists = LibraryIndex.groupArtists(library())
        let names = { (list: [Artist]) in list.map { $0.name } }
        XCTAssertEqual(names(LibrarySort.sort(artists, by: .name)), ["abe", "Mo", "The Xs", "Zed"])
        XCTAssertEqual(names(LibrarySort.sort(artists, by: .mostPlayed)), ["Mo", "The Xs", "Zed", "abe"])
        XCTAssertEqual(names(LibrarySort.sort(artists, by: .recentlyAdded)), ["Mo", "The Xs", "Zed", "abe"])
    }

    func testTiesKeepTitleOrder() {
        let tracks = [
            track("1", album: "B", artist: "x", year: 2000, added: 1, plays: 1, genre: ""),
            track("2", album: "a", artist: "x", year: 2000, added: 1, plays: 1, genre: ""),
        ]
        let albums = LibraryIndex.groupAlbums(tracks)
        for sort in AlbumSort.allCases {
            XCTAssertEqual(titles(LibrarySort.sort(albums, by: sort)), ["a", "B"], "\(sort)")
        }
    }

    func testPerformance() {
        var tracks: [Track] = []
        for i in 0..<20_000 {
            let album = i / 10
            tracks.append(Track(key: "\(i)", title: "Song \(i)", artist: "Artist \(album % 300)",
                                album: "Album \((album * 7919) % 2000)", albumKey: "a\(album)",
                                year: 1960 + album % 65, addedAt: (album * 31) % 5000,
                                genre: "G\(album % 12)", viewCount: i % 17))
        }
        let albums = LibraryIndex.groupAlbums(tracks)
        XCTAssertEqual(albums.count, 2000)
        let start = Date()
        for sort in AlbumSort.allCases {
            let filtered = LibrarySort.filter(albums, by: AlbumFilter(genre: "G3", decade: nil, downloadedOnly: false))
            _ = LibrarySort.sort(filtered, by: sort)
        }
        _ = LibrarySort.sort(albums, by: .title)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
    }
}

// The play-count stamp the Albums and Artists pages use to re-sort "Most played".
final class PlaysStampTests: XCTestCase {
    private func index(plays: [Int?]) -> LibraryIndex {
        let tracks = plays.enumerated().map { i, p in
            Track(key: "\(i)", title: "t\(i)", artist: "a", album: "b", albumKey: "k", viewCount: p)
        }
        return LibraryIndex(library: MusicLibrary(tracks: tracks, playlists: [], fetchedAt: Date(timeIntervalSince1970: 0)))
    }

    func testStampChangesWhenOnlyAPlayCountChanges() {
        XCTAssertEqual(index(plays: [1, 2, 3]).playsStamp, index(plays: [1, 2, 3]).playsStamp)
        XCTAssertNotEqual(index(plays: [1, 2, 3]).playsStamp, index(plays: [1, 2, 4]).playsStamp)
        XCTAssertNotEqual(index(plays: [1, nil, 3]).playsStamp, index(plays: [1, 5, 3]).playsStamp)
    }
}
