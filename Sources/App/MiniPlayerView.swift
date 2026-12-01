import SwiftUI

// The small player bar above the tab bar. Tap it to open the Now Playing screen.
struct MiniPlayerView: View {
    @EnvironmentObject private var player: PlayerModel
    @State private var showNowPlaying = false

    var body: some View {
        if let track = player.currentTrack {
            HStack(spacing: 12) {
                Button(action: { showNowPlaying = true }) {
                    HStack(spacing: 12) {
                        CoverView(thumb: track.thumb, title: track.album, pixels: 150, corner: 6)
                            .frame(width: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .lineLimit(1)
                                .accessibilityIdentifier("miniPlayerTitle")
                            Text(track.shownArtist)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("miniPlayerOpen")

                Button(action: { player.togglePlayPause() }) {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                .accessibilityIdentifier("miniPlayPause")

                Button(action: { player.next() }) {
                    Image(systemName: "forward.fill")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                }
                .disabled(!player.queue.canGoNext)
                .accessibilityLabel("Next song")
                .accessibilityIdentifier("miniNext")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("miniPlayer")
            .sheet(isPresented: $showNowPlaying) {
                NowPlayingView()
                    .environmentObject(player)
            }
        }
    }
}

extension View {
    // Puts the mini player above the tab bar (shown only while a song is loaded).
    func miniPlayerInset() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            MiniPlayerView()
        }
    }
}
