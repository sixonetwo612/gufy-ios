import Foundation

// Phase 12 batch 8: where the new on/off choices are saved (UserDefaults.standard, read with @AppStorage).
// The Settings rows for all of them live in SettingsView.swift (written once, in the contract commit).
enum Batch8Keys {
    // Island and lock screen (only matter while the Gufy Live Activity is on).
    static let islandSleep = "b8.island.sleep"         // Bool: sleep timer countdown in the island. Default true
    static let islandUpNext = "b8.island.upNext"       // Bool: next song in the big island. Default true
    static let islandLyric = "b8.island.lyric"         // Bool: current lyric line in the big island. Default false
    static let lockLyrics = "b8.lock.lyrics"           // Bool: current lyric line on the lock-screen banner. Default false
    // Now Playing.
    static let coverPulse = "b8.np.coverPulse"         // Bool: the cover pulses on the beat. Default false
    static let upNextStrip = "b8.np.upNextStrip"       // Bool: strip of the next songs under the controls. Default false
    // Sound and offline.
    static let evenVolume = "b8.sound.evenVolume"      // Bool: even volume across songs (from SongTraits.lufs). Default false
    static let autoFavourites = "b8.dl.autoFavourites" // Bool: download liked songs by themselves. Default false
    static let keepRecent = "b8.dl.keepRecent"         // Int, one of keepRecentChoices: last N played songs kept offline. Default 0 = off
    // Polish.
    static let controlHaptics = "b8.controlHaptics"    // Bool: a light tap when pressing player buttons. Default true

    static let islandSleepDefault = true
    static let islandUpNextDefault = true
    static let islandLyricDefault = false
    static let lockLyricsDefault = false
    static let coverPulseDefault = false
    static let upNextStripDefault = false
    static let evenVolumeDefault = false
    static let autoFavouritesDefault = false
    static let keepRecentDefault = 0
    static let controlHapticsDefault = true

    static let keepRecentChoices = [0, 25, 50, 100]
}
