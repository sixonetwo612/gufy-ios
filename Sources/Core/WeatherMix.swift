import Foundation

// Batch 9d: picking a weather and time mix, and reading Open-Meteo answers (pure). Pinned by WeatherMixTests.
// Builder B4.
enum WeatherMix {
    static let size = 30

    // The seed for a mix: Format.fnv1a64("\(day)|\(part.rawValue)"), so the mix stays the same for a part of a day.
    static func seed(day: String, part: DayPart) -> UInt64 {
        // TODO(B4)
        return 0
    }

    // Picks up to `limit` track keys for `target`.
    // score = target.weights[Mood.of(traits)] ?? 0; songs with score <= 0 are left out.
    // Each song also gets a nudge 0.3 * u with u = Double(splitmix64(Format.fnv1a64(key) ^ seed) >> 11) / 9007199254740992
    //   (splitmix64: z = x &+ 0x9E3779B97F4A7C15; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9;
    //    z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31)).
    // Order by score + nudge (highest first), ties by key ascending; the first `limit` keys.
    static func pick(songs: [(key: String, traits: SongTraits)], target: MixTarget, seed: UInt64,
                     limit: Int = WeatherMix.size) -> [String] {
        // TODO(B4)
        return []
    }
}

// Open-Meteo (free, no key). Only latitude and longitude rounded to 2 places are sent.
enum OpenMeteo {
    // https://api.open-meteo.com/v1/forecast?latitude=52.52&longitude=13.41&current=temperature_2m,weather_code,is_day
    // (latitude and longitude with 2 decimals, "." as the separator whatever the locale).
    static func forecastURL(latitude: Double, longitude: Double) -> URL {
        // TODO(B4)
        return URL(string: "https://api.open-meteo.com")!
    }

    // Reads {"current": {"temperature_2m": 8.4, "weather_code": 61, "is_day": 0, ...}, ...}.
    // nil when "current" or any of the three is missing, or the data is not JSON. fetched = now.
    static func parseCurrent(_ data: Data, now: Int) -> WeatherNow? {
        // TODO(B4)
        return nil
    }

    // https://geocoding-api.open-meteo.com/v1/search?name=<name, percent-encoded>&count=10&language=en
    static func searchURL(name: String) -> URL? {
        // TODO(B4)
        return nil
    }

    // Reads {"results": [{"name", "latitude", "longitude", "admin1"?, "country"?}, ...]}; no "results" -> [].
    // detail = [admin1, country] without empty or missing parts and without a part equal to name, joined by ", ".
    // Example: Berlin / admin1 "Berlin" / country "Deutschland" -> detail "Deutschland".
    static func parsePlaces(_ data: Data) -> [WeatherPlace] {
        // TODO(B4)
        return []
    }
}
