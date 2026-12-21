import SwiftUI

// Look: Contact sheet. Every cover of the era on one photo contact sheet, the one playing circled.
// Mockups: gufy_ios-next docs/design/round3/6-contact. Contract: SkinScreens.swift, SkinModels.swift.
// The screens live in ContactSheetNowPlaying.swift, ContactSheetAlbum.swift and ContactSheetHome.swift; shared parts in ContactSheetParts.swift.
struct ContactSheetSkin: SkinScreens {
    static let skin = LookSkin.contactSheet

    func nowPlaying(_ model: NowPlayingScreenModel) -> some View { ContactSheetNowPlayingView(model: model) }
    func album(_ model: AlbumScreenModel) -> some View { ContactSheetAlbumView(model: model) }
    func home(_ model: HomeScreenModel) -> some View { ContactSheetHomeView(model: model) }
}
