import SwiftUI

// Look: Case. A library as a tower of jewel-case spines; each spine carries the album's name logo.
// Mockups: gufy_ios-next docs/design/round3/3-case. Contract: SkinScreens.swift, SkinModels.swift.
// The screens live in CaseNowPlaying.swift, CaseAlbum.swift and CaseHome.swift; shared parts in CaseParts.swift.
struct CaseSkin: SkinScreens {
    static let skin = LookSkin.jewelCase

    func nowPlaying(_ model: NowPlayingScreenModel) -> some View { CaseNowPlayingView(model: model) }
    func album(_ model: AlbumScreenModel) -> some View { CaseAlbumView(model: model) }
    func home(_ model: HomeScreenModel) -> some View { CaseHomeView(model: model) }
}
