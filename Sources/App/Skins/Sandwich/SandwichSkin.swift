import SwiftUI

// Look: Sandwich (mockups: gufy_ios-next docs/design/round3/1-sandwich, SPEC.md and out/1-sandwich-sheet.png).
// Three real layers per album: the scene, the name logo, the cut-out figure in front.
// The screens live in SandwichNowPlaying / SandwichAlbum / SandwichHome; shared parts in SandwichParts.
struct SandwichSkin: SkinScreens {
    static let skin = LookSkin.sandwich

    func nowPlaying(_ model: NowPlayingScreenModel) -> some View { SandwichNowPlaying(model: model) }
    func album(_ model: AlbumScreenModel) -> some View { SandwichAlbum(model: model) }
    func home(_ model: HomeScreenModel) -> some View { SandwichHome(model: model) }
}
