import XCTest
@testable import GufyPlayer

// Batch 9d, L2: pins WeatherSky. Skipped until L2 builds it (remove the skip line in setUpWithError).
final class WeatherSkyTests: XCTestCase {
    override func setUpWithError() throws {
        throw XCTSkip("9d L2: WeatherSky not built yet")
    }

    func testSky() {
        let cases: [(Int, Sky)] = [(0, .clear), (1, .clear), (2, .cloudy), (3, .cloudy), (45, .fog), (48, .fog),
                                   (51, .drizzle), (57, .drizzle), (61, .rain), (67, .rain), (80, .rain), (82, .rain),
                                   (71, .snow), (77, .snow), (85, .snow), (86, .snow), (95, .storm), (99, .storm),
                                   (4, .cloudy), (50, .cloudy), (100, .cloudy), (-1, .cloudy)]
        for (code, sky) in cases { XCTAssertEqual(WeatherSky.sky(code: code), sky, "code \(code)") }
    }

    func testPart() {
        let cases: [(Int, DayPart)] = [(0, .night), (4, .night), (5, .morning), (11, .morning), (12, .afternoon),
                                       (16, .afternoon), (17, .evening), (21, .evening), (22, .night), (23, .night),
                                       (24, .night), (-1, .night), (29, .morning)]
        for (hour, part) in cases { XCTAssertEqual(WeatherSky.part(hour: hour), part, "hour \(hour)") }
    }

    private func same(_ a: [Mood: Double], _ b: [Mood: Double], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(Set(a.keys), Set(b.keys), file: file, line: line)
        for (k, v) in b { XCTAssertEqual(a[k] ?? -1, v, accuracy: 1e-9, "\(k)", file: file, line: line) }
    }

    func testRainyEvening() {
        let t = WeatherSky.target(sky: .rain, part: .evening, tempC: 8)
        XCTAssertEqual(t.title, "Rainy evening")
        same(t.weights, [.chill: 1.3, .happy: 0.6, .calm: 1.1, .dark: 0.4, .melancholy: 0.7])
    }

    func testNoWeather() {
        let t = WeatherSky.target(sky: nil, part: .morning, tempC: nil)
        XCTAssertEqual(t.title, "Morning mix")
        same(t.weights, [.happy: 1.0, .energetic: 0.8, .chill: 0.6])
    }

    func testTitles() {
        XCTAssertEqual(WeatherSky.target(sky: .clear, part: .afternoon, tempC: nil).title, "Sunny afternoon")
        XCTAssertEqual(WeatherSky.target(sky: .clear, part: .night, tempC: nil).title, "Clear night")
        XCTAssertEqual(WeatherSky.target(sky: .storm, part: .night, tempC: nil).title, "Stormy night")
        XCTAssertEqual(WeatherSky.target(sky: .fog, part: .morning, tempC: nil).title, "Foggy morning")
        XCTAssertEqual(WeatherSky.target(sky: .snow, part: .evening, tempC: nil).title, "Snowy evening")
        XCTAssertEqual(WeatherSky.target(sky: .drizzle, part: .afternoon, tempC: nil).title, "Drizzly afternoon")
        XCTAssertEqual(WeatherSky.target(sky: .cloudy, part: .morning, tempC: nil).title, "Cloudy morning")
        XCTAssertEqual(WeatherSky.target(sky: nil, part: .night, tempC: nil).title, "Night mix")
    }

    func testTemperatureExtras() {
        same(WeatherSky.target(sky: .clear, part: .afternoon, tempC: 30).weights,
             [.energetic: 1.7, .happy: 1.8, .chill: 0.5])
        same(WeatherSky.target(sky: .snow, part: .night, tempC: -5).weights,
             [.calm: 2.0, .melancholy: 0.8, .chill: 1.1, .dark: 0.5])
        same(WeatherSky.target(sky: .storm, part: .evening, tempC: 25).weights,
             [.chill: 1.0, .happy: 0.9, .calm: 0.6, .dark: 1.0, .intense: 0.8, .energetic: 0.3])
    }
}
