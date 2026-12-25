import SwiftUI

// Look: Roster. The artist's cut-out figure for each era, standing over the era's tracker numbers.
// Mockups: gufy_ios-next docs/design/round3/9-roster. Contract: SkinScreens.swift, SkinModels.swift, Core/TrackerFacts.swift.
// The screens live in RosterNowPlaying.swift, RosterAlbum.swift and RosterHome.swift; shared parts in RosterParts.swift.
struct RosterSkin: SkinScreens {
    static let skin = LookSkin.roster

    func nowPlaying(_ model: NowPlayingScreenModel) -> some View { RosterNowPlayingView(model: model) }
    func album(_ model: AlbumScreenModel) -> some View { RosterAlbumView(model: model) }
    func home(_ model: HomeScreenModel) -> some View { RosterHomeView(model: model) }
}
