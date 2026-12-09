import XCTest
@testable import GufyPlayer

// Batch 9d, B4: pins WeatherMix and OpenMeteo. Skipped until B4 builds it (remove the skip line in setUpWithError).
final class WeatherMixTests: XCTestCase {
    override func setUpWithError() throws {
        throw XCTSkip("9d B4: WeatherMix not built yet")
    }

    // Traits that land on a mood (see Mood.of).
    private func traits(_ mood: Mood) -> SongTraits {
        func t(_ bpm: Double, _ key: Int, _ lufs: Double) -> SongTraits {
            SongTraits(bpm: bpm, key: key, level: 0.1, low: 0.4, mid: 0.4, high: 0.2, zcr: 0.05, lufs: lufs)
        }
        switch mood {
        case .energetic: return t(130, 0, -6)
        case .intense: return t(130, 21, -6)
        case .happy: return t(120, 0, -18)
        case .chill: return t(100, 0, -18)
        case .calm: return t(100, 0, -30)
        case .melancholy: return t(100, 21, -30)
        case .dark: return t(100, 21, -18)
        }
    }

    func testSeed() {
        XCTAssertEqual(WeatherMix.seed(day: "2026-12-09", part: .evening), Format.fnv1a64("2026-12-09|evening"))
    }

    func testOnlyWantedMoodsAndLimit() {
        let songs = (0..<10).map { (key: "calm\($0)", traits: traits(.calm)) }
            + (0..<10).map { (key: "loud\($0)", traits: traits(.energetic)) }
        let target = MixTarget(title: "t", weights: [.calm: 1.0])
        let picked = WeatherMix.pick(songs: songs, target: target, seed: 7, limit: 30)
        XCTAssertEqual(Set(picked), Set((0..<10).map { "calm\($0)" }))
        XCTAssertEqual(WeatherMix.pick(songs: songs, target: target, seed: 7, limit: 4).count, 4)
        XCTAssertEqual(WeatherMix.pick(songs: songs, target: MixTarget(title: "t", weights: [.calm: 0]), seed: 7), [])
    }

    func testWeightOrderBeatsTheNudge() {
        let songs = (0..<8).map { (key: "c\($0)", traits: traits(.chill)) } + (0..<8).map { (key: "m\($0)", traits: traits(.calm)) }
        let picked = WeatherMix.pick(songs: songs, target: MixTarget(title: "t", weights: [.calm: 1.0, .chill: 0.5]), seed: 3)
        XCTAssertEqual(picked.count, 16)
        XCTAssertTrue(picked.prefix(8).allSatisfy { $0.hasPrefix("m") })
    }

    func testSameSeedSameMixOtherSeedShuffles() {
        let songs = (0..<40).map { (key: "s\($0)", traits: traits(.chill)) }
        let target = MixTarget(title: "t", weights: [.chill: 1.0])
        let a = WeatherMix.pick(songs: songs, target: target, seed: 1)
        XCTAssertEqual(a, WeatherMix.pick(songs: songs, target: target, seed: 1))
        XCTAssertEqual(a.count, WeatherMix.size)
        XCTAssertNotEqual(a, WeatherMix.pick(songs: songs, target: target, seed: 2))
    }

    func testForecastURL() {
        XCTAssertEqual(OpenMeteo.forecastURL(latitude: 52.5244, longitude: 13.41053).absoluteString,
                       "https://api.open-meteo.com/v1/forecast?latitude=52.52&longitude=13.41&current=temperature_2m,weather_code,is_day")
        XCTAssertEqual(OpenMeteo.forecastURL(latitude: -33.8688, longitude: 151.2093).absoluteString,
                       "https://api.open-meteo.com/v1/forecast?latitude=-33.87&longitude=151.21&current=temperature_2m,weather_code,is_day")
    }

    func testParseCurrent() {
        let json = #"{"latitude":52.52,"current_units":{"temperature_2m":"°C"},"current":{"time":"2026-12-09T18:00","interval":900,"temperature_2m":8.4,"weather_code":61,"is_day":0}}"#
        XCTAssertEqual(OpenMeteo.parseCurrent(Data(json.utf8), now: 100),
                       WeatherNow(sky: WeatherSky.sky(code: 61), tempC: 8.4, isDay: false, fetched: 100))
        XCTAssertNil(OpenMeteo.parseCurrent(Data(#"{"current":{"temperature_2m":8.4,"is_day":1}}"#.utf8), now: 1))
        XCTAssertNil(OpenMeteo.parseCurrent(Data(#"{"error":true,"reason":"x"}"#.utf8), now: 1))
        XCTAssertNil(OpenMeteo.parseCurrent(Data("nope".utf8), now: 1))
    }

    func testSearch() {
        XCTAssertEqual(OpenMeteo.searchURL(name: "São Paulo")?.absoluteString,
                       "https://geocoding-api.open-meteo.com/v1/search?name=S%C3%A3o%20Paulo&count=10&language=en")
        let json = #"{"results":[{"id":1,"name":"Berlin","latitude":52.52437,"longitude":13.41053,"admin1":"Berlin","country":"Deutschland"},{"id":2,"name":"Berlin","latitude":44.47,"longitude":-71.18,"admin1":"New Hampshire","country":"United States"},{"id":3,"name":"Nowhere","latitude":1,"longitude":2}]}"#
        XCTAssertEqual(OpenMeteo.parsePlaces(Data(json.utf8)), [
            WeatherPlace(name: "Berlin", detail: "Deutschland", latitude: 52.52437, longitude: 13.41053),
            WeatherPlace(name: "Berlin", detail: "New Hampshire, United States", latitude: 44.47, longitude: -71.18),
            WeatherPlace(name: "Nowhere", detail: "", latitude: 1, longitude: 2),
        ])
        XCTAssertEqual(OpenMeteo.parsePlaces(Data("{}".utf8)), [])
    }
}
