import SwiftUI

// Look: Title card. The song as a film title over the era scene, the name logo as the title card.
// Mockups: gufy_ios-next docs/design/round3/5-titlecard. Contract: SkinScreens.swift, SkinModels.swift.
// The screens live in TitleCardNowPlaying.swift, TitleCardAlbum.swift and TitleCardHome.swift; shared parts in TitleCardParts.swift.
// Not built: "Director's cut" (no model field for the original versions) and the credits roll at song end (motion).
struct TitleCardSkin: SkinScreens {
    static let skin = LookSkin.titleCard

    func nowPlaying(_ model: NowPlayingScreenModel) -> some View { TitleCardNowPlayingView(model: model) }
    func album(_ model: AlbumScreenModel) -> some View { TitleCardAlbumView(model: model) }
    func home(_ model: HomeScreenModel) -> some View { TitleCardHomeView(model: model) }
}
