import Foundation

/// Remembers Home's sorted eras, so a redraw of Home does not sort every album again.
/// Two steps: the eras with nothing playing (once per library or art change), then a copy with the
/// playing one marked (once per change of the playing album).
@MainActor
final class HomeErasCache {
    private struct BaseKey: Equatable {
        var songsID: UUID
        var artRevision: Int
        var artOn: Bool
    }
    private struct Base {
        var id = UUID()
        var eras: [HomeEra]
        var artistName: String
    }
    private struct ShownKey: Equatable {
        var baseID: UUID
        var playingAlbumID: String?
    }
    private struct Shown {
        var erasID = UUID()     // new each time the eras are made again (HomeScreenModel.erasID)
        var eras: [HomeEra]
    }

    private let base = Memo<BaseKey, Base>()
    private let shown = Memo<ShownKey, Shown>()

    nonisolated init() {}

    /// The same eras as SkinModelFactory.homeEras, with their id and the main artist's name.
    func eras(index: LibraryIndex, artRevision: Int, playingAlbumID: String?, artOn: Bool,
              art: (Album) -> ArtAlbum?) -> (eras: [HomeEra], erasID: UUID, artistName: String) {
        let baseKey = BaseKey(songsID: index.songsID, artRevision: artRevision, artOn: artOn)
        let made = base.value(for: baseKey) {
            Base(eras: SkinModelFactory.homeEras(albums: index.albums, playingAlbumID: nil, artOn: artOn, art: art),
                 artistName: SkinModelFactory.mainArtist(index.artists))
        }
        let now = shown.value(for: ShownKey(baseID: made.id, playingAlbumID: playingAlbumID)) {
            var eras = made.eras
            if let at = eras.firstIndex(where: { $0.id == playingAlbumID }) { eras[at].isPlaying = true }
            return Shown(eras: eras)
        }
        return (now.eras, now.erasID, made.artistName)
    }
}
