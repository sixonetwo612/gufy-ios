import SwiftUI

// The full player: glowing cover, title, progress bar, glass transport buttons, shuffle and repeat.
struct NowPlayingView: View {
    @EnvironmentObject private var player: PlayerModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showQueue = false
    @State private var skipTick = 0

    var body: some View {
        let track = player.currentTrack
        CoverTintReader(thumb: track?.thumb, title: track?.album ?? "") { tint in
            screen(track: track, tint: tint)
        }
    }

    private func screen(track: Track?, tint: RGBColor?) -> some View {
        let accent = Velvet.Color.accent(tint)
        return NavigationStack {
            VStack(spacing: 20) {
                if let track = track {
                    CoverView(thumb: track.thumb, title: track.album, pixels: 600, corner: Velvet.Shape.cover)
                        .frame(maxWidth: 300)
                        // The glow: the cover's colour, 15% toward white.
                        .shadow(color: Velvet.Color.glowShadow(tint), radius: 13, x: 0, y: 12)
                        .padding(.top, 8)
                    VStack(spacing: 6) {
                        Text(track.album.uppercased())
                            .font(Velvet.Font.caps)
                            .foregroundColor(Velvet.Color.muted)
                            .lineLimit(1)
                        Text(track.title)
                            .font(Velvet.Font.nowPlayingTitle)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("nowPlayingTitle")
                        Text(track.shownArtist)
                            .font(Velvet.Font.semibold(17, relativeTo: .headline))
                            .foregroundColor(accent)
                    }
                    ProgressBar()
                    controls(accent: accent)
                    if let message = player.errorMessage {
                        Text(message)
                            .font(Velvet.Font.medium(13, relativeTo: .footnote))
                            .foregroundColor(.red)
                    }
                } else {
                    Text("Nothing is playing.")
                        .foregroundColor(Velvet.Color.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .velvetBackground(tint)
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
        .tint(accent)
    }

    private func controls(accent: Color) -> some View {
        VStack(spacing: 20) {
            VelvetGlassGroup(spacing: 24) {
                HStack(spacing: 24) {
                    Button(action: { skipTick += 1; player.previous() }) {
                        Image(systemName: "backward.fill")
                            .font(.title2)
                            .frame(width: 60, height: 60)
                            .modifier(VelvetGlassCircle())
                    }
                    .accessibilityLabel("Previous song")
                    .accessibilityIdentifier("previousButton")
                    Button(action: { player.togglePlayPause() }) {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30))
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                            .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: player.isPlaying)
                            .frame(width: 76, height: 76)
                            .modifier(VelvetGlassCircle())
                    }
                    .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                    .accessibilityIdentifier("playPauseButton")
                    Button(action: { skipTick += 1; player.next() }) {
                        Image(systemName: "forward.fill")
                            .font(.title2)
                            .frame(width: 60, height: 60)
                            .modifier(VelvetGlassCircle())
                    }
                    .disabled(!player.queue.canGoNext)
                    .accessibilityLabel("Next song")
                    .accessibilityIdentifier("nextButton")
                }
                .buttonStyle(.plain)
                .foregroundColor(Velvet.Color.text)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: player.isPlaying)
            .sensoryFeedback(.impact(weight: .light), trigger: skipTick)

            HStack(spacing: 48) {
                Button(action: { player.toggleShuffle() }) {
                    Image(systemName: "shuffle")
                        .foregroundColor(player.queue.isShuffled ? accent : Velvet.Color.muted)
                }
                .accessibilityLabel(player.queue.isShuffled ? "Shuffle on" : "Shuffle off")
                .accessibilityIdentifier("shuffleButton")
                Button(action: { player.cycleRepeat() }) {
                    Image(systemName: player.queue.repeatMode == .one ? "repeat.1" : "repeat")
                        .foregroundColor(player.queue.repeatMode == .off ? Velvet.Color.muted : accent)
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
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .monospacedDigit()
                    .foregroundColor(Velvet.Color.muted)
                }
            }
        }
    }
}
