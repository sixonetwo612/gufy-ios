import Foundation

// Phase 12 batch 9a, 9b, 9d and 9e: where the new choices are saved (UserDefaults.standard, read with @AppStorage).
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

    // Batch 9d: daily and share.
    static let rediscovery = "b9.rediscovery"                 // Bool: Home shows one forgotten song a day. Default true
    static let rediscoveryPick = "b9.rediscoveryPick"         // Data: JSON RediscoveryPick, today's pick (kept all day)
    static let moments = "b9.moments"                         // Bool: Home shows "Your moments" when there are any. Default true
    static let weatherMixes = "b9.weatherMixes"               // Bool: Home shows the weather and time mix. Default true
    static let weatherSource = "b9.weatherSource"             // String, WeatherSource.rawValue ("off", "location", "city"). Default "off"
    static let weatherPlace = "b9.weatherPlace"               // Data: JSON WeatherPlace, the city picked in Settings
    static let weatherLast = "b9.weatherLast"                 // Data: JSON WeatherNow, the last answer (fresh for weatherFreshSeconds)

    // Batch 9e: play and make.
    static let beatPads = "b9.beatPads"                       // Bool: "Beat pads" in Now Playing > More. Default true
    static let singRecord = "b9.singRecord"                   // Bool: "Sing and record" in Now Playing > More. Default true
    static let takes = "b9.takes"                             // (not UserDefaults) takes.json + takes/<id>.m4a in Application Support/Gufy
    static let albumStory = "b9.albumStory"                   // Bool: albums get "Play as a story". Default true
    static let storySeconds = "b9.storySeconds"               // Int, one of storySecondChoices: how long a story card shows. Default 8
    static let stepTempo = "b9.stepTempo"                     // Bool: Home shows the Step tempo card (uses Motion and Fitness). Default false
    static let stepHalfTime = "b9.stepHalfTime"               // Bool: songs at half the step rate count too (84 BPM for 168 steps). Default true

    // Batch 9c: friends (gufy_server social, together and blends).
    static let friendsShare = "b9.friendsShare"               // Bool: send what I play to friends (presence + PATCH /api/me). Default true
    static let friendsShelf = "b9.friendsShelf"               // Bool: Home shows "Friends now playing". Default true
    static let blendsShelf = "b9.blendsShelf"                 // Bool: Home shows "Blends". Default true
    static let beatReactions = "b9.beatReactions"             // Bool: friends' reactions land on the next beat (else at once). Default true
    static let weeklyBlends = "b9.weeklyBlends"               // Data: JSON [String: WeeklyBlendSnapshot], the week's mix per blend id

    static let friendsShareDefault = true
    static let friendsShelfDefault = true
    static let blendsShelfDefault = true
    static let beatReactionsDefault = true

    static let beatPadsDefault = true
    static let singRecordDefault = true
    static let albumStoryDefault = true
    static let storySecondsDefault = 8
    static let storySecondChoices = [5, 8, 12]
    static let stepTempoDefault = false
    static let stepHalfTimeDefault = true

    static let rediscoveryDefault = true
    static let momentsDefault = true
    static let weatherMixesDefault = true
    static let weatherSourceDefault = "off"
    static let weatherFreshSeconds: Double = 30 * 60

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
