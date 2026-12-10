import SwiftUI

// Batch 9e (Album story mode): "Play as a story" under an album's Play and Shuffle. TODO(B3): stub.
// Shown only when Batch9Keys.albumStory is on.
struct StoryPlayRow: View {
    @EnvironmentObject private var player: PlayerModel
    @AppStorage(Batch9Keys.albumStory) private var albumStory = Batch9Keys.albumStoryDefault
    let album: Album

    var body: some View {
        VStack {}
    }
}
