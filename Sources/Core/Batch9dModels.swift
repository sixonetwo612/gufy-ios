import Foundation

// Phase 12 batch 9d (daily and share): the shared types. Written once in the contract commit;
// workers fill the stub files next to this one and never change these types.

// MARK: Daily rediscovery

// Today's forgotten song. Saved under Batch9Keys.rediscoveryPick so it stays the same all day,
// even when history changes; a new day (Rediscovery.dayKey) picks again.
struct RediscoveryPick: Codable, Equatable {
    var day: String          // Rediscovery.dayKey of the day it was picked, "2026-12-09"
    var trackKey: String     // Track.key (ratingKey)
    var plays: Int           // TrackUsage.total when picked
    var lastPlayed: Int      // TrackUsage.lastPlayed when picked (seconds since 1970)
    var reason: String       // Rediscovery.reason(...), shown under the title and on the share card
}

// MARK: Song DNA

// The Song DNA card: what the server worked out about one song, in words and one small shape.
// Built by SongDNAMath.make from the song map (preferred) and the song's traits (fallback).
struct SongDNA: Equatable {
    var bpm: Int?            // rounded beats per minute
    var steady: Bool?        // map.isSteady when the map has a tempo, else nil
    var keyName: String?     // "A minor"
    var camelot: String?     // "8A"
    var mood: Mood?          // Mood.of(traits), nil without traits
    var energy: Double?      // 0...1, mean of the map's per-bar energy, else traits.energy
    var peak: Double?        // 0...1, highest bar of the map's energy, nil without a map energy list
    var shape: [Double]      // SongDNAMath.shapePoints points, 0...1 (empty without a map energy list)
    var shapeWord: String?   // SongDNAMath.shapeWord(shape)
}

// MARK: Song moments

// A saved 15 s piece of a song. Kept newest first in moments.json (Application Support/Gufy).
struct Moment: Codable, Equatable, Identifiable {
    var id: String           // UUID string
    var trackKey: String     // Track.key
    var title: String
    var artist: String
    var album: String
    var albumKey: String     // for the cover
    var start: Double        // seconds into the song
    var length: Double       // seconds, MomentMath.length unless the song is shorter
    var created: Int         // seconds since 1970
}

// MARK: Weather and time mixes

enum Sky: String, Codable, CaseIterable, Sendable {
    case clear, cloudy, fog, drizzle, rain, snow, storm
}

enum DayPart: String, Codable, CaseIterable, Sendable {
    case morning, afternoon, evening, night
}

// Where the weather comes from (Settings > Daily and share > Weather).
enum WeatherSource: String, CaseIterable, Sendable {
    case off, location, city
}

// A city picked in Settings (from the Open-Meteo place search).
struct WeatherPlace: Codable, Equatable, Sendable {
    var name: String         // "Berlin"
    var detail: String       // "Berlin, Germany" (admin1 and country, empty parts left out)
    var latitude: Double
    var longitude: Double
}

// The weather right now, as the app keeps it.
struct WeatherNow: Codable, Equatable, Sendable {
    var sky: Sky
    var tempC: Double
    var isDay: Bool
    var fetched: Int         // seconds since 1970
}

// What a weather and time mix looks for. weights: how much each mood is wanted (a mood not listed = 0, never picked).
struct MixTarget: Equatable, Sendable {
    var title: String        // "Rainy evening", "Evening mix"
    var weights: [Mood: Double]
}
