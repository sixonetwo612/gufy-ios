import SwiftUI

// The heart. Filled in the accent colour when the song is liked. The outline
// turns into the filled heart. A light tap on the phone either way.
struct LikeButton: View {
    @EnvironmentObject private var listening: ListeningModel
    let track: Track
    var accent: Color = Velvet.Color.primary

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tick = 0

    var body: some View {
        let liked = listening.isLiked(track)
        Button(action: {
            tick += 1
            listening.toggleLike(track)
        }) {
            heart(liked: liked)
                .foregroundColor(liked ? accent : Velvet.Color.muted)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: tick)
        .accessibilityLabel(liked ? "Unlike" : "Like")
        .accessibilityIdentifier("likeButton")
        .accessibilityValue(liked ? "liked" : "not liked")
    }

    // Always visible. (The iOS 26 "draw on" effect hid the outline of a song that is not liked.)
    private func heart(liked: Bool) -> some View {
        Image(systemName: liked ? "heart.fill" : "heart")
            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: liked)
    }
}

extension View {
    // Adds "Like" / "Unlike" to a song's long-press menu.
    func likeMenu(for track: Track) -> some View {
        modifier(LikeMenu(track: track))
    }
}

private struct LikeMenu: ViewModifier {
    @EnvironmentObject private var listening: ListeningModel
    @EnvironmentObject private var mixes: MixesModel
    @EnvironmentObject private var player: PlayerModel
    let track: Track

    func body(content: Content) -> some View {
        content.contextMenu {
            Button(action: { listening.toggleLike(track) }) {
                Label(listening.isLiked(track) ? "Unlike" : "Like",
                      systemImage: listening.isLiked(track) ? "heart.slash" : "heart")
            }
            if mixes.radioAvailable {
                Button(action: { Task { await mixes.startRadio(from: track, player: player) } }) {
                    Label("Start radio", systemImage: "dot.radiowaves.left.and.right")
                }
            }
        }
    }
}
