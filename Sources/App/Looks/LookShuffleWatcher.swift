import SwiftUI

// "Shuffle looks": rolls a new look when another album starts playing. Sits once at the root (MainTabView).
// When to roll is LookShuffle.shouldRoll, which look is LookShuffle.next. It only listens to the song change
// the player already publishes: no timer. The album id decides, not the era title, because art arriving late
// changes the title of the same era.
struct LookShuffleWatcher: ViewModifier {
    @EnvironmentObject private var player: PlayerModel
    @AppStorage(ArtSettings.enabledKey) private var artOn = ArtSettings.enabledDefault
    // The last album that played since launch; a stop in between does not count as a new album.
    @State private var lastAlbum: String?

    func body(content: Content) -> some View {
        let now = player.currentTrack.map { SkinModelFactory.albumID(of: $0) }
        content.onChange(of: now, initial: true) { _, album in
            guard let album = album, let track = player.currentTrack else { return }
            let store = LookStore.shared
            let art = artOn ? ArtStore.shared.album(album: track.album, artist: track.artist) : nil
            let era = SkinModelFactory.eraTitle(album: track.album, art: art)
            if LookShuffle.shouldRoll(on: store.skinShuffle, last: lastAlbum, now: album,
                                      followEra: store.skinFollowsEra,
                                      eraHasLook: store.skinByEra[SkinChoice.eraKey(era)] != nil) {
                store.rollSkin()
            }
            lastAlbum = album
        }
    }
}
