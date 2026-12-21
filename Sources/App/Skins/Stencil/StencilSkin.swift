import SwiftUI

// Look: Stencil. The era's name logo cut out of the scene art, the art showing through the letters.
// Mockups: gufy_ios-next docs/design/round3/12-stencil. Contract: SkinScreens.swift, SkinModels.swift.
// The screens live in StencilNowPlaying.swift, StencilAlbum.swift and StencilHome.swift; shared parts in StencilParts.swift.
struct StencilSkin: SkinScreens {
    static let skin = LookSkin.stencil

    // STUB (contract commit): replaced by StencilNowPlayingView / StencilAlbumView / StencilHomeView.
    func nowPlaying(_ model: NowPlayingScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
    func album(_ model: AlbumScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
    func home(_ model: HomeScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
}
