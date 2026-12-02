import SwiftUI

// Song info: tempo, key, an energy chart with the sections and singing marked, and where the
// intro ends and the outro starts. Tap the chart to jump there. Opened from Now Playing ("info.circle").
struct SongInfoSheet: View {
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var info: SongInfoModel

    var body: some View {
        // TODO(builder-B)
        NavigationStack {
            Text("Song info")
                .accessibilityIdentifier("songInfoSheet")
                .navigationTitle("Song info")
        }
    }
}
