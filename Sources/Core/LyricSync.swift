import Foundation

// Fixing lyrics that run early or late: a per-song offset the listener sets (Lyrics > Sync).
// offset > 0 means the lyrics were early, so they now show later; offset < 0 shows them earlier.
// Every lyric clock (Lyrics view, the line under the song on Now Playing, the word highlight) uses
// `shownTime`, never the raw playback time. Pure functions; the app stores the value in UserDefaults.
enum LyricSync {
    static let range: ClosedRange<Double> = -10...10
    static let step = 0.1      // one tap on - or +

    // UserDefaults key for one song's offset (a Double, seconds). `songID` is the Plex ratingKey.
    static func key(for songID: String) -> String { "lyrics.offset." + songID }

    // The time to pick the lyric line and word with.
    static func shownTime(playback: Double, offset: Double) -> Double { playback - clean(offset) }

    // Clamped to `range` and rounded to hundredths; NaN or infinite -> 0; -0 -> 0.
    // Examples: 0.30000000000000004 -> 0.3, 12 -> 10, -10.5 -> -10, 0.004 -> 0.
    static func clean(_ offset: Double) -> Double {
        guard offset.isFinite else { return 0 }
        let rounded = (min(range.upperBound, max(range.lowerBound, offset)) * 100).rounded() / 100
        return rounded == 0 ? 0 : rounded
    }

    // `steps` taps of + (negative: -). Examples: (0, 3) -> 0.3, (0.3, -5) -> -0.2, (9.95, 1) -> 10.
    static func nudged(_ offset: Double, by steps: Int) -> Double { clean(offset + step * Double(steps)) }

    // "Tap the line being sung": the listener taps the line that starts at `lineTime` (raw lyric time)
    // when the song is at `playback`, so from now on that line shows at that moment.
    // Example: line at 30.0 tapped at 31.25 -> 1.25 (lyrics were early by 1.25 s).
    static func tapped(lineTime: Double, playback: Double) -> Double { clean(playback - lineTime) }

    // Where to seek so the line at `lineTime` (raw lyric time) is the one shown: the reverse of
    // `shownTime`, never below 0. Examples: (30, 1.25) -> 31.25; (30, -2) -> 28; (0.5, -2) -> 0.
    static func playbackTime(lineTime: Double, offset: Double) -> Double { max(0, lineTime + clean(offset)) }

    // For the sync control. 0 -> "In sync", 0.3 -> "0.3 s later", -1.25 -> "1.25 s earlier", 2 -> "2 s later".
    static func label(_ offset: Double) -> String {
        let value = clean(offset)
        if value == 0 { return "In sync" }
        var number = String(format: "%.2f", abs(value))
        while number.hasSuffix("0") { number.removeLast() }
        if number.hasSuffix(".") { number.removeLast() }
        return number + (value > 0 ? " s later" : " s earlier")
    }
}
