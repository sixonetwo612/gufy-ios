import Foundation

// TODO(builder-spotlight): index albums, artists and playlists in Spotlight (see the brief).
@MainActor
final class SpotlightIndexer {
    static let shared = SpotlightIndexer()

    func libraryChanged(_ index: LibraryIndex) {}
}
