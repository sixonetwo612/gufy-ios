import SwiftUI

// Batch 9e (Album story mode): the card over Now Playing when a story song starts. TODO(B3): stub.
// Its body can be empty: VStack, not Group, so its .task still runs.
struct StoryOverlay: View {
    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var story = StoryModel.shared

    var body: some View {
        VStack {}
    }
}
