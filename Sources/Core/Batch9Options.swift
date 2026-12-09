import Foundation

// Phase 12 batch 9a and 9b: where the new choices are saved (UserDefaults.standard, read with @AppStorage).
// The Settings rows for all of them live in SettingsView.swift (written once, in the contract commit).
enum Batch9Keys {
    // Trackers (fan-made Google Sheets of an artist's unreleased songs).
    static let trackers = "b9.trackers"                       // Data: JSON [TrackerSource]. Unset = TrackerSource.defaults
    static let trackerLastRefresh = "b9.trackers.lastRefresh" // Double, unix seconds: last background refresh of the era tabs
    // Artist pages and song rows.
    static let fireBadge = "b9.fireBadge"                     // Bool: flame on the server's top 10 songs of the last 30 days. Default true
    static let fanCounts = "b9.fanCounts"                     // Bool: Deezer fan count and reach on artist pages. Default true
    static let alsoLike = "b9.alsoLike"                       // Bool: "Fans also like" on artist pages. Default true
    // Pictures.
    static let sheetGifs = "b9.sheetGifs"                     // Bool: tracker tiles show the sheet's moving glow. Default true
    static let altCoverSeconds = "b9.altCoverSeconds"         // Int, one of altCoverChoices: seconds per alternate cover, 0 = off. Default 8

    // Batch 9b: headphones and sleep.
    static let crossfeed = "b9.crossfeed"                     // Bool: crossfeed for headphones. Default false
    static let crossfeedStrength = "b9.crossfeedStrength"     // Double, one of CrossfeedMath.strengths. Default 0.3
    static let crossfeedHeadphonesOnly = "b9.crossfeedHeadphonesOnly" // Bool: only while headphones are the output. Default true
    static let soundbed = "b9.soundbed"                       // Bool: the sleep timer's last song melts into a soundbed. Default false
    static let soundbedKind = "b9.soundbedKind"               // String, SoundbedKind.rawValue ("rain", "noise"). Default "rain"
    static let soundbedMinutes = "b9.soundbedMinutes"         // Int, one of soundbedMinuteChoices: how long it holds. Default 10

    static let crossfeedDefault = false
    static let crossfeedStrengthDefault = 0.3
    static let crossfeedHeadphonesOnlyDefault = true
    static let soundbedDefault = false
    static let soundbedKindDefault = "rain"
    static let soundbedMinutesDefault = 10
    static let soundbedMinuteChoices = [5, 10, 20, 30]

    static let fireBadgeDefault = true
    static let fanCountsDefault = true
    static let alsoLikeDefault = true
    static let sheetGifsDefault = true
    static let altCoverSecondsDefault = 8
    static let altCoverChoices = [0, 5, 8, 15, 30]

    // A tracker or era page refetches its tab when its copy is older than this (pull to refresh always does).
    static let trackerFreshSeconds: Double = 30 * 60
    // The light refresh of every tracker's era tab when the app becomes active (Wi-Fi only, never on Low Data Mode).
    static let trackerBackgroundSeconds: Double = 6 * 60 * 60
}
