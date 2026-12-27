import SwiftUI

// The top of a playlist page: a cover mosaic, the title, "24 songs · 1 h 32 min",
// and the Play / Shuffle buttons. Plain solid fills, no blur, no animation (so it is
// already fine in Saver and Low Power Mode).

// The words under the title, and which covers to show. Pure, so easy to check by hand.
enum PlaylistMeta {
    static func text(tracks: [Track]) -> String {
        let songs = tracks.count == 1 ? "1 song" : "\(tracks.count) songs"
        let totalMs = tracks.reduce(0) { $0 + ($1.durationMs ?? 0) }
        guard totalMs > 0 else { return songs }
        // Round to the nearest minute, but never show 0 min for a real playlist.
        let minutes = max(1, Int((Double(totalMs) / 60_000).rounded()))
        let length: String
        if minutes >= 60 {
            let rest = minutes % 60
            length = rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
        } else {
            length = "\(minutes) min"
        }
        return "\(songs) · \(length)"
    }

    // Four covers: the first song of each of the first four different albums.
    // Fewer than four albums means one cover (the first), so the mosaic is never half empty.
    static func covers(tracks: [Track]) -> [Track] {
        var seen = Set<String>()
        var picked: [Track] = []
        for track in tracks where !seen.contains(track.albumKey) {
            seen.insert(track.albumKey)
            picked.append(track)
            if picked.count == 4 { break }
        }
        return picked.count >= 4 ? picked : Array(picked.prefix(1))
    }
}

struct PlaylistHeader: View {
    @EnvironmentObject private var player: PlayerModel
    let title: String
    let tracks: [Track]
    var emptyText = "No songs yet. Add songs from any song's ... menu with Add to playlist."

    private var empty: Bool { tracks.isEmpty }

    var body: some View {
        VStack(spacing: 16) {
            PlaylistMosaic(tracks: tracks)
                .frame(maxWidth: 220)
            VStack(spacing: 6) {
                Text(title)
                    .font(Velvet.Font.serif(30, relativeTo: .largeTitle))
                    .foregroundColor(Velvet.Color.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .accessibilityIdentifier("playlistTitle")
                Text(PlaylistMeta.text(tracks: tracks))
                    .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                    .monospacedDigit()
                    .foregroundColor(Velvet.Color.muted)
                    .accessibilityIdentifier("playlistMeta")
            }
            if empty {
                Text(emptyText)
                    .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.muted)
                    .multilineTextAlignment(.center)
            }
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    Button(action: { player.play(tracks: tracks, from: 0, shuffle: false) }) {
                        Label("Play", systemImage: "play.fill")
                            .labelStyle(.titleAndIcon)
                            .lineLimit(1)
                    }
                    .buttonStyle(PlaylistButtonStyle(primary: false))
                    .frame(width: 124)
                    .disabled(empty)
                    .accessibilityIdentifier("playlistPlay")
                    Button(action: { player.playSmartShuffled(tracks: tracks) }) {
                        Label("Shuffle", systemImage: "shuffle")
                            .labelStyle(.titleAndIcon)
                            .lineLimit(1)
                    }
                    .buttonStyle(PlaylistButtonStyle(primary: true))
                    .frame(maxWidth: .infinity)
                    .disabled(empty)
                    .accessibilityIdentifier("playlistShuffle")
                }
                if !empty {
                    Text("Shuffle picks each next song to fit the last one")
                        .font(Velvet.Font.medium(12, relativeTo: .caption))
                        .foregroundColor(Velvet.Color.muted)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("playlistHeader")
    }
}

// One cover, or a 2x2 grid of four; a quiet plain square when the playlist has no songs.
private struct PlaylistMosaic: View {
    let tracks: [Track]

    var body: some View {
        let covers = PlaylistMeta.covers(tracks: tracks)
        Group {
            if covers.count >= 4 {
                VStack(spacing: 2) {
                    HStack(spacing: 2) { tile(covers[0]); tile(covers[1]) }
                    HStack(spacing: 2) { tile(covers[2]); tile(covers[3]) }
                }
            } else if let first = covers.first {
                tile(first)
            } else {
                RoundedRectangle(cornerRadius: Velvet.Shape.cover, style: .continuous)
                    .fill(Velvet.Color.card)
                    .overlay(
                        Image(systemName: "music.note.list")
                            .font(Velvet.Font.medium(40, relativeTo: .largeTitle))
                            .foregroundColor(Velvet.Color.faint)
                    )
                    .aspectRatio(1, contentMode: .fit)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Velvet.Shape.cover, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Velvet.Shape.cover, style: .continuous)
                .stroke(Velvet.Color.rule, lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Covers from this playlist")
        .accessibilityIdentifier("playlistMosaic")
    }

    private func tile(_ track: Track) -> some View {
        CoverView(thumb: track.thumb, title: track.album, pixels: 300, corner: 0)
    }
}

// Big pill: the primary one is the accent colour, the other a quiet solid fill.
// Pressing dims it for a moment (0.12 s, ease-out); nothing loops.
private struct PlaylistButtonStyle: ButtonStyle {
    let primary: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Velvet.Font.bold(primary ? 18 : 16, relativeTo: .headline))
            .foregroundColor(primary ? Velvet.Color.ink : Velvet.Color.text)
            .frame(maxWidth: .infinity, minHeight: primary ? 54 : 50)
            .background(Capsule().fill(primary ? Velvet.Color.primary : Velvet.Color.cardRaised))
            .overlay(Capsule().stroke(primary ? SwiftUI.Color.clear : Velvet.Color.rule, lineWidth: 1))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}
