import SwiftUI

// Batch 9e (Album story mode): "Play as a story" under an album's Play and Shuffle.
// Shown only when Batch9Keys.albumStory is on.
struct StoryPlayRow: View {
    @EnvironmentObject private var player: PlayerModel
    @AppStorage(Batch9Keys.albumStory) private var albumStory = Batch9Keys.albumStoryDefault
    let album: Album

    var body: some View {
        VStack {
            if albumStory && !album.tracks.isEmpty {
                Button {
                    StoryModel.shared.start(album: album, player: player)
                } label: {
                    Label("Play as a story", systemImage: "book")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(VelvetPillStyle(filled: false))
                .accessibilityIdentifier("storyPlayButton")
                .padding(.top, 8)
            }
        }
    }
}
