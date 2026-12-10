import Foundation

// Batch 9e (Album story mode): remembers the album being played as a story and which card shows.
// TODO(B3): stub.
@MainActor
final class StoryModel: ObservableObject {
    static let shared = StoryModel()

    @Published private(set) var albumKey: String?
    @Published var card: StoryCard?

    // Plays `album` from its first song as a story.
    func start(album: Album, player: PlayerModel) {
        // TODO(B3)
    }

    func stop() {
        albumKey = nil
        card = nil
    }
}
