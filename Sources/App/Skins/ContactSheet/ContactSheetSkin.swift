import SwiftUI

// Look: Contact sheet. Every cover of the era on one photo contact sheet, the one playing circled.
// Mockups: gufy_ios-next docs/design/round3/6-contact. Contract: SkinScreens.swift, SkinModels.swift.
// The screens live in ContactSheetNowPlaying.swift, ContactSheetAlbum.swift and ContactSheetHome.swift; shared parts in ContactSheetParts.swift.
struct ContactSheetSkin: SkinScreens {
    static let skin = LookSkin.contactSheet

    // STUB (contract commit): replaced by ContactSheetNowPlayingView / ContactSheetAlbumView / ContactSheetHomeView.
    func nowPlaying(_ model: NowPlayingScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
    func album(_ model: AlbumScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
    func home(_ model: HomeScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
}
