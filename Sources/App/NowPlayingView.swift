import SwiftUI

// The full player: cover, title, progress bar, buttons, shuffle and repeat.
struct NowPlayingView: View {
    @EnvironmentObject private var player: PlayerModel
    @Environment(\.dismiss) private var dismiss
    @State private var showQueue = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if let track = player.currentTrack {
                    CoverView(thumb: track.thumb, title: track.album, pixels: 600, corner: 12)
                        .frame(maxWidth: 300)
                        .shadow(radius: 8)
                        .padding(.top, 8)
                    VStack(spacing: 4) {
                        Text(track.title)
                            .font(.title3)
                            .fontWeight(.bold)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("nowPlayingTitle")
                        Text(track.shownArtist)
                            .font(.headline)
                            .foregroundColor(.accentColor)
                        Text(track.album)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    ProgressBar()
                    controls
                    if let message = player.errorMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                } else {
                    Text("Nothing is playing.")
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .navigationTitle("Now Playing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("nowPlayingDone")
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: { showQueue = true }) {
                        Image(systemName: "list.bullet")
                    }
                    .accessibilityLabel("Queue")
                    .accessibilityIdentifier("queueButton")
                }
            }
            .sheet(isPresented: $showQueue) {
                QueueView()
                    .environmentObject(player)
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 16) {
            HStack(spacing: 36) {
                Button(action: { player.previous() }) {
                    Image(systemName: "backward.fill").font(.title)
                }
                .accessibilityLabel("Previous song")
                .accessibilityIdentifier("previousButton")
                Button(action: { player.togglePlayPause() }) {
                    Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 64))
                }
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                .accessibilityIdentifier("playPauseButton")
                Button(action: { player.next() }) {
                    Image(systemName: "forward.fill").font(.title)
                }
                .disabled(!player.queue.canGoNext)
                .accessibilityLabel("Next song")
                .accessibilityIdentifier("nextButton")
            }
            HStack(spacing: 48) {
                Button(action: { player.toggleShuffle() }) {
                    Image(systemName: "shuffle")
                        .foregroundColor(player.queue.isShuffled ? .accentColor : .secondary)
                }
                .accessibilityLabel(player.queue.isShuffled ? "Shuffle on" : "Shuffle off")
                .accessibilityIdentifier("shuffleButton")
                Button(action: { player.cycleRepeat() }) {
                    Image(systemName: player.queue.repeatMode == .one ? "repeat.1" : "repeat")
                        .foregroundColor(player.queue.repeatMode == .off ? .secondary : .accentColor)
                }
                .accessibilityLabel("Repeat \(repeatWord)")
                .accessibilityIdentifier("repeatButton")
            }
            .font(.title3)
        }
    }

    private var repeatWord: String {
        switch player.queue.repeatMode {
        case .off: return "off"
        case .all: return "all"
        case .one: return "one"
        }
    }
}

// The progress bar. It redraws twice a second, but only while it is on screen and the
// music is playing; paused or hidden, nothing ticks (saves battery).
private struct ProgressBar: View {
    @EnvironmentObject private var player: PlayerModel
    @State private var dragging = false
    @State private var dragValue = 0.0

    var body: some View {
        VStack(spacing: 2) {
            TimelineView(.animation(minimumInterval: 0.5, paused: !player.isPlaying)) { _ in
                let total = max(player.duration, 1)
                let now = dragging ? dragValue : min(player.elapsed(), total)
                VStack(spacing: 2) {
                    Slider(
                        value: Binding(get: { now }, set: { dragValue = $0 }),
                        in: 0...total,
                        onEditingChanged: { editing in
                            if editing {
                                dragging = true
                                dragValue = player.elapsed()
                            } else {
                                player.seek(to: dragValue)
                                dragging = false
                            }
                        }
                    )
                    .accessibilityIdentifier("progressSlider")
                    HStack {
                        Text(Format.duration(ms: Int(now * 1000)))
                        Spacer()
                        Text("-" + Format.duration(ms: Int(max(total - now, 0) * 1000)))
                    }
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundColor(.secondary)
                }
            }
        }
    }
}
