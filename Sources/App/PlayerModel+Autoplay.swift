import Foundation

// Smart next song contract (2026-12-19). Autoplay and the playlist Shuffle button; scoring in Sources/Core/NextSong.swift.
// Keep these signatures: the playlist page (PlaylistViews.swift) calls playSmartShuffled.
extension PlayerModel {
    /// Plays `tracks` in a smart order: the first song is the freshest (not played lately, not skipped, liked),
    /// then each next song is the best fit after the one before (NextSong.order with NextSong.autoplayJitter and a
    /// random seed). With smart shuffle off in Settings it is the plain shuffle (`playShuffled`).
    /// The queue is marked shuffled, so the shuffle button shows on.
    func playSmartShuffled(tracks: [Track]) {
        // TODO(builder-autoplay): build the NextSong pool off the main thread and start the queue in that order.
        playShuffled(tracks: tracks)
    }
}
