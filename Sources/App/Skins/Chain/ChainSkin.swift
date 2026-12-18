import SwiftUI

// Look: Chain (mockups: gufy_ios-next docs/design/round3/2-chain). Every era hangs on its chain.
// The screens live in ChainNowPlaying.swift, ChainAlbum.swift and ChainHome.swift.
struct ChainSkin: SkinScreens {
    static let skin = LookSkin.chain

    func nowPlaying(_ model: NowPlayingScreenModel) -> some View { ChainNowPlayingView(model: model) }
    func album(_ model: AlbumScreenModel) -> some View { ChainAlbumView(model: model) }
    func home(_ model: HomeScreenModel) -> some View { ChainHomeView(model: model) }
}
