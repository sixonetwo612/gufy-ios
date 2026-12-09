import Foundation

// Batch 9d: picking a weather and time mix, and reading Open-Meteo answers (pure). Pinned by WeatherMixTests.
// Builder B4.
enum WeatherMix {
    static let size = 30

    // The seed for a mix: Format.fnv1a64("\(day)|\(part.rawValue)"), so the mix stays the same for a part of a day.
    static func seed(day: String, part: DayPart) -> UInt64 {
        return Format.fnv1a64("\(day)|\(part.rawValue)")
    }

    // Picks up to `limit` track keys for `target`.
    // score = target.weights[Mood.of(traits)] ?? 0; songs with score <= 0 are left out.
    // Each song also gets a nudge 0.3 * u with u = Double(splitmix64(Format.fnv1a64(key) ^ seed) >> 11) / 9007199254740992
    //   (splitmix64: z = x &+ 0x9E3779B97F4A7C15; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9;
    //    z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31)).
    // Order by score + nudge (highest first), ties by key ascending; the first `limit` keys.
    static func pick(songs: [(key: String, traits: SongTraits)], target: MixTarget, seed: UInt64,
                     limit: Int = WeatherMix.size) -> [String] {
        var scored: [(key: String, score: Double)] = []
        for song in songs {
            let weight = target.weights[Mood.of(song.traits)] ?? 0
            if weight <= 0 { continue }
            let u = Double(splitmix64(Format.fnv1a64(song.key) ^ seed) >> 11) / 9007199254740992
            scored.append((key: song.key, score: weight + 0.3 * u))
        }
        scored.sort { a, b in
            a.score != b.score ? a.score > b.score : a.key < b.key
        }
        return Array(scored.prefix(max(0, limit)).map { $0.key })
    }

    // A small, well-known mixing function: the same input always gives the same output.
    private static func splitmix64(_ x: UInt64) -> UInt64 {
        var z = x &+ 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

// Open-Meteo (free, no key). Only latitude and longitude rounded to 2 places are sent.
enum OpenMeteo {
    // https://api.open-meteo.com/v1/forecast?latitude=52.52&longitude=13.41&current=temperature_2m,weather_code,is_day
    // (latitude and longitude with 2 decimals, "." as the separator whatever the locale).
    static func forecastURL(latitude: Double, longitude: Double) -> URL {
        let posix = Locale(identifier: "en_US_POSIX")
        let lat = String(format: "%.2f", locale: posix, latitude)
        let lon = String(format: "%.2f", locale: posix, longitude)
        return URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,weather_code,is_day")!
    }

    // Reads {"current": {"temperature_2m": 8.4, "weather_code": 61, "is_day": 0, ...}, ...}.
    // nil when "current" or any of the three is missing, or the data is not JSON. fetched = now.
    static func parseCurrent(_ data: Data, now: Int) -> WeatherNow? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let current = root["current"] as? [String: Any],
              let temp = (current["temperature_2m"] as? NSNumber)?.doubleValue,
              let code = (current["weather_code"] as? NSNumber)?.intValue,
              let day = (current["is_day"] as? NSNumber)?.intValue else { return nil }
        return WeatherNow(sky: WeatherSky.sky(code: code), tempC: temp, isDay: day != 0, fetched: now)
    }

    // https://geocoding-api.open-meteo.com/v1/search?name=<name, percent-encoded>&count=10&language=en
    static func searchURL(name: String) -> URL? {
        var parts = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        parts?.queryItems = [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "count", value: "10"),
            URLQueryItem(name: "language", value: "en"),
        ]
        return parts?.url
    }

    // Reads {"results": [{"name", "latitude", "longitude", "admin1"?, "country"?}, ...]}; no "results" -> [].
    // detail = [admin1, country] without empty or missing parts and without a part equal to name, joined by ", ".
    // Example: Berlin / admin1 "Berlin" / country "Deutschland" -> detail "Deutschland".
    static func parsePlaces(_ data: Data) -> [WeatherPlace] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = root["results"] as? [[String: Any]] else { return [] }
        var places: [WeatherPlace] = []
        for item in results {
            guard let name = item["name"] as? String,
                  let lat = (item["latitude"] as? NSNumber)?.doubleValue,
                  let lon = (item["longitude"] as? NSNumber)?.doubleValue else { continue }
            let detail = [item["admin1"] as? String, item["country"] as? String]
                .compactMap { $0 }
                .filter { !$0.isEmpty && $0 != name }
                .joined(separator: ", ")
            places.append(WeatherPlace(name: name, detail: detail, latitude: lat, longitude: lon))
        }
        return places
    }
}
