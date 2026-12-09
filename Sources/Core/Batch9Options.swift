import Foundation

// Phase 12 batch 9a: where the new choices are saved (UserDefaults.standard, read with @AppStorage).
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
