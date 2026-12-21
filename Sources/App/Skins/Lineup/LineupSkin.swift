import SwiftUI

// Look: Lineup. A screen of nothing but the era name logos, in a row like a festival bill.
// Mockups: gufy_ios-next docs/design/round3/7-lineup. Contract: SkinScreens.swift, SkinModels.swift.
// The screens live in LineupNowPlaying.swift, LineupAlbum.swift and LineupHome.swift; shared parts in LineupParts.swift.
struct LineupSkin: SkinScreens {
    static let skin = LookSkin.lineup

    // STUB (contract commit): replaced by LineupNowPlayingView / LineupAlbumView / LineupHomeView.
    func nowPlaying(_ model: NowPlayingScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
    func album(_ model: AlbumScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
    func home(_ model: HomeScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
}
