import SwiftUI

// Look: Pocket. A modern pocket player: a glass click wheel under a row of covers in 3D.
// Mockups: gufy_ios-next docs/design/round3/11-pocket. Contract: SkinScreens.swift, SkinModels.swift.
// The screens live in PocketNowPlaying.swift, PocketAlbum.swift and PocketHome.swift; shared parts in PocketParts.swift.
struct PocketSkin: SkinScreens {
    static let skin = LookSkin.pocket

    // STUB (contract commit): replaced by PocketNowPlayingView / PocketAlbumView / PocketHomeView.
    func nowPlaying(_ model: NowPlayingScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
    func album(_ model: AlbumScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
    func home(_ model: HomeScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
}
