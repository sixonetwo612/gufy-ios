import SwiftUI

// Look: Halo. The cover with a light around its edge that follows the song.
// Mockups: gufy_ios-next docs/design/round3/13-halo. Contract: SkinScreens.swift, SkinModels.swift.
// The screens live in HaloNowPlaying.swift, HaloAlbum.swift and HaloHome.swift; shared parts in HaloParts.swift.
struct HaloSkin: SkinScreens {
    static let skin = LookSkin.halo

    // STUB (contract commit): replaced by HaloNowPlayingView / HaloAlbumView / HaloHomeView.
    func nowPlaying(_ model: NowPlayingScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
    func album(_ model: AlbumScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
    func home(_ model: HomeScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
}
