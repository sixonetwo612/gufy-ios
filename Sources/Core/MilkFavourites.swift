import Foundation

// Favourite looks for the full-screen visualizer: a star on each look, and "Shuffle favourites".
// Looks are kept by name (MilkPresets.all[i].name), in the order they were starred.
enum MilkFavourites {
    static let key = "milk.favourites"               // [String] of look names
    static let shuffleFavouritesValue = "favourites" // stored in `milk.preset` for Shuffle favourites

    // Saved names cleaned: unknown names and repeats dropped, order kept.
    static func clean(_ saved: [String], names: [String]) -> [String] {
        var seen = Set<String>()
        let known = Set(names)
        return saved.filter { known.contains($0) && seen.insert($0).inserted }
    }

    // Starring a look adds it at the end; starring it again removes it.
    static func toggled(_ favourites: [String], name: String) -> [String] {
        favourites.contains(name) ? favourites.filter { $0 != name } : favourites + [name]
    }

    // The looks Shuffle may pick from (indices into `names`, ascending). Favourites only: the starred
    // looks, but all looks when fewer than 2 are starred (nothing to shuffle between).
    // Example: names [a, b, c, d], favourites [d, b]: only -> [1, 3]; favourites [b]: only -> [0, 1, 2, 3].
    static func shufflePool(names: [String], favourites: [String], favouritesOnly: Bool) -> [Int] {
        let all = Array(names.indices)
        guard favouritesOnly else { return all }
        let starred = Set(favourites)
        let pool = all.filter { starred.contains(names[$0]) }
        return pool.count >= 2 ? pool : all
    }
}
