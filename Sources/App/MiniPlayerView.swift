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
    @State private var dragX: CGFloat = 0        // how far the cover and text follow the finger
    @State private var justSwiped = false        // stops a swipe from also counting as a tap

    var body: some View {
        if let track = player.currentTrack {
            HStack(spacing: 10) {
                Button(action: openUnlessSwiped) {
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
                                    .accessibilityIdentifier("miniPlayerArtist")
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .offset(x: reduceMotion ? 0 : dragX)    // only the inside moves, not the reported bar frame
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .simultaneousGesture(swipeGesture)
                .accessibilityIdentifier("miniPlayerOpen")
                .accessibilityAction(named: "Next song") { goNext() }
                .accessibilityAction(named: "Previous song") { goPrevious() }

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
                    Button(action: { goNext() }) {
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
                if !inAccessory { MiniBarBackground() }
            }
            // The edge visualizer is its own layer over the tab view (RootView); the bar only tells it where it is.
            .reportsEdgeBarFrame()
            .padding(.horizontal, inAccessory ? 0 : 12)
            .padding(.bottom, inAccessory ? 0 : 4)
            .controlHaptic(trigger: player.isPlaying)
            .controlHaptic(trigger: skipTick)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("miniPlayer")
        }
    }
}

extension MiniPlayerView {
    private func goNext() {
        guard player.queue.canGoNext else { return }
        skipTick += 1
        player.next()
    }

    private func goPrevious() {
        skipTick += 1
        player.previous()
    }

    // A tap opens Now Playing, but not right after a swipe.
    private func openUnlessSwiped() {
        if justSwiped { return }
        open()
    }

    // Swipe left for the next song, right for the previous one.
    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                if abs(value.translation.width) > 1.5 * abs(value.translation.height) {
                    dragX = CGFloat(MiniSwipe.follow(Double(value.translation.width)))
                }
            }
            .onEnded { value in
                let action = MiniSwipe.action(dx: Double(value.translation.width),
                                              dy: Double(value.translation.height),
                                              predictedDx: Double(value.predictedEndTranslation.width))
                withAnimation(reduceMotion ? nil : .spring(duration: 0.3)) { dragX = 0 }
                // The drag moved, so ignore the tap that may follow it.
                justSwiped = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { justSwiped = false }
                switch action {
                case .next: goNext()
                case .previous: goPrevious()
                case .none: break
                }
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
        // the `if` sits inside the inset, so switching it never rebuilds the page underneath
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if enabled { MiniPlayerView(zoom: zoom, open: open) }
        }
    }
}
