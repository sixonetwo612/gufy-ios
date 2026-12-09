import Foundation

// Batch 9d: the Song DNA card's numbers and words (pure, no I/O). Pinned by SongDNATests.
enum SongDNAMath {
    // How many points the energy shape has.
    static let shapePoints = 32

    // Builds the card. Each field: the map first, the traits as fallback, nil when neither has it.
    // - bpm: map.tempo.bpm rounded (.toNearestOrAwayFromZero), else traits.bpm rounded.
    // - steady: map.isSteady when map.tempo != nil, else nil.
    // - camelot: map.key.camelot trimmed + uppercased (nil when empty), else SongTraits.camelot(key:) of traits.key.
    // - keyName: Camelot.keyName(camelot) (nil when the code is not on the wheel).
    // - mood: Mood.of(traits) when traits != nil.
    // - energy: mean of the map's energy list (each value clamped to 0...1) when the list is not empty, else traits.energy.
    // - peak: max of the clamped map energy list, nil without one.
    // - shape: shape(clampedEnergy, points: shapePoints) ([] without a map energy list).
    // - shapeWord: shapeWord(shape).
    // Example: map tempo 127.6 steady 0.9, key "8a", energy [0.2, 0.4, 0.6, 0.8]; traits nil
    //   -> bpm 128, steady true, camelot "8A", keyName "A minor", mood nil, energy 0.5, peak 0.8.
    // Example: map nil, traits bpm 99.5 key 21 (A minor) lufs -18 -> bpm 100, steady nil, camelot "8A",
    //   keyName "A minor", energy 0.5, peak nil, shape [], shapeWord nil, mood Mood.of(traits).
    static func make(map: SongMap?, traits: SongTraits?) -> SongDNA {
        // TODO(L1)
        return SongDNA(bpm: nil, steady: nil, keyName: nil, camelot: nil, mood: nil,
                       energy: nil, peak: nil, shape: [], shapeWord: nil)
    }

    // Resamples a list to `points` values. n = values.count. Empty list -> [].
    // Point i averages values[lo..<hi] with lo = i * n / points, hi = (i + 1) * n / points (integer division);
    // when hi <= lo (fewer values than points) point i is values[lo] (lo clamped to n - 1).
    // Examples (points 4): [1, 2, 3, 4, 5, 6, 7, 8] -> [1.5, 3.5, 5.5, 7.5];
    //   [0.2, 0.8] -> [0.2, 0.2, 0.8, 0.8]; [0.5] -> [0.5, 0.5, 0.5, 0.5]; [] -> [].
    static func shape(_ values: [Double], points: Int) -> [Double] {
        // TODO(L1)
        return []
    }

    // One phrase for the energy shape. Empty -> nil. Thirds of the list: a = mean of the first n / 3 values,
    // c = mean of the last n / 3 values, b = mean of the ones between (n = count, integer division; n < 3 -> nil).
    // First rule that fits:
    //   max(shape) - min(shape) < 0.1  -> "Even all the way"
    //   c - a >= 0.15                  -> "Builds up"
    //   a - c >= 0.15                  -> "Winds down"
    //   b - max(a, c) >= 0.1           -> "Peaks in the middle"
    //   otherwise                      -> "Rises and falls"
    // Examples: [0.5, 0.52, 0.55] -> "Even all the way"; [0.1, 0.5, 0.9] -> "Builds up"; [0.9, 0.5, 0.1] -> "Winds down";
    //   [0.2, 0.8, 0.25] -> "Peaks in the middle"; [0.5, 0.2, 0.6] -> "Rises and falls"; [0.4, 0.6] -> nil.
    static func shapeWord(_ shape: [Double]) -> String? {
        // TODO(L1)
        return nil
    }
}
