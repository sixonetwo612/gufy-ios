import SwiftUI

// Looks as themes: builds the three screen models from the app's real state (PlayerModel, ListeningModel,
// AppModel's library, ArtStore, SongInfoModel's song map) and hands them to a skin.
// TODO(wiring): these readers give the samples until the wiring builder fills them in.
//
// Rules that must always hold:
// - The models follow the app live: a new song, play/pause, like, art arriving or "Your art" switched
//   off redraws the skin with no relaunch.
// - Actions do exactly what the classic screens do (same PlayerModel / ListeningModel calls).
// - `era.title` is the album's ArtEra.title when known, else the album title (used for "Look follows the era").

/// Gives `content` the live Now Playing model.
struct WithNowPlayingModel<Content: View>: View {
    var close: () -> Void = {}
    var openSwap: () -> Void = {}
    @ViewBuilder let content: (NowPlayingScreenModel) -> Content

    var body: some View { content(model) }

    private var model: NowPlayingScreenModel {
        var model = NowPlayingScreenModel.sample
        model.actions.close = close
        model.actions.openSwap = openSwap
        return model
    }
}

/// Gives `content` the live model of one album page.
struct WithAlbumModel<Content: View>: View {
    let album: Album
    var back: (() -> Void)? = nil
    @ViewBuilder let content: (AlbumScreenModel) -> Content

    var body: some View {
        content(.sample)
    }
}

/// Gives `content` the live Home model.
struct WithHomeModel<Content: View>: View {
    var openAlbum: (String) -> Void = { _ in }
    var openSearch: () -> Void = {}
    var openSettings: () -> Void = {}
    @ViewBuilder let content: (HomeScreenModel) -> Content

    var body: some View {
        content(.sample)
    }
}
