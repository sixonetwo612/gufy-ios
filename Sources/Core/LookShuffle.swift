import Foundation

// "Shuffle looks" (swap screen, Settings > Looks): a new look each time another album starts playing.
// Pure rules, pinned by LookShuffleTests; LookStore.rollSkin applies a pick, LookShuffleWatcher decides when.
//
// Rules that must always hold:
// - never the same look twice in a row, and only looks with views (LookSkin.isBuilt), never Classic;
// - an era paired to a look ("Look follows the era") keeps it: no roll;
// - the first album after a launch does not roll (the look you left is the look you come back to);
// - a look picked by hand stays until another album starts.
enum LookShuffle {
    /// The looks it picks from, in the mockups' order: today all 13 [.sandwich, .chain, .jewelCase, .wheel, .titleCard,
    /// .contactSheet, .lineup, .time, .roster, .xray, .pocket, .stencil, .halo].
    static let pool: [LookSkin] = LookSkin.looks.filter(\.isBuilt)

    /// The next look. `roll` is 0..<1 and picks evenly from the pool without `current`; out of range is clamped.
    /// Examples: after .chain (choices sandwich, case, wheel): 0 -> .sandwich, 0.34 -> .jewelCase, 0.99 -> .wheel;
    /// after .classic (all four): 0 -> .sandwich, 0.5 -> .jewelCase; after .chain, 1 -> .wheel; after .chain, -1 -> .sandwich.
    static func next(after current: LookSkin, roll: Double) -> LookSkin {
        let choices = pool.filter { $0 != current }
        guard !choices.isEmpty else { return current }
        let clamped = min(max(roll, 0), 1)
        return choices[min(choices.count - 1, Int(clamped * Double(choices.count)))]
    }

    /// Whether the album now playing gets a new look. `last` is the album that played before (nil = none yet
    /// since launch), `now` the one playing (nil = nothing). `eraHasLook`: this era is paired to a look.
    /// Examples: (on, "a", "b", follow off, _) -> true; same album -> false; last nil -> false; now nil -> false;
    /// off -> false; follow on and paired -> false; follow on, not paired -> true; follow off, paired -> true.
    static func shouldRoll(on: Bool, last: String?, now: String?, followEra: Bool, eraHasLook: Bool) -> Bool {
        guard on, let last = last, let now = now, last != now else { return false }
        return !(followEra && eraHasLook)
    }
}
