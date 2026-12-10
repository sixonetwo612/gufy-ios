import Foundation

// Batch 9e (Beat pads): where the beats and bar lines of a song are, in song seconds.
// From the server's `GET /api/analysis/{hash}/beats` ({"beats":[...],"downbeats":[...]}, analyzer beats.py;
// every downbeat is also a beat), else made from the song map's bar starts (`fromMap`).
// Written in full in the contract; pinned by BeatGridTests.
struct BeatGrid: Decodable, Equatable {
    var beats: [Double]      // ascending, finite, no repeats
    var downbeats: [Double]  // bar lines, ascending

    init(beats: [Double], downbeats: [Double]) {
        self.beats = beats
        self.downbeats = downbeats
    }

    // Enough to play with: at least 8 beats and 2 bar lines.
    var isUsable: Bool { beats.count >= 8 && downbeats.count >= 2 }

    // Sorted, non-finite and negative times dropped, repeats removed (both lists).
    func sanitized() -> BeatGrid {
        func clean(_ list: [Double]) -> [Double] {
            var out: [Double] = []
            for t in list.filter({ $0.isFinite && $0 >= 0 }).sorted() where out.last != t { out.append(t) }
            return out
        }
        return BeatGrid(beats: clean(beats), downbeats: clean(downbeats))
    }

    // The last beat at or before `t`; nil before the first beat or with no beats.
    func beatIndex(at t: Double) -> Int? {
        BeatGrid.lastIndex(in: beats, atOrBefore: t)
    }

    // The first beat strictly after `t`; nil when there is none.
    func nextBeat(after t: Double) -> Double? {
        beats.first { $0 > t }
    }

    // The first bar line strictly after `t`; nil when there is none.
    func nextDownbeat(after t: Double) -> Double? {
        downbeats.first { $0 > t }
    }

    // The bar holding `t`: from the last bar line at or before `t` to the next one (the last bar runs
    // for the median bar length). nil before the first bar line or without two bar lines.
    func bar(at t: Double) -> (start: Double, end: Double)? {
        guard let j = BeatGrid.lastIndex(in: downbeats, atOrBefore: t) else { return nil }
        let start = downbeats[j]
        if j + 1 < downbeats.count { return (start, downbeats[j + 1]) }
        guard let length = BeatGrid.medianGap(downbeats) else { return nil }
        return (start, start + length)
    }

    // Where `t` lands when moved by `n` beats, keeping its place inside the beat (a quarter of the way
    // through stays a quarter of the way through). nil before the first beat or when the target beat
    // does not exist. Past the last beat the median beat length is used.
    func jump(from t: Double, beats n: Int) -> Double? {
        BeatGrid.shift(in: beats, from: t, by: n)
    }

    // The same with bar lines: moved by `n` whole bars.
    func jump(from t: Double, bars n: Int) -> Double? {
        BeatGrid.shift(in: downbeats, from: t, by: n)
    }

    // Made from the song map when the beats file is missing: bar lines = map.energyStarts (needs 2+),
    // each bar split into 4 equal beats (the last bar uses the median bar length), only beats before
    // map.duration kept. nil without energyStarts.
    static func fromMap(_ map: SongMap) -> BeatGrid? {
        guard let starts = map.energyStarts, starts.count >= 2, let barLength = medianGap(starts) else { return nil }
        var beats: [Double] = []
        for (i, start) in starts.enumerated() {
            let end = i + 1 < starts.count ? starts[i + 1] : start + barLength
            let step = (end - start) / 4
            for k in 0..<4 {
                let t = start + Double(k) * step
                if t < map.duration { beats.append(t) }
            }
        }
        return BeatGrid(beats: beats, downbeats: starts.filter { $0 < map.duration }).sanitized()
    }

    // An even grid for fake mode: a beat every 60/bpm s from `offset` while below `duration`, every 4th a bar line.
    static func even(bpm: Double, duration: Double, offset: Double = 0) -> BeatGrid {
        guard bpm > 0, bpm.isFinite, duration.isFinite else { return BeatGrid(beats: [], downbeats: []) }
        let step = 60 / bpm
        var beats: [Double] = []
        var downbeats: [Double] = []
        var i = 0
        while true {
            let t = offset + Double(i) * step
            if t >= duration { break }
            beats.append(t)
            if i % 4 == 0 { downbeats.append(t) }
            i += 1
        }
        return BeatGrid(beats: beats, downbeats: downbeats)
    }

    // MARK: helpers

    static func lastIndex(in list: [Double], atOrBefore t: Double) -> Int? {
        guard t.isFinite, let first = list.first, t >= first else { return nil }
        var lo = 0, hi = list.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if list[mid] <= t { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    // Median distance between neighbours; nil with fewer than 2 entries.
    static func medianGap(_ list: [Double]) -> Double? {
        guard list.count >= 2 else { return nil }
        let gaps = zip(list, list.dropFirst()).map { $1 - $0 }.sorted()
        let m = gaps.count / 2
        return gaps.count % 2 == 1 ? gaps[m] : (gaps[m - 1] + gaps[m]) / 2
    }

    private static func shift(in list: [Double], from t: Double, by n: Int) -> Double? {
        guard let i = lastIndex(in: list, atOrBefore: t), let median = medianGap(list) else { return nil }
        let length = i + 1 < list.count ? list[i + 1] - list[i] : median
        let fraction = length > 0 ? min(max((t - list[i]) / length, 0), 0.999) : 0
        let k = i + n
        guard k >= 0, k < list.count else { return nil }
        let targetLength = k + 1 < list.count ? list[k + 1] - list[k] : median
        return list[k] + fraction * targetLength
    }
}
