import SwiftUI

// The song title and artist (and, on the TV, a small cover) that show for a few seconds
// at each new song and then fade away. Used by the screensaver and the TV screen.
struct SongCaption: View {
    @EnvironmentObject private var player: PlayerModel
    let showCover: Bool
    let visibleSeconds: Double
    let brightness: Double      // 1 = full white; the screensaver uses less
    let unit: CGFloat           // 1 on a phone; bigger on a TV
    @State private var shown = false

    var body: some View {
        HStack(spacing: 14 * unit) {
            if showCover, let track = player.currentTrack {
                CoverView(thumb: track.thumb, title: track.title, pixels: 300, corner: 8 * unit)
                    .frame(width: 72 * unit, height: 72 * unit)
            }
            VStack(alignment: showCover ? .leading : .center, spacing: 2 * unit) {
                Text(player.currentTrack?.title ?? "")
                    .font(.system(size: 20 * unit, weight: .semibold))
                    .lineLimit(1)
                Text(artist)
                    .font(.system(size: 15 * unit))
                    .lineLimit(1)
                    .opacity(0.8)
            }
        }
        .foregroundStyle(.white.opacity(brightness))
        .shadow(radius: 4)
        .padding(.horizontal, 20 * unit)
        .opacity(shown ? 1 : 0)
        .accessibilityIdentifier("screensaverCaption")
        // Restarts at every new song: show, wait, fade out.
        .task(id: player.currentTrack?.key ?? "") {
            withAnimation(.easeIn(duration: 0.5)) { shown = true }
            try? await Task.sleep(nanoseconds: UInt64(visibleSeconds * 1_000_000_000))
            if Task.isCancelled { return }
            withAnimation(.easeOut(duration: 1.2)) { shown = false }
        }
    }

    private var artist: String {
        guard let track = player.currentTrack else { return "" }
        return track.trackArtist.isEmpty ? track.artist : track.trackArtist
    }
}
