import Foundation

// Batch 9d: weather codes, parts of the day and what each mix looks for (pure tables). Pinned by WeatherSkyTests.
enum WeatherSky {
    // WMO weather code (Open-Meteo `weather_code`) -> Sky.
    // 0, 1 -> clear; 2, 3 -> cloudy; 45, 48 -> fog; 51...57 -> drizzle; 61...67 and 80...82 -> rain;
    // 71...77 and 85, 86 -> snow; 95...99 -> storm; anything else -> cloudy.
    static func sky(code: Int) -> Sky {
        // TODO(L2)
        return .cloudy
    }

    // Hour 0...23 -> part: 5...11 morning, 12...16 afternoon, 17...21 evening, 22...23 and 0...4 night.
    // Out of range hours are taken modulo 24 first (24 -> 0 night, -1 -> 23 night).
    static func part(hour: Int) -> DayPart {
        // TODO(L2)
        return .night
    }

    // The mix for a sky (nil = no weather known), part of the day and temperature (nil = unknown).
    // weights = the part's base table, plus the sky's table, plus the temperature extras (adding when a mood is in both):
    //   base morning:   happy 1.0, energetic 0.8, chill 0.6
    //   base afternoon: energetic 1.0, happy 0.9, chill 0.5
    //   base evening:   chill 1.0, happy 0.6, calm 0.6, dark 0.4
    //   base night:     calm 1.0, melancholy 0.8, chill 0.7, dark 0.5
    //   clear: happy 0.6, energetic 0.4      cloudy: chill 0.4, melancholy 0.3     fog: calm 0.5, dark 0.4
    //   drizzle: chill 0.5, melancholy 0.4   rain: melancholy 0.7, calm 0.5, chill 0.3
    //   snow: calm 0.7, chill 0.4            storm: intense 0.8, dark 0.6
    //   tempC >= 25: energetic 0.3, happy 0.3      tempC <= 0: calm 0.3
    // title: sky nil -> "<Part> mix" ("Evening mix"). Otherwise "<Sky word> <part>" with words
    //   clear: "Sunny" (night: "Clear"), cloudy "Cloudy", fog "Foggy", drizzle "Drizzly", rain "Rainy", snow "Snowy",
    //   storm "Stormy"; parts "morning", "afternoon", "evening", "night". Example: rain, evening -> "Rainy evening".
    // Example: rain, evening, 8 °C -> chill 1.3, happy 0.6, calm 1.1, dark 0.4, melancholy 0.7.
    // Example: nil, morning, nil -> "Morning mix", happy 1.0, energetic 0.8, chill 0.6.
    static func target(sky: Sky?, part: DayPart, tempC: Double?) -> MixTarget {
        // TODO(L2)
        return MixTarget(title: "", weights: [:])
    }
}
