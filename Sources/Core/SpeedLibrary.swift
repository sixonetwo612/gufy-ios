import Foundation

// A very large made-up library for the speed measurements (launch argument -SpeedRun).
// Built only from a fixed seed, so every run gets exactly the same songs. All names are invented.

// A small random number maker with a fixed seed (SplitMix64).
struct SpeedRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    // A number from 0 up to (not including) `limit`.
    mutating func below(_ limit: Int) -> Int { Int(next() % UInt64(limit)) }
}

enum SpeedLibrary {
    static let coverCount = 400
    static let songsPerAlbum = 10

    private static let words = [
        "Midnight", "static", "Golden", "Afterglow", "silver", "Open", "Neon", "quiet", "Lantern", "Far",
        "Echo", "satellite", "Slow", "Paper", "Undertow", "First", "wild", "Night", "Blue", "Wave",
        "Harbor", "ember", "Glass", "Northern", "velvet", "Signal", "Orchard", "Coast", "Honey", "Drive",
    ]
    private static let accented = [
        "Café", "Über", "Niño", "Søren", "élan", "Mañana", "Zoë", "Ångström", "piñata", "Øresund", "Résumé", "Jürgen",
    ]
    private static let genres = [
        "Indie", "Pop", "Rock", "Hip-Hop", "Electronic", "Jazz", "Classical", "Folk", "Soul", "R&B",
        "Metal", "Punk", "Ambient", "House", "Techno", "Country", "Blues", "Reggae", "Latin", "Soundtrack",
    ]
    private static let formats = [("flac", "flac"), ("flac", "flac"), ("mp3", "mp3"), ("m4a", "aac"), ("m4a", "alac")]

    // Two words; about one name in seven has an accented one.
    private static func name(_ random: inout SpeedRandom) -> String {
        var first = words[random.below(words.count)]
        let second = words[random.below(words.count)]
        if random.below(100) < 15 { first = accented[random.below(accented.count)] }
        return "\(first) \(second)"
    }

    static func make(albums: Int = 5000) -> MusicLibrary {
        var random = SpeedRandom(seed: 20_261_225)
        let artistCount = max(1, albums / 4)
        var artists: [String] = []
        var taken = Set<String>()
        while artists.count < artistCount {
            var artist = name(&random)
            if taken.contains(artist) { artist += " \(artists.count)" }
            taken.insert(artist)
            artists.append(artist)
        }

        var tracks: [Track] = []
        tracks.reserveCapacity(albums * songsPerAlbum)
        for album in 0..<albums {
            let artist = artists[album % artistCount]
            let title = name(&random)
            let year = 1960 + random.below(66)
            let genre = genres[random.below(genres.count)]
            let format = formats[random.below(formats.count)]
            let lossless = format.1 == "flac" || format.1 == "alac"
            let added = 1_500_000_000 + random.below(250_000_000)
            for number in 1...songsPerAlbum {
                let key = 200_000 + album * songsPerAlbum + number
                let song = name(&random)
                let guest = random.below(100) < 8 ? "\(artist) & \(artists[random.below(artistCount)])" : ""
                tracks.append(Track(
                    key: "\(key)",
                    title: song,
                    artist: artist,
                    trackArtist: guest,
                    album: title,
                    albumKey: "speed-album-\(album)",
                    number: number,
                    disc: 1,
                    durationMs: 100_000 + random.below(240_000),
                    part: "/library/parts/\(key)/file.\(format.0)",
                    container: format.0,
                    codec: format.1,
                    bitrate: lossless ? 700 + random.below(1_600) : 128 + random.below(193),
                    bitDepth: lossless ? (random.below(4) == 0 ? 24 : 16) : 16,
                    samplingRate: random.below(5) == 0 ? 48_000 : 44_100,
                    thumb: "/speed/cover/\(album % coverCount)",
                    year: year,
                    addedAt: added + number,
                    genre: genre,
                    viewCount: random.below(40),
                    userRating: random.below(5) == 0 ? Double(2 * (1 + random.below(5))) : nil,
                    file: "/music/\(artist)/\(title)/\(number) \(song).\(format.0)"
                ))
            }
        }
        // Plex's order has nothing to do with A to Z.
        tracks.shuffle(using: &random)

        var playlists: [Playlist] = []
        for n in 0..<20 where !tracks.isEmpty {
            let songs = (0..<50).map { _ in tracks[random.below(tracks.count)] }
            playlists.append(Playlist(key: "speed-p\(n)", title: "\(name(&random)) mix \(n + 1)", tracks: songs,
                                      itemIDs: songs.indices.map { "s\(n)-\($0)" }))
        }
        return MusicLibrary(tracks: tracks, playlists: playlists, fetchedAt: Date(timeIntervalSince1970: 1_750_000_000))
    }
}
