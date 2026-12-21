import SwiftUI

// Look: X-ray. See through the song: its versions stacked behind the cover, each with the tracker's leak facts.
// Mockups: gufy_ios-next docs/design/round3/10-xray. Contract: SkinScreens.swift, SkinModels.swift, Core/TrackerFacts.swift.
// The screens live in XrayNowPlaying.swift, XrayAlbum.swift and XrayHome.swift; shared parts in XrayParts.swift.
struct XraySkin: SkinScreens {
    static let skin = LookSkin.xray

    // STUB (contract commit): replaced by XrayNowPlayingView / XrayAlbumView / XrayHomeView.
    func nowPlaying(_ model: NowPlayingScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
    func album(_ model: AlbumScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
    func home(_ model: HomeScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
}
