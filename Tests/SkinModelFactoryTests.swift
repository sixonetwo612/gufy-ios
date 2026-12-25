import XCTest
@testable import GufyPlayer

// The pure mapping from app data to the skin screen models (SkinModelFactory).
final class SkinModelFactoryTests: XCTestCase {
    private func track(_ key: String, title: String = "Song", artist: String = "A", trackArtist: String = "",
                       album: String = "B", albumKey: String = "9", number: Int? = nil, durationMs: Int? = nil,
                       codec: String = "", container: String = "", bitDepth: Int? = nil,
                       samplingRate: Int? = nil, year: Int? = nil) -> Track {
        Track(key: key, title: title, artist: artist, trackArtist: trackArtist, album: album, albumKey: albumKey,
              number: number, durationMs: durationMs, container: container, codec: codec,
              bitDepth: bitDepth, samplingRate: samplingRate, thumb: "/t/\(key)", year: year)
    }

    private func album(_ id: String, title: String = "T", year: Int?, added: Int, tracks: [Track] = []) -> Album {
        Album(id: id, title: title, artist: "A", year: year, thumb: nil, addedAt: added, tracks: tracks)
    }

    private func art(era: String?) -> ArtAlbum {
        var a = ArtAlbum(artist: "A", album: "B", keys: ["k"], base: "b")
        if let era = era { a.era = ArtEra(title: era, image: nil) }
        return a
    }

    func testEraTitleUsesTheArtEraThenTheAlbum() {
        XCTAssertEqual(SkinModelFactory.eraTitle(album: "Glass Coast", art: art(era: "Fake era")), "Fake era")
        XCTAssertEqual(SkinModelFactory.eraTitle(album: "Glass Coast", art: art(era: nil)), "Glass Coast")
        XCTAssertEqual(SkinModelFactory.eraTitle(album: "Glass Coast", art: art(era: "  ")), "Glass Coast")
        XCTAssertEqual(SkinModelFactory.eraTitle(album: "Glass Coast", art: nil), "Glass Coast")
    }

    func testEraDropsTheArtWhenYourArtIsOff() {
        let on = SkinModelFactory.era(album: "B", artist: "A", thumb: "/t", art: art(era: "Fake era"), artOn: true)
        XCTAssertEqual(on.title, "Fake era")
        XCTAssertNotNil(on.art)
        XCTAssertEqual(on.albumTitle, "B")
        XCTAssertEqual(on.thumb, "/t")
        let off = SkinModelFactory.era(album: "B", artist: "A", thumb: "/t", art: art(era: "Fake era"), artOn: false)
        XCTAssertEqual(off.title, "B")
        XCTAssertNil(off.art)
    }

    func testSongSplitsTheVersionAndUsesTheSongArtist() {
        let t = track("7", title: "Psycho CEO [V2]", artist: "A", trackArtist: "A & C", number: 3,
                      durationMs: 225_900, year: 2024)
        let s = SkinModelFactory.song(from: t, bpm: 128, quality: "FLAC")
        XCTAssertEqual(s.id, "7")
        XCTAssertEqual(s.title, "Psycho CEO")
        XCTAssertEqual(s.version, "V2")
        XCTAssertEqual(s.credit, "A & C")
        XCTAssertEqual(s.artist, "A & C")
        XCTAssertEqual(s.album, "B")
        XCTAssertEqual(s.duration, 225.9, accuracy: 0.0001)
        XCTAssertEqual(s.number, 3)
        XCTAssertEqual(s.bpm, 128)
        XCTAssertEqual(s.quality, "FLAC")
        XCTAssertEqual(s.year, 2024)
        XCTAssertEqual(s.thumb, "/t/7")
    }

    func testSongWithoutVersionOrLength() {
        let s = SkinModelFactory.song(from: track("1", title: "Poppin"))
        XCTAssertEqual(s.title, "Poppin")
        XCTAssertNil(s.version)
        XCTAssertEqual(s.credit, "A")
        XCTAssertEqual(s.duration, 0)
        XCTAssertNil(s.bpm)
        XCTAssertNil(s.quality)
    }

    func testQualityLabel() {
        XCTAssertEqual(SkinModelFactory.qualityLabel(of: track("1", codec: "flac", bitDepth: 16, samplingRate: 44100)),
                       "FLAC 16-bit 44.1 kHz")
        XCTAssertEqual(SkinModelFactory.qualityLabel(of: track("1", codec: "mp3", samplingRate: 48000)), "MP3 48 kHz")
        XCTAssertEqual(SkinModelFactory.qualityLabel(of: track("1", container: "m4a")), "M4A")
        XCTAssertNil(SkinModelFactory.qualityLabel(of: track("1")))
    }

    func testQualityBadge() {
        XCTAssertEqual(SkinModelFactory.qualityBadge(of: track("1", codec: "flac", bitDepth: 16, samplingRate: 44100)), "Lossless")
        XCTAssertEqual(SkinModelFactory.qualityBadge(of: track("1", codec: "flac", bitDepth: 24, samplingRate: 96000)), "Hi-Res Lossless")
        XCTAssertEqual(SkinModelFactory.qualityBadge(of: track("1", codec: "flac", bitDepth: 16, samplingRate: 88200)), "Hi-Res Lossless")
        XCTAssertEqual(SkinModelFactory.qualityBadge(of: track("1", container: "flac")), "Lossless")
        XCTAssertEqual(SkinModelFactory.qualityBadge(of: track("1", codec: "FLAC", bitDepth: 16, samplingRate: 48000)), "Lossless")
        XCTAssertEqual(SkinModelFactory.qualityBadge(of: track("1", codec: "alac", container: "m4a", bitDepth: 24, samplingRate: 48000)), "Hi-Res Lossless")
        XCTAssertNil(SkinModelFactory.qualityBadge(of: track("1", codec: "aac", container: "m4a")))
        XCTAssertNil(SkinModelFactory.qualityBadge(of: track("1", codec: "mp3", samplingRate: 48000)))
        XCTAssertNil(SkinModelFactory.qualityBadge(of: track("1")))
    }

    func testQueuePosition() {
        XCTAssertEqual(SkinModelFactory.queuePosition(index: 2, count: 22), "3 of 22")
        XCTAssertEqual(SkinModelFactory.queuePosition(index: 0, count: 2), "1 of 2")
        XCTAssertNil(SkinModelFactory.queuePosition(index: 0, count: 1))
        XCTAssertNil(SkinModelFactory.queuePosition(index: 0, count: 0))
        XCTAssertNil(SkinModelFactory.queuePosition(index: 22, count: 22))
        XCTAssertNil(SkinModelFactory.queuePosition(index: -1, count: 5))
    }

    func testTrackPosition() {
        XCTAssertEqual(SkinModelFactory.trackPosition(number: 3, total: 21), "Track 3 of 21")
        XCTAssertEqual(SkinModelFactory.trackPosition(number: 3, total: nil), "Track 3")
        XCTAssertEqual(SkinModelFactory.trackPosition(number: 22, total: 21), "Track 22")
        XCTAssertNil(SkinModelFactory.trackPosition(number: nil, total: 21))
        XCTAssertNil(SkinModelFactory.trackPosition(number: 0, total: 21))
    }

    func testAlbumFactsAddTheYear() {
        XCTAssertEqual(SkinModelFactory.albumFacts(songs: 21, totalSeconds: 3720, year: 2026),
                       ["21 songs, 1 hr 2 min", "Released 2026"])
        XCTAssertEqual(SkinModelFactory.albumFacts(songs: 1, totalSeconds: 170, year: nil), ["1 song, 3 min"])
    }

    func testNewestFirstOrdersByYearThenAddedAt() {
        let a = album("a", year: 2020, added: 5)
        let b = album("b", year: 2024, added: 1)
        let c = album("c", year: 2024, added: 9)
        let d = album("d", year: nil, added: 100)
        XCTAssertEqual(SkinModelFactory.newestFirst([a, b, c, d]).map { $0.id }, ["c", "b", "a", "d"])
    }

    func testHomeErasMarkThePlayingAlbum() {
        let a = album("a", title: "Old", year: 2020, added: 1, tracks: [track("1"), track("2")])
        let b = album("b", title: "New", year: 2024, added: 1, tracks: [track("3")])
        let eras = SkinModelFactory.homeEras(albums: [a, b], playingAlbumID: "a", artOn: true) { album in
            album.id == "b" ? self.art(era: "Fresh") : nil
        }
        XCTAssertEqual(eras.map { $0.id }, ["b", "a"])
        XCTAssertEqual(eras.map { $0.era.title }, ["Fresh", "Old"])
        XCTAssertEqual(eras.map { $0.songCount }, [1, 2])
        XCTAssertEqual(eras.map { $0.year }, [2024, 2020])
        XCTAssertEqual(eras.map { $0.isPlaying }, [false, true])
        let off = SkinModelFactory.homeEras(albums: [b], playingAlbumID: nil, artOn: false) { _ in self.art(era: "Fresh") }
        XCTAssertEqual(off.first?.era.title, "New")
        XCTAssertNil(off.first?.era.art)
    }

    func testPlayingIDAndAlbumID() {
        let t1 = track("1"), t2 = track("2")
        let a = album("9", year: nil, added: 0, tracks: [t1])
        XCTAssertEqual(SkinModelFactory.playingID(current: t1, in: a), "1")
        XCTAssertNil(SkinModelFactory.playingID(current: t2, in: a))
        XCTAssertNil(SkinModelFactory.playingID(current: nil, in: a))
        XCTAssertEqual(SkinModelFactory.albumID(of: t1), "9")
        XCTAssertEqual(SkinModelFactory.albumID(of: track("3", albumKey: "")), "A|B")
    }
}
