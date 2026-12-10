import Foundation

// Batch 9e (Step tempo): fitting songs to the walking or running step rate. Pure; pinned by StepTempoTests.
enum StepTempo {
    static let fitGap = 0.06      // a song fits when its tempo is within 6% of the step rate
    static let repickGap = 0.08   // the upcoming songs are picked again when the step rate moved more than 8%
    static let minSPM = 60.0
    static let maxSPM = 240.0

    // CMPedometer's currentCadence (steps per second) to steps per minute. nil, not finite, or a result
    // outside minSPM...maxSPM -> nil. 2.8 -> 168; 0.5 -> nil (30); 4.1 -> nil (246).
    static func stepsPerMinute(cadence: Double?) -> Double? {
        guard let cadence = cadence, cadence.isFinite else { return nil }
        let spm = cadence * 60
        guard spm.isFinite, spm >= minSPM, spm <= maxSPM else { return nil }
        return spm
    }

    // Take the last 5 readings, drop the non-finite ones; fewer than 3 left -> nil, else their median
    // (an even count averages the middle two). [.nan, 160, 170, 165, .nan] -> 165;
    // [1, 2, 3, .nan, .nan, 160, .nan] -> nil (the last five hold only 2 finite readings). [160, 170, 165] -> 165; [160, 170] -> nil;
    // [100, 160, 170, 165, 168, 300] -> 168 (last five); [160, 170, 165, 168] -> 166.5.
    static func smoothed(_ readings: [Double]) -> Double? {
        let finite = readings.suffix(5).filter { $0.isFinite }
        guard finite.count >= 3 else { return nil }
        let sorted = finite.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 1 { return sorted[mid] }
        return (sorted[mid - 1] + sorted[mid]) / 2
    }

    // How far a song's tempo is from the step rate, as a share of the rate: min over the candidate
    // tempos c of |c - spm| / spm. Candidates: bpm, bpm * 2 (a slow song, two steps a beat) and,
    // only when halfTime, bpm / 2 (a fast song, a step every other beat).
    // nil when bpm is nil, not finite or <= 0, or spm <= 0.
    // (84, 168, true) -> 0; (170, 168, true) -> 2/168; (336, 168, true) -> 0; (336, 168, false) -> 168/168 = 1.0;
    // (120, 168, true) -> 48/168.
    static func gap(bpm: Double?, spm: Double, halfTime: Bool) -> Double? {
        guard let bpm = bpm, bpm.isFinite, bpm > 0, spm > 0, spm.isFinite else { return nil }
        var tempos = [bpm, bpm * 2]
        if halfTime { tempos.append(bpm / 2) }
        return tempos.map { abs($0 - spm) / spm }.min()
    }

    // Songs that fit: gap <= fitGap, Track.key not in `avoid`, sorted by gap (smallest first; equal gaps
    // keep the input order), at most `count`. Candidates are (track, bpm) pairs.
    static func pick(_ candidates: [(track: Track, bpm: Double?)], spm: Double, halfTime: Bool,
                     avoid: Set<String>, count: Int) -> [Track] {
        guard count > 0 else { return [] }
        // Keep the input position so equal gaps stay in input order.
        var fits: [(index: Int, gap: Double, track: Track)] = []
        for (index, item) in candidates.enumerated() {
            if avoid.contains(item.track.key) { continue }
            guard let g = gap(bpm: item.bpm, spm: spm, halfTime: halfTime), g <= fitGap else { continue }
            fits.append((index: index, gap: g, track: item.track))
        }
        fits.sort { a, b in
            if a.gap != b.gap { return a.gap < b.gap }
            return a.index < b.index
        }
        return fits.prefix(count).map { $0.track }
    }

    // True when |new - old| / old > repickGap; false when old <= 0 or either is not finite.
    // (168, 182) -> true (8.3%); (168, 180) -> false (7.1%).
    static func shouldRepick(old: Double, new: Double) -> Bool {
        guard old > 0, old.isFinite, new.isFinite else { return false }
        return abs(new - old) / old > repickGap
    }
}
