import Foundation

// Batch 5: "Smooth order" for the queue. Uses only PlayerModel's own non-private functions.
extension PlayerModel {
    enum SmoothOutcome: Equatable {
        case applied        // the next-up songs are in a smoother order
        case alreadySmooth  // nothing would get better
        case notEnough      // fewer than 2 next-up songs have traits
        case queueChanged   // the queue changed while the order was worked out; nothing was done
    }

    // Puts the next-up songs in a smoother order (MixOrder.smoothOrder, worked out off the main thread).
    // A successful change can be undone from the Undo banner.
    func smoothUpcoming(store: TraitsStore) async -> SmoothOutcome {
        let before = queue.upcoming.map { $0.id }
        let snapshot = store.snapshot
        let songs = queue.upcoming.map { snapshot.traits(for: $0.track) }
        guard songs.compactMap({ $0 }).count >= 2 else { return .notEnough }
        let anchor = currentTrack.flatMap { snapshot.traits(for: $0) }
        let order = await Task.detached(priority: .userInitiated) {
            MixOrder.smoothOrder(anchor: anchor, songs: songs)
        }.value
        guard queue.upcoming.map({ $0.id }) == before else { return .queueChanged }
        var plan = queue
        guard plan.reorderUpcoming(order) else { return .alreadySmooth }
        applyUpcomingOrder(plan.upcoming.map { $0.id })
        UndoCenter.shared.offer("Smooth order") { [weak self] in self?.applyUpcomingOrder(before) }
        return .applied
    }

    // Brings the next-up songs into the order of these queue ids (what PlayQueue.reorderUpcoming does),
    // using the player's own move, so the playing song, the played songs and the shuffle state stay as they are.
    // Ids no longer in the queue are skipped; songs not named stay after the named ones, in their order.
    func applyUpcomingOrder(_ wanted: [Int]) {
        let present = Set(queue.upcoming.map { $0.id })
        var target = wanted.filter { present.contains($0) }
        let named = Set(target)
        target += queue.upcoming.map { $0.id }.filter { !named.contains($0) }
        for (place, id) in target.enumerated() {
            guard let now = queue.upcoming.firstIndex(where: { $0.id == id }), now != place else { continue }
            moveUpcoming(fromOffsets: IndexSet(integer: now), toOffset: place)
        }
    }
}
