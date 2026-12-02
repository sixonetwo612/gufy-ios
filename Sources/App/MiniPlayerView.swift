import SwiftUI

// The small player. On iOS 26 it lives in the tab bar (as its bottom accessory, which the
// system draws as Liquid Glass); before that it floats above the tab bar on a soft material.
// Tap it to open Now Playing (it zooms out of the cover).
struct MiniPlayerView: View {
    @EnvironmentObject private var player: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let zoom: Namespace.ID
    let open: () -> Void
    var inAccessory = false      // the system draws the background
    var compact = false          // the tab bar is shrunk: only cover, title and play/pause

    @State private var skipTick = 0

    var body: some View {
        if let track = player.currentTrack {
            HStack(spacing: 10) {
                Button(action: open) {
                    HStack(spacing: 10) {
                        CoverView(thumb: track.thumb, title: track.album, pixels: 150, corner: 8,
                                  motion: MotionAlbum(track: track))
                            .frame(width: compact ? 30 : 38)
                            .matchedTransitionSource(id: "nowPlayingZoom", in: zoom)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(track.title)
                                .font(Velvet.Font.semibold(14, relativeTo: .subheadline))
                                .lineLimit(1)
                                .accessibilityIdentifier("miniPlayerTitle")
                            if !compact {
                                Text(track.shownArtist)
                                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                                    .foregroundColor(Velvet.Color.muted)
                                    .lineLimit(1)
                            }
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
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: player.isPlaying)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                .accessibilityIdentifier("miniPlayPause")

                if !compact {
                    Button(action: { skipTick += 1; player.next() }) {
                        Image(systemName: "forward.fill")
                            .font(.title3)
                            .frame(width: 40, height: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!player.queue.canGoNext)
                    .accessibilityLabel("Next song")
                    .accessibilityIdentifier("miniNext")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, inAccessory ? 0 : 6)
            .background {
                if !inAccessory {
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .overlay(Capsule().fill(Velvet.Color.bar.opacity(0.62)))
                        .overlay(Capsule().stroke(Velvet.Color.rule, lineWidth: 1))
                }
            }
            // The edge visualizer rides the top edge of the bar. It is an overlay, so it never changes the layout or taps.
            .overlay(alignment: .top) { EdgeVisualizerOverlay(track: track) }
            .padding(.horizontal, inAccessory ? 0 : 12)
            .padding(.bottom, inAccessory ? 0 : 4)
            .sensoryFeedback(.impact(weight: .light), trigger: player.isPlaying)
            .sensoryFeedback(.impact(weight: .light), trigger: skipTick)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("miniPlayer")
        }
    }
}

// The version that goes in the iOS 26 tab bar: it learns from the system whether the bar is shrunk.
@available(iOS 26, *)
struct MiniPlayerAccessory: View {
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    let zoom: Namespace.ID
    let open: () -> Void

    var body: some View {
        MiniPlayerView(zoom: zoom, open: open, inAccessory: true, compact: placement == .inline)
    }
}

// Before iOS 26: puts the mini player above the tab bar (shown only while a song is loaded).
struct MiniPlayerInset: ViewModifier {
    let enabled: Bool
    let zoom: Namespace.ID
    let open: () -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                MiniPlayerView(zoom: zoom, open: open)
            }
        } else {
            content
        }
    }
}
