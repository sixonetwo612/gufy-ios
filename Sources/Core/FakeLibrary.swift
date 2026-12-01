import Foundation

// A made-up library for the screenshot tests (launch argument -FakePlex).
// All names are invented; nothing here comes from a real server.
enum FakeLibrary {
    static let server = PlexServer(name: "Demo server", uri: "https://demo.invalid",
                                   machine: "demo", remote: false, token: "")

    private static let albums: [(artist: String, title: String, year: Int, songs: Int)] = [
        ("Aurora Vale", "Night Orchard", 2019, 8),
        ("Aurora Vale", "Glass Coast", 2022, 6),
        ("The Paper Lanterns", "Slow Signals", 2016, 7),
        ("Mika Sorensen", "Northbound", 2021, 5),
        ("Mika Sorensen", "Winter Arcade", 2023, 6),
        ("Dune Static", "Low Tide Radio", 2020, 7),
        ("Celeste Ortiz", "Café Nocturne", 2018, 5),
        ("Harbor Lights", "Paper Moons", 2024, 6),
    ]

    private static let words = [
        "Midnight Bloom", "Static Hearts", "Golden Hour", "Afterglow", "Silver Lines",
        "Open Water", "Neon Rain", "Quiet Engines", "Lantern Song", "Far Shore",
        "Echo Park", "Satellite", "Slow Motion", "Paper Planes", "Undertow",
        "First Light", "Wild Honey", "Night Drive", "Blue Hour", "Wavelength",
    ]

    static func make() -> MusicLibrary {
        var tracks: [Track] = []
        var number = 1000
        for (a, album) in albums.enumerated() {
            for n in 1...album.songs {
                number += 1
                let title = words[(a * 3 + n) % words.count]
                tracks.append(Track(
                    key: "\(number)",
                    title: title,
                    artist: album.artist,
                    trackArtist: n == 3 ? "\(album.artist) & Guest" : "",
                    album: album.title,
                    albumKey: "album-\(a)",
                    number: n,
                    disc: 1,
                    durationMs: 150_000 + ((a * 7 + n * 13) % 20) * 6_000,
                    part: "/library/parts/\(number)/file.flac",
                    container: "flac",
                    codec: "flac",
                    year: album.year,
                    addedAt: 1_700_000_000 + a * 864_000 + n,
                    genre: "Indie"
                ))
            }
        }
        let drive = Playlist(key: "p1", title: "Late Night Drive",
                             tracks: stride(from: 0, to: tracks.count, by: 4).map { tracks[$0] })
        let run = Playlist(key: "p2", title: "Morning Run",
                           tracks: stride(from: 1, to: tracks.count, by: 5).map { tracks[$0] })
        return MusicLibrary(tracks: tracks, playlists: [drive, run], fetchedAt: Date())
    }
}
