import Foundation

// What the Settings "Preset" choice means for the full-screen visualizer: one fixed look, Shuffle (all
// looks) or Shuffle favourites (only the starred looks). Pure, so it can be tested.
enum MilkChoice: Equatable {
    case shuffle
    case shuffleFavourites
    case fixed(Int)

    // A saved `milk.preset` value. "shuffle" and "favourites" are the two shuffles; a look's name is that
    // look; anything unknown (a look that was removed) means Shuffle.
    static func from(saved: String, names: [String]) -> MilkChoice {
        if saved == MilkFavourites.shuffleFavouritesValue { return .shuffleFavourites }
        if let index = MilkShow.fixedPreset(saved: saved, names: names) { return .fixed(index) }
        return .shuffle
    }

    // True for both shuffles: the look changes by itself (on the timer, and on the drop when asked).
    var isShuffling: Bool {
        if case .fixed = self { return false }
        return true
    }

    var fixedIndex: Int? {
        if case .fixed(let index) = self { return index }
        return nil
    }
}
