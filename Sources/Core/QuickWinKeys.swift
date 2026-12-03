import Foundation

// Phase 12 batch 1: where the new on/off choices are saved (UserDefaults.standard).
enum QuickWinKeys {
    static let softFade = "quick.softFadeSeconds"     // Double: pause/play fade length. Default 0.3, 0 = off
    static let headphonesPlay = "quick.headphonesPlay" // Bool: resume when headphones connect. Default true
    static let shakeShuffle = "quick.shakeShuffle"     // Bool: shake the phone to shuffle the library. Default true
    static let gridColumns = "library.gridColumns"     // Int 2...4: album grid columns. Default 2
    static let pinnedHome = "home.pinned"              // Data (JSON): things pinned to the top of Home
    static let recentSearches = "search.recent"        // Data (JSON): last 10 searches, newest first

    static let softFadeDefault = 0.3
}
