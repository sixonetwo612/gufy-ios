import XCTest
@testable import GufyPlayer

final class PhotoMixTests: XCTestCase {
    private func fill(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ count: Int) -> [UInt8] {
        Array((0..<count).map { _ in [r, g, b, 255] }.joined())
    }

    func testPlainColours() {
        let black = PhotoMix.look(rgba: fill(0, 0, 0, 16), width: 4, height: 4)
        XCTAssertEqual(black, PhotoLook(light: 0, colour: 0, warmth: 0.5))
        let red = PhotoMix.look(rgba: fill(255, 0, 0, 16), width: 4, height: 4)
        XCTAssertEqual(red.light, 0.2126, accuracy: 0.0001)
        XCTAssertEqual(red.colour, 1, accuracy: 0.0001)
        XCTAssertEqual(red.warmth, 1, accuracy: 0.0001)
        let blue = PhotoMix.look(rgba: fill(0, 0, 255, 16), width: 4, height: 4)
        XCTAssertEqual(blue.warmth, 0, accuracy: 0.0001)
    }

    func testBrokenPixelsGiveANeutralLook() {
        let grey = PhotoLook(light: 0.5, colour: 0, warmth: 0.5)
        XCTAssertEqual(PhotoMix.look(rgba: [], width: 0, height: 0), grey)
        XCTAssertEqual(PhotoMix.look(rgba: [1, 2, 3], width: 4, height: 4), grey)
    }

    // Left half black, right half white: the spot decides which half is read, also outside the picture.
    func testTheSpotDecidesWhatIsRead() {
        var pixels: [UInt8] = []
        for _ in 0..<20 { pixels += fill(0, 0, 0, 20) + fill(255, 255, 255, 20) }
        func light(_ x: Double) -> Double {
            PhotoMix.look(rgba: pixels, width: 40, height: 20, spot: (x, 0.5)).light
        }
        XCTAssertEqual(light(0.05), 0, accuracy: 0.0001)
        XCTAssertEqual(light(0.95), 1, accuracy: 0.0001)
        XCTAssertEqual(light(-3), 0, accuracy: 0.0001)
        XCTAssertEqual(light(9), 1, accuracy: 0.0001)
        XCTAssertEqual(PhotoMix.look(rgba: pixels, width: 40, height: 20).light, 0.5, accuracy: 0.0001)
    }

    func testTheSurestKnownLabelIsTheScene() {
        let look = PhotoLook(light: 0.5, colour: 0.5, warmth: 0.5)
        func scene(_ labels: [(name: String, confidence: Double)]) -> String? {
            PhotoMix.target(look: look, labels: labels).scene
        }
        XCTAssertEqual(scene([("sunset_sunrise", 0.5), ("ocean", 0.8)]), "the sea")
        XCTAssertEqual(scene([("sunset_sunrise", 0.9), ("ocean", 0.8)]), "a low sun")
        XCTAssertNil(scene([("ocean", 0.29)]))
        XCTAssertNil(scene([("scar", 0.9), ("seat", 0.9)]))   // whole words only
        XCTAssertNil(scene([]))
    }

    func testTargetsStayInRangeAndFollowTheLight() {
        let labelSets: [[(name: String, confidence: Double)]] = [[], [(name: "party", confidence: 1)], [(name: "rain", confidence: 1)]]
        for light in stride(from: 0.0, through: 1, by: 0.25) {
            for colour in stride(from: 0.0, through: 1, by: 0.25) {
                for warmth in [0.0, 0.5, 1] {
                    for labels in labelSets {
                        let t = PhotoMix.target(look: PhotoLook(light: light, colour: colour, warmth: warmth), labels: labels)
                        for value in [t.energy, t.major, t.treble] { XCTAssertTrue((0...1).contains(value)) }
                    }
                }
            }
        }
        let dark = PhotoMix.target(look: PhotoLook(light: 0.1, colour: 0.1, warmth: 0.2), labels: [])
        let bright = PhotoMix.target(look: PhotoLook(light: 0.8, colour: 0.6, warmth: 0.7), labels: [])
        XCTAssertLessThan(dark.energy, bright.energy)
        XCTAssertLessThan(dark.major, bright.major)
    }

    private func song(_ i: Int, artist: String) -> Track {
        Track(key: String(format: "k%03d", i), title: "Song \(i)", artist: artist, album: "Album", albumKey: "a")
    }

    func testThePickIsStableCappedAndFitsTheTarget() {
        let tracks = (0..<300).map { song($0, artist: "Artist \($0 % 40)") }
        let sound: (Track) -> SongTraits? = { $0.key == "k007" ? nil : SongTraits.fake(id: $0.key) }
        let target = PhotoTarget(energy: 0.8, major: 1, treble: 0.3, scene: nil)
        let mix = PhotoMix.pick(tracks: tracks, target: target, traits: sound)
        XCTAssertEqual(mix.count, PhotoMix.size)
        XCTAssertEqual(mix, PhotoMix.pick(tracks: tracks.reversed(), target: target, traits: sound))
        XCTAssertEqual(Set(mix.map(\.key)).count, mix.count)
        XCTAssertFalse(mix.contains { $0.key == "k007" })
        for (_, songs) in Dictionary(grouping: mix, by: \.artist) { XCTAssertLessThanOrEqual(songs.count, PhotoMix.perArtist) }
        let distances = mix.map { PhotoMix.distance(sound($0)!, to: target) }
        XCTAssertEqual(distances, distances.sorted())
    }

    func testOtherTargetsGiveOtherSongs() {
        let tracks = (0..<300).map { song($0, artist: "Artist \($0)") }
        func keys(_ energy: Double, _ major: Double) -> Set<String> {
            Set(PhotoMix.pick(tracks: tracks, target: PhotoTarget(energy: energy, major: major, treble: 0.2, scene: nil),
                              traits: { SongTraits.fake(id: $0.key) }).map(\.key))
        }
        XCTAssertTrue(keys(0.25, 0).isDisjoint(with: keys(0.95, 1)))
    }

    func testTheLine() {
        let look = PhotoLook(light: 0.7, colour: 0.5, warmth: 0.5)
        XCTAssertEqual(PhotoMix.line(look: look, target: PhotoTarget(energy: 0.7, major: 1, treble: 0.2, scene: "the sea")),
                       "Bright and lively, for the sea.")
        XCTAssertEqual(PhotoMix.line(look: PhotoLook(light: 0.1, colour: 0, warmth: 0.5),
                                     target: PhotoTarget(energy: 0.2, major: 0, treble: 0.1, scene: nil)), "Dark and quiet.")
    }
}
