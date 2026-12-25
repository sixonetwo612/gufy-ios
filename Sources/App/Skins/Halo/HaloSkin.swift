import SwiftUI

// Look: Halo. The art fills the phone and the music is a ring of light round its edge.
// Mockups: gufy_ios-next docs/design/round3/13-halo. Contract: SkinScreens.swift, SkinModels.swift.
// The screens live in HaloNowPlaying.swift, HaloAlbum.swift and HaloHome.swift; shared parts in HaloParts.swift.
struct HaloSkin: SkinScreens {
    static let skin = LookSkin.halo

    func nowPlaying(_ model: NowPlayingScreenModel) -> some View { HaloNowPlayingView(model: model) }
    func album(_ model: AlbumScreenModel) -> some View { HaloAlbumView(model: model) }
    func home(_ model: HomeScreenModel) -> some View { HaloHomeView(model: model) }
}
