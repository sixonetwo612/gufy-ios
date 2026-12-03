import Foundation

// Phase 12 batch 1 contract: adding songs to the queue from a swipe, and taking that back (Undo).
// The song lists call these; the playback side fills in the bodies. Keep these signatures.
extension PlayerModel {
    /// Puts `tracks` straight after the song playing now, in the given order.
    /// If nothing is playing, starts playing them from the first one.
    /// Returns the queue ids of the added places, so Undo can take them out again.
    @discardableResult
    func playNext(_ tracks: [Track]) -> [Int] {
        return addToQueue(tracks, next: true)
    }

    /// Puts `tracks` at the end of the queue, in the given order.
    /// If nothing is playing, starts playing them from the first one.
    /// Returns the queue ids of the added places.
    @discardableResult
    func playLast(_ tracks: [Track]) -> [Int] {
        return addToQueue(tracks, next: false)
    }

    /// Takes these queue places out again (used by Undo). Never removes the song playing now.
    func removeFromQueue(ids: [Int]) {
        removeQueuePlaces(ids: ids)
    }
}
