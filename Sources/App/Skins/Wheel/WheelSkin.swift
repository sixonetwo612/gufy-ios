import SwiftUI

// Look: Wheel (mockups: gufy_ios-next docs/design/round3/4-wheel, SPEC.md and out/4-wheel-sheet.png).
// A glass ring that the thumb turns, each era's pendant riding on it. The three screens live in
// WheelNowPlaying.swift, WheelAlbum.swift and WheelHome.swift; shared bits are in WheelParts.swift.
struct WheelSkin: SkinScreens {
    static let skin = LookSkin.wheel

    func nowPlaying(_ model: NowPlayingScreenModel) -> some View { WheelNowPlayingView(model: model) }
    func album(_ model: AlbumScreenModel) -> some View { WheelAlbumView(model: model) }
    func home(_ model: HomeScreenModel) -> some View { WheelHomeView(model: model) }
}
