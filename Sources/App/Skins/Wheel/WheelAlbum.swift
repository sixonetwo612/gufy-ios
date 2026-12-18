import SwiftUI

// Wheel: the album page. Logo on top, a round cover with the era's pendant overlapping it, facts,
// Play and Shuffle, and the songs on one tall dark-glass panel over the blurred scene.
struct WheelAlbumView: View {
    let model: AlbumScreenModel
    @Environment(\.skinThumbnail) private var thumbnail

    var body: some View {
        let p = WheelPalette(model.era)
        GeometryReader { geo in
            let s = geo.size.width / 393
            ZStack {
                WheelBackground(era: model.era, palette: p, veil: [0.45, 0.0, 0.15, 0.5], blur: 3)
                ScrollView {
                    VStack(spacing: 0) {
                        header(p)
                        coverBlock(p, s: s)
                        facts(p)
                        buttons(p)
                        songList(p)
                    }
                    .foregroundStyle(p.ink)
                }
                .scrollIndicators(.hidden)
            }
        }
        .allowsHitTesting(!thumbnail)
    }

    /// Back arrow and the name logo (or the title as text when the era has no logo).
    private func header(_ p: WheelPalette) -> some View {
        ZStack {
            SkinArtView(era: model.era, slot: .logo, skin: WheelSkin.skin, titleSize: 28)
                .frame(maxWidth: 253, maxHeight: 56)
                .padding(.horizontal, 56)
                .shadow(color: .black.opacity(0.55), radius: 6, y: 2)
            HStack {
                if let back = model.back {
                    WheelIconButton(systemImage: "chevron.left", label: "Back", id: "skinBackButton", size: 22, action: back)
                }
                Spacer()
            }
            .padding(.horizontal, 12)
        }
        .frame(minHeight: 64)
    }

    private func coverBlock(_ p: WheelPalette, s: CGFloat) -> some View {
        let hasPendant = model.era.source(.pendant) == .pendant
        return ZStack(alignment: .topLeading) {
            SkinArtView(era: model.era, slot: .cover, contentMode: .fill, round: true)
                .frame(width: 196 * s, height: 196 * s)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 16, y: 14)
                .offset(x: 20 * s, y: 12 * s)
            if hasPendant {
                WheelPendant(era: model.era, size: 232 * s, fallback: false)
                    .shadow(color: .black.opacity(0.55), radius: 14, y: 12)
                    .offset(x: 152 * s, y: -10 * s)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: 393 * s, height: 222 * s, alignment: .topLeading)
        .padding(.top, 8)
    }

    private func facts(_ p: WheelPalette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(model.facts.enumerated()), id: \.offset) { i, line in
                Text(line)
                    .font(i == 0 ? wheelFont(16, .semibold) : wheelFont(14))
                    .foregroundStyle(i == 0 ? p.ink : p.dim)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.top, 6)
        .shadow(color: .black.opacity(0.5), radius: 4, y: 1)
    }

    private func buttons(_ p: WheelPalette) -> some View {
        HStack(spacing: 12) {
            Button(action: model.playAll) {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                    Text("Play")
                }
                .font(wheelFont(16, .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Capsule().fill(.ultraThinMaterial))
                .background(Capsule().fill(LinearGradient(colors: [p.accent.opacity(0.42), p.accent.opacity(0.14), p.accent.opacity(0.26)],
                                                           startPoint: .topLeading, endPoint: .bottomTrailing)))
                .overlay(Capsule().strokeBorder(p.accent.opacity(0.65), lineWidth: 1.5))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("albumPlay")

            Button(action: model.shuffle) {
                HStack(spacing: 8) {
                    Image(systemName: "shuffle")
                    Text("Shuffle")
                }
                .font(wheelFont(16, .semibold))
                .frame(maxWidth: .infinity, minHeight: 48)
                .wheelGlass(p, corner: 24)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("albumShuffle")
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
    }

    private func songList(_ p: WheelPalette) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(model.tracks.enumerated()), id: \.element.id) { i, song in
                let on = song.id == model.playingID
                SkinTrackRow(song: song, index: i, isPlaying: on, accent: p.accent, titleFont: wheelFont(16)) { model.play(i) }
                    .padding(.horizontal, 10)
                    .background(on ? p.accent.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(alignment: .bottom) {
                        if !on && i < model.tracks.count - 1 { Rectangle().fill(.white.opacity(0.14)).frame(height: 1) }
                    }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .wheelGlass(p, corner: 28)
        .padding(.horizontal, 12)
        .padding(.top, 20)
        .padding(.bottom, 24)
    }
}
