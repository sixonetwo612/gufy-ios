import Foundation

// Batch 9e (Step tempo): fitting songs to the walking or running step rate. Pure; pinned by StepTempoTests.
// TODO(L3): bodies below are stubs; fill them to the doc comments.
enum StepTempo {
    static let fitGap = 0.06      // a song fits when its tempo is within 6% of the step rate
    static let repickGap = 0.08   // the upcoming songs are picked again when the step rate moved more than 8%
    static let minSPM = 60.0
    static let maxSPM = 240.0

    // CMPedometer's currentCadence (steps per second) to steps per minute. nil, not finite, or a result
    // outside minSPM...maxSPM -> nil. 2.8 -> 168; 0.5 -> nil (30); 4.1 -> nil (246).
    static func stepsPerMinute(cadence: Double?) -> Double? {
        nil // TODO(L3)
    }

    // Take the last 5 readings, drop the non-finite ones; fewer than 3 left -> nil, else their median
    // (an even count averages the middle two). [.nan, 160, 170, 165, .nan] -> 165;
    // [1, 2, 3, .nan, .nan, 160, .nan] -> nil (the last five hold only 2 finite readings). [160, 170, 165] -> 165; [160, 170] -> nil;
    // [100, 160, 170, 165, 168, 300] -> 168 (last five); [160, 170, 165, 168] -> 166.5.
    static func smoothed(_ readings: [Double]) -> Double? {
        nil // TODO(L3)
    }

    // How far a song's tempo is from the step rate, as a share of the rate: min over the candidate
    // tempos c of |c - spm| / spm. Candidates: bpm, bpm * 2 (a slow song, two steps a beat) and,
    // only when halfTime, bpm / 2 (a fast song, a step every other beat).
    // nil when bpm is nil, not finite or <= 0, or spm <= 0.
    // (84, 168, true) -> 0; (170, 168, true) -> 2/168; (336, 168, true) -> 0; (336, 168, false) -> 168/168 = 1.0;
    // (120, 168, true) -> 48/168.
    static func gap(bpm: Double?, spm: Double, halfTime: Bool) -> Double? {
        nil // TODO(L3)
    }

    // Songs that fit: gap <= fitGap, Track.key not in `avoid`, sorted by gap (smallest first; equal gaps
    // keep the input order), at most `count`. Candidates are (track, bpm) pairs.
    static func pick(_ candidates: [(track: Track, bpm: Double?)], spm: Double, halfTime: Bool,
                     avoid: Set<String>, count: Int) -> [Track] {
        [] // TODO(L3)
    }

    // True when |new - old| / old > repickGap; false when old <= 0 or either is not finite.
    // (168, 182) -> true (8.3%); (168, 180) -> false (7.1%).
    static func shouldRepick(old: Double, new: Double) -> Bool {
        false // TODO(L3)
    }
}
