import Foundation

// A made-up library for the screenshot tests (launch argument -FakePlex).
// All names are invented; nothing here comes from a real server.
enum FakeLibrary {
    static let server = PlexServer(name: "Demo server", uri: "https://demo.invalid",
                                   machine: "demo", remote: false, token: "")

    static let albums: [(artist: String, title: String, year: Int, songs: Int)] = [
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

    // Keys of the extra songs nobody has played (the made-up history skips them).
    static let unplayedPrefix = "new-"

    // `quietEdges` (-FakeQuietEdges) gives every song's audio 1 s of silence at the start and 1.5 s at the end.
    // `shortSongs` (-FakeShortSongs, for UI tests) makes every album song 30 to 34 seconds long,
    // so a test can watch a song end without moving the progress bar.
    // `unplayed` (-FakeUnplayed, for the Discover screenshots) adds 24 songs with no plays.
    static func make(shortSongs: Bool = false, quietEdges: Bool = false, unplayed: Bool = false) -> MusicLibrary {
        FakeTone.quietEdges = quietEdges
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
                    durationMs: shortSongs ? 30_000 + ((a * 7 + n * 13) % 5) * 1_000
                                           : 150_000 + ((a * 7 + n * 13) % 20) * 6_000,
                    part: "/library/parts/\(number)/file.flac",
                    container: "flac",
                    codec: "flac",
                    year: album.year,
                    addedAt: 1_700_000_000 + a * 864_000 + n,
                    genre: "Indie",
                    viewCount: (a * 5 + n * 3) % 9 == 0 ? nil : (a * 5 + n * 3) % 9 * 4,
                    userRating: (a + n) % 4 == 0 ? 10 : nil
                ))
            }
        }
        if unplayed {
            for n in 0..<24 {
                let artist = n < 12 ? albums[n % albums.count].artist : "Newcomer \(n % 6 + 1)"
                tracks.append(Track(key: "\(unplayedPrefix)\(n)", title: "Fresh Find \(n + 1)", artist: artist,
                                    album: "Unheard", albumKey: "album-unheard-\(artist)", number: n + 1,
                                    durationMs: 180_000, part: "/library/parts/new-\(n)/file.flac",
                                    container: "flac", codec: "flac", year: 2025, addedAt: 1_600_000_000 + n))
            }
        }
        let driveSongs = stride(from: 0, to: tracks.count, by: 4).map { tracks[$0] }
        let drive = Playlist(key: "p1", title: "Late Night Drive", tracks: driveSongs,
                             itemIDs: driveSongs.indices.map { "f1-\($0)" })
        let runSongs = stride(from: 1, to: tracks.count, by: 5).map { tracks[$0] }
        let run = Playlist(key: "p2", title: "Morning Run", tracks: runSongs,
                           itemIDs: runSongs.indices.map { "f2-\($0)" })
        return MusicLibrary(tracks: tracks, playlists: [drive, run], fetchedAt: Date())
    }
}

extension FakeLibrary {
    // A large made-up library for the speed tests: `count` songs, ten to an album.
    static func big(count: Int) -> MusicLibrary {
        var tracks: [Track] = []
        tracks.reserveCapacity(count)
        for n in 0..<count {
            let album = n / 10
            let artist = album / 4
            tracks.append(Track(
                key: "\(100_000 + n)",
                title: "Song \(n) \(words[n % words.count])",
                artist: "Artist \(artist)",
                album: "Album \(album)",
                albumKey: "big-album-\(album)",
                number: n % 10 + 1,
                disc: 1,
                durationMs: 120_000 + (n % 90) * 1_000,
                part: "/library/parts/\(100_000 + n)/file.flac",
                container: "flac",
                year: 1990 + album % 35,
                addedAt: 1_600_000_000 + album * 100 + n % 10,
                genre: "Test"
            ))
        }
        return MusicLibrary(tracks: tracks, playlists: [], fetchedAt: Date())
    }
}

// A short tone file for each fake song, so the app can play in -FakePlex mode with no
// network. The pitch depends on the song, so skipping is audible on a real device.
enum FakeTone {
    // Set by FakeLibrary.make (-FakeQuietEdges).
    nonisolated(unsafe) static var quietEdges = false
    // For tests: songs in 44.1 kHz stereo like real ones (the stem mixer runs on nothing smaller).
    nonisolated(unsafe) static var fullQuality = false
    // The file for `track` inside `folder`, written the first time it is asked for.
    static func file(for track: Track, in folder: URL) -> URL? {
        let manager = FileManager.default
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        // As long as the song says it is, but at a low sample rate to keep the file small.
        let seconds = max(5.0, Double(track.durationMs ?? 30_000) / 1000.0)
        // The length is part of the name: the same song is 3 minutes in one run and 30 s in a -FakeShortSongs run,
        // and a file left by an earlier run must not be reused for the wrong length.
        let name = "\(track.key)-\(Int(seconds))"
        let url = folder.appendingPathComponent(quietEdges ? "fake-q-\(name).wav" : "fake-\(name).wav")
        if fullQuality { return fullQualityFile(for: track, seconds: seconds, name: name, in: folder) }
        if manager.fileExists(atPath: url.path) { return url }
        let pitch = 220.0 + Double(Int(Format.fnv1a64(track.key) % 8)) * 40.0
        let data = ToneMaker.wavData(frequency: pitch, seconds: seconds, sampleRate: 8000,
                                    leadSilence: quietEdges ? 1.0 : 0, trailSilence: quietEdges ? 1.5 : 0)
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    private static func fullQualityFile(for track: Track, seconds: Double, name: String, in folder: URL) -> URL? {
        let url = folder.appendingPathComponent("fake-s-\(name).wav")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        let rate = 44100
        let frames = Int(seconds * Double(rate))
        let step = 2 * Double.pi * (220.0 + Double(Int(Format.fnv1a64(track.key) % 8)) * 40.0) / Double(rate)
        let samples = [Float](unsafeUninitializedCapacity: frames * 2) { buffer, count in
            for i in 0..<frames {
                let value = Float(0.2 * sin(step * Double(i)))
                buffer[2 * i] = value
                buffer[2 * i + 1] = value
            }
            count = frames * 2
        }
        let pcm = samples.withUnsafeBufferPointer { Data(buffer: $0) }
        do {
            try BlendWAV.make(pcm: pcm, rate: rate, fromFrame: 0, toFrame: frames).write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}
