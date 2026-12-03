import Foundation

extension ListeningModel {
    // Likes the song if it is not liked yet; never unlikes. Used by the double tap on the cover.
    // Returns true when this call liked it.
    @discardableResult
    func likeIfNeeded(_ track: Track) -> Bool {
        guard !isLiked(track) else { return false }
        toggleLike(track)
        return true
    }
}
