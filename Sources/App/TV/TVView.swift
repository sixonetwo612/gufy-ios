import SwiftUI

// What the TV shows: Milk at the screen's own size, with the song's title, artist and a small cover
// in a corner for about 8 seconds at each new song. While music is paused the TV goes black and
// nothing is drawn.
struct TVView: View {
    @EnvironmentObject private var player: PlayerModel

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                Color.black
                if player.isPlaying {
                    MilkView()
                }
                SongCaption(showCover: true, visibleSeconds: 8, brightness: 1,
                            unit: max(1, min(geo.size.width, geo.size.height) / 390))
                    .padding(.leading, 20)
                    .padding(.bottom, 24)
                    .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
    }
}
