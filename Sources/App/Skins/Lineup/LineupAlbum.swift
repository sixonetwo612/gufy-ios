import SwiftUI

// Lineup: the album page. The logo on its own at the top, the cover (150 pt) tucked behind its lower edge on the
// right, facts on the left, Play and Shuffle, then the song list in large type.
struct LineupAlbumView: View {
    let model: AlbumScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook

    private typealias S = LineupStyle

    var body: some View {
        let accent = S.accent(model.era.tint)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.top, 52)
                buttons(accent: accent)
                    .padding(.horizontal, S.margin)
                    .padding(.top, 20)
                    .padding(.bottom, 12)
                if model.tracks.isEmpty {
                    Text("No songs on this album yet.")
                        .font(S.font(S.body, .medium)).foregroundStyle(S.dim)
                        .padding(.horizontal, S.margin).padding(.vertical, 24)
                }
                ForEach(Array(model.tracks.enumerated()), id: \.element.id) { i, song in
                    row(song, index: i, accent: accent)
                }
                Color.clear.frame(height: 32)
            }
            .foregroundStyle(S.ink)
        }
        .overlay(alignment: .topLeading) {
            if let back = model.back {
                GlassCircleButton(systemImage: "chevron.left", size: 44, label: "Back", id: "skinBack", action: back)
                    .padding(.leading, 8).padding(.top, 4)
            }
        }
        .background(LineupBackdrop(era: model.era, veilTop: 0.15))
        .allowsHitTesting(!thumbnail)
    }

    /// Logo, then the cover on the right overlapping the logo's lower edge, facts on the left of the cover.
    private var header: some View {
        ZStack(alignment: .topLeading) {
            HStack(alignment: .top, spacing: 0) {
                // facts, bottom aligned with the cover
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(model.facts.enumerated()), id: \.offset) { i, line in
                        Text(line)
                            .font(S.font(i == 0 ? S.strong : S.body, i == 0 ? .semibold : .regular))
                            .foregroundStyle(i == 0 ? S.ink : S.dim)
                            .padding(.bottom, i == 0 ? 2 : 0)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, S.alLogoHeight - S.alOverlap + 40)
                SkinArtView(era: model.era, slot: .cover, contentMode: .fill)
                    .frame(width: S.alCover, height: S.alCover)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 1))
                    .padding(.top, S.alLogoHeight - S.alOverlap)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, S.margin)
            LineupLogo(era: model.era, size: CGSize(width: S.alLogoWidth, height: S.alLogoHeight),
                       titleSize: 40, backing: true)
                .padding(.leading, S.margin + 20)
                .accessibilityLabel(model.era.albumTitle)
        }
    }

    private func buttons(accent: Color) -> some View {
        HStack(spacing: 12) {
            Button(action: model.playAll) {
                Label("Play", systemImage: "play.fill")
                    .font(S.font(S.strong, .semibold))
                    .padding(.horizontal, 24)
                    .frame(minHeight: 48)
                    .background(Capsule().fill(accent.opacity(0.3)))
                    .stillMaterial(in: Capsule())
                    .overlay(Capsule().strokeBorder(accent.opacity(0.8), lineWidth: 1))
            }
            .accessibilityIdentifier("albumPlay")
            Button(action: model.shuffle) {
                Label("Shuffle", systemImage: "shuffle")
                    .font(S.font(S.strong, .semibold))
                    .padding(.horizontal, 24)
                    .frame(minHeight: 48)
                    .stillMaterial(in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 1))
            }
            .accessibilityIdentifier("albumShuffle")
            Spacer(minLength: 0)
        }
        .buttonStyle(.plain)
    }

    /// One song: small number (or a play mark for the playing one), large bold title, small length.
    private func row(_ song: SkinSong, index: Int, accent: Color) -> some View {
        let on = song.id == model.playingID
        return Button { model.play(index) } label: {
            HStack(spacing: 12) {
                Group {
                    if on { Image(systemName: "play.fill").font(.system(size: 11)) }
                    else { Text("\(song.number ?? index + 1)").font(S.font(S.small, .medium).monospacedDigit()) }
                }
                .frame(width: 20, alignment: .trailing)
                .foregroundStyle(on ? accent : S.dim)
                Text(song.version.map { "\(song.title) [\($0)]" } ?? song.title)
                    .font(S.font(S.list, .bold)).lineLimit(1)
                    .foregroundStyle(on ? accent : S.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(SkinText.clock(song.duration))
                    .font(S.font(S.small, .medium).monospacedDigit()).foregroundStyle(S.dim)
            }
            .padding(.horizontal, S.margin)
            .frame(minHeight: S.alRow)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { if index > 0 { Rectangle().fill(.white.opacity(0.10)).frame(height: 1).padding(.horizontal, S.margin) } }
        .accessibilityIdentifier("skinTrack.\(index)")
    }
}
