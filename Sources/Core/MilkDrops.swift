import Foundation

// "Change look on the drop": the full-screen visualizer moves to another look when the music drops.
// Drops come from the Gufy server's song map (sections + energy per bar); no map, no drops (then the
// look changes on its timer as before). Pure functions.
enum MilkDrops {
    static let settingKey = "milk.changeOnDrop"   // Bool, default true
    static let bars = 4                            // bars compared before and after a section start
    static let loudEnough = 0.6                    // the energy after must be at least this
    static let jump = 0.2                          // and at least this much above the energy before

    // The section starts where the music jumps up, in seconds, ascending.
    // Bars are spread evenly: bar length = duration / energy.count; a section start s falls on bar
    // b = round(s / barLength). before = mean of bars b-4 ..< b (fewer at the start; none -> not a drop),
    // after = mean of bars b ..< b+4 (fewer at the end; none -> not a drop).
    // Drop when after >= 0.6 and after - before >= 0.2. The first section (start <= 0) is never a drop.
    // Example: duration 64, 16 bars [.3 x8, .9 x4, .5 x4], sections [0, 16, 32, 48] -> [32].
    static func times(in map: SongMap) -> [Double] {
        guard let starts = map.sections, let energy = map.energy, !energy.isEmpty,
              map.duration > 0 else { return [] }
        let barLength = map.duration / Double(energy.count)
        var found: [Double] = []
        for start in starts.sorted() where start > 0 && start < map.duration {
            let bar = Int((start / barLength).rounded())
            guard bar >= 1, bar < energy.count else { continue }
            let before = energy[max(0, bar - bars)..<bar]
            let after = energy[bar..<min(energy.count, bar + bars)]
            let beforeMean = before.reduce(0, +) / Double(before.count)
            let afterMean = after.reduce(0, +) / Double(after.count)
            if afterMean >= loudEnough && afterMean - beforeMean >= jump && found.last != start {
                found.append(start)
            }
        }
        return found
    }
}

// Says once when playback crosses a drop. A jump (seek) back, or forward by more than 2 s, crosses nothing.
struct MilkDropWatch {
    private(set) var drops: [Double] = []
    private var last: Double?

    init(drops: [Double] = []) { self.drops = drops }

    // A new song (or a new map): forget where we were.
    mutating func reset(drops: [Double]) {
        self.drops = drops
        last = nil
    }

    // Playback is at `time` now. True when a drop d has previous < d <= time.
    // The first call after init or reset only notes the time. Example: drops [32]: 31.9 -> false,
    // 32.0 -> true, 32.1 -> false; after reset, 10 -> false, 40 (a seek) -> false.
    mutating func update(time: Double) -> Bool {
        defer { last = time }
        guard let previous = last, time >= previous, time - previous <= 2 else { return false }
        return drops.contains { previous < $0 && $0 <= time }
    }
}
