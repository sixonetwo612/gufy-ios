import Foundation

// Small, plain rules for how Now Playing looks. Kept apart from the screen so they can be tested.

// The background behind Now Playing (Settings > Covers > "Now Playing background").
enum NowPlayingBackground: String {
    case blur      // a soft blur of the cover's colours (default)
    case black     // pure black, for OLED screens

    static let key = "np.background"

    // Anything unknown falls back to the blur.
    static func resolve(_ raw: String) -> NowPlayingBackground {
        return NowPlayingBackground(rawValue: raw) ?? .blur
    }
}

// The "Lyric line under the song" setting (off by default).
enum NowPlayingLyricLine {
    static let key = "np.lyricLine"
}

// The "song shape" progress bar: thin bars showing the loud and quiet parts of the song.
enum SongShape {
    // The loudness numbers (0...1) to draw for the song playing now, or nil when there are none
    // (then the bar is a plain line). The numbers are the server's song map, which the Song info
    // sheet already fetches; the map must be for this song (`mapIsForThisSong`) and about as long.
    static func levels(map: SongMap?, mapIsForThisSong: Bool, playerDuration: Double) -> [Double]? {
        guard mapIsForThisSong, let map = map, let energy = map.energy, !energy.isEmpty else { return nil }
        guard map.duration > 0, playerDuration > 0, abs(map.duration - playerDuration) <= 2 else { return nil }
        return energy
    }

    // Spreads `energy` over exactly `count` bars: each bar is the average of the numbers it covers
    // (or the nearest number when there are fewer numbers than bars). Bad numbers count as 0;
    // the result is always within 0...1.
    static func bars(energy: [Double], count: Int) -> [Double] {
        guard count > 0 else { return [] }
        guard !energy.isEmpty else { return [Double](repeating: 0, count: count) }
        func clean(_ value: Double) -> Double { value.isFinite ? min(max(value, 0), 1) : 0 }
        var result: [Double] = []
        result.reserveCapacity(count)
        let total = energy.count
        for bar in 0..<count {
            let start = bar * total / count
            let end = max((bar + 1) * total / count, start + 1)
            var sum = 0.0
            for index in start..<min(end, total) { sum += clean(energy[index]) }
            result.append(sum / Double(min(end, total) - start))
        }
        return result
    }
}
