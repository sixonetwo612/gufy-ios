import SwiftUI

// Look: Title card. The song as a film title over the era scene, the name logo as the title card.
// Mockups: gufy_ios-next docs/design/round3/5-titlecard. Contract: SkinScreens.swift, SkinModels.swift.
// The screens live in TitleCardNowPlaying.swift, TitleCardAlbum.swift and TitleCardHome.swift; shared parts in TitleCardParts.swift.
struct TitleCardSkin: SkinScreens {
    static let skin = LookSkin.titleCard

    // STUB (contract commit): replaced by TitleCardNowPlayingView / TitleCardAlbumView / TitleCardHomeView.
    func nowPlaying(_ model: NowPlayingScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
    func album(_ model: AlbumScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
    func home(_ model: HomeScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
}
