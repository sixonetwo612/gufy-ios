import SwiftUI

// Look: Time. The eras on a timeline: years down a rail, the playing song as a lit dot on its date.
// Mockups: gufy_ios-next docs/design/round3/8-time. Contract: SkinScreens.swift, SkinModels.swift, Core/TrackerFacts.swift.
// The screens live in TimeNowPlaying.swift, TimeAlbum.swift and TimeHome.swift; shared parts in TimeParts.swift.
struct TimeSkin: SkinScreens {
    static let skin = LookSkin.time

    // STUB (contract commit): replaced by TimeNowPlayingView / TimeAlbumView / TimeHomeView.
    func nowPlaying(_ model: NowPlayingScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
    func album(_ model: AlbumScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
    func home(_ model: HomeScreenModel) -> some View { SkinClassicPlaceholder(skin: Self.skin) }
}
