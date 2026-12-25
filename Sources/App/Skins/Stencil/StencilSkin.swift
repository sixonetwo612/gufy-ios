import SwiftUI

// Look: Stencil. The era's name logo cut out of the scene art, the art showing through the letters.
// Mockups: gufy_ios-next docs/design/round3/12-stencil. Contract: SkinScreens.swift, SkinModels.swift.
// The screens live in StencilNowPlaying.swift, StencilAlbum.swift and StencilHome.swift; shared parts in StencilParts.swift.
struct StencilSkin: SkinScreens {
    static let skin = LookSkin.stencil

    func nowPlaying(_ model: NowPlayingScreenModel) -> some View { StencilNowPlayingView(model: model) }
    func album(_ model: AlbumScreenModel) -> some View { StencilAlbumView(model: model) }
    func home(_ model: HomeScreenModel) -> some View { StencilHomeView(model: model) }
}
