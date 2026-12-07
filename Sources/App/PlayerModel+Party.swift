import Foundation

// Batch 5b: what a party does to the queue. The order change itself is `setUpcomingOrder` (in PlayerModel.swift, one reorder plus the
// follow-up work); the decisions are PartyPlan's. This file only carries them out.
extension PlayerModel {
    // Carries out one look's `PartyPlan.Changes`: the songs to add go in with ONE insertNext call (in party order, straight after the
    // playing song), and the dropped party songs' places (looked up in `placed`: party id -> place id) come out in one call.
    // Returns party id -> new place id for the songs added. A song `tracks` cannot find is skipped.
    func applyParty(_ changes: PartyPlan.Changes, tracks: (String) -> Track?, placed: [Int: Int] = [:]) -> [Int: Int] {
        let gone = changes.drop.compactMap { placed[$0] }
        if !gone.isEmpty { removeFromQueue(ids: gone) }
        let wanted = changes.add.compactMap { item in tracks(item.key).map { (item, $0) } }
        guard !wanted.isEmpty else { return [:] }
        let ids = playNext(wanted.map { $0.1 })
        // With nothing playing, playNext starts the songs as the whole queue: the new places are the last ones.
        let fresh = ids.suffix(wanted.count)
        guard fresh.count == wanted.count else { return [:] }
        var made: [Int: Int] = [:]
        for (pair, place) in zip(wanted, fresh) { made[pair.0.id] = place }
        return made
    }
}
