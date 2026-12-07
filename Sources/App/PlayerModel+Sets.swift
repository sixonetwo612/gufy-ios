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
        guard setUpcomingOrder(order) else { return .alreadySmooth }
        UndoCenter.shared.offer("Smooth order") { [weak self] in self?.applyUpcomingOrder(before) }
        return .applied
    }

    // Brings the next-up songs into the order of these queue ids (what PlayQueue.reorderUpcoming does),
    // using one reorder (setUpcomingOrder), so the playing song, the played songs and the shuffle state stay as they are.
    // Ids no longer in the queue are skipped; songs not named stay after the named ones, in their order.
    func applyUpcomingOrder(_ wanted: [Int]) {
        let present = Set(queue.upcoming.map { $0.id })
        var seen = Set<Int>()
        var target = wanted.filter { present.contains($0) && seen.insert($0).inserted }
        let named = Set(target)
        target += queue.upcoming.map { $0.id }.filter { !named.contains($0) }
        // The same change as one reorder: order[i] = where the song that goes to position i is now.
        let now = queue.upcoming.map { $0.id }
        let position = Dictionary(uniqueKeysWithValues: now.enumerated().map { ($1, $0) })
        setUpcomingOrder(target.compactMap { position[$0] })
    }
}
