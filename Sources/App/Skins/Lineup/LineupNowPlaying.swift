import SwiftUI

// Lineup: Now Playing. The logo is the artwork: crisp in the middle, a faint huge copy of it behind, bleeding
// off both edges. The cover is only a small thumbnail beside the title. Then facts, song-shape bar, transport,
// and the next-song peek on the bottom edge.
struct LineupNowPlayingView: View {
    let model: NowPlayingScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook

    private typealias S = LineupStyle

    var body: some View {
        let accent = S.accent(model.era.tint)
        let hasLogo = model.era.source(.logo) == .logo
        GeometryReader { geo in
            let logoWidth = min(S.npLogoWidth, geo.size.width - 2 * S.margin)
            // the logo shrinks a little on short phones so the controls always fit
            let logoHeight = min(S.npLogoHeight, max(110, geo.size.height - 560))
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 4)
                LineupLogo(era: model.era, size: CGSize(width: logoWidth, height: logoHeight),
                           titleSize: 56, backing: false)
                    .background {
                        // the same logo, huge and faint, behind (only when there is a real logo)
                        if hasLogo && !saverLook {
                            LineupLogo(era: model.era, size: CGSize(width: S.npGhostWidth, height: S.npGhostWidth * 0.59),
                                       backing: false)
                                .opacity(S.npGhostOpacity)
                                .offset(y: S.npGhostDrop)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .accessibilityLabel(model.era.albumTitle)
                Spacer(minLength: 4)
                meta
                    .padding(.horizontal, S.margin)
                facts
                    .padding(.horizontal, S.margin)
                    .padding(.top, 10)
                bar(accent: accent)
                    .padding(.horizontal, S.margin)
                    .padding(.top, 12)
                SkinTransport(model: model, tint: .white, playSize: 72)
                    .padding(.top, 8)
                peek
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
            }
            .foregroundStyle(S.ink)
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .background(LineupBackdrop(era: model.era))
        .skinSwapHold(model.actions.openSwap)
        .allowsHitTesting(!thumbnail)
    }

    private var topBar: some View {
        HStack {
            GlassCircleButton(systemImage: "chevron.down", size: 44, label: "Close", id: "skinClose",
                              action: model.actions.close)
            Spacer()
            GlassCircleButton(systemImage: "ellipsis", size: 44, label: "More", id: "skinMore",
                              action: model.actions.openMore)
        }
        .padding(.horizontal, S.margin)
        .padding(.top, 4)
    }

    /// Thumbnail cover, the title (with its version mark) and the heart.
    private var meta: some View {
        HStack(spacing: 12) {
            SkinArtView(era: model.era, slot: .cover, contentMode: .fill)
                .frame(width: S.npThumb, height: S.npThumb)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 1))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(model.song?.title ?? "Nothing playing")
                        .font(S.font(S.title, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                    if let v = model.song?.version {
                        Text(v).font(S.font(S.small, .semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .overlay(Capsule().strokeBorder(.white.opacity(0.5), lineWidth: 1))
                    }
                }
                if let credit = model.song?.credit, !credit.isEmpty {
                    Text(credit).font(S.font(S.small, .medium)).foregroundStyle(S.dim).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            SkinLikeButton(model: model, tint: SkinAccentFor.like(model))
        }
    }

    /// "Track 1, 74 BPM, FLAC 16-bit 44.1 kHz".
    private var facts: some View {
        HStack {
            Text(detail).font(S.font(S.body, .medium)).foregroundStyle(S.dim).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
    }

    private var detail: String {
        guard let song = model.song else { return "Pick a song to see its facts" }
        var parts: [String] = []
        if let pos = SkinModelFactory.trackPosition(number: song.number, total: model.trackTotal) { parts.append(pos) }
        if let bpm = song.bpm { parts.append("\(Int(bpm.rounded())) BPM") }
        if let q = song.quality { parts.append(q) }
        return parts.isEmpty ? song.album : parts.joined(separator: ", ")
    }

    private func bar(accent: Color) -> some View {
        SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
            VStack(spacing: 4) {
                SkinShapeBar(levels: model.levels, progress: model.duration > 0 ? t / model.duration : 0,
                             style: .bars, accent: accent, barCount: 84,
                             onSeek: { model.actions.seek($0 * model.duration) })
                    .frame(height: 44)
                HStack {
                    Text(SkinText.clock(t))
                    Spacer()
                    Text(SkinText.remaining(elapsed: t, duration: model.duration))
                }
                .font(S.font(S.small, .medium).monospacedDigit())
                .foregroundStyle(S.dim)
            }
        }
    }

    /// The next song, in a glass panel flush with the bottom edge.
    private var peek: some View {
        GlassPanel(corner: 24) {
            SkinNextPeek(next: model.next, font: S.font(S.body, .semibold), action: model.actions.openQueue)
                .padding(.horizontal, 16)
        }
        .opacity(model.next == nil ? 0 : 1)
        .padding(.bottom, 8)
    }
}

/// The heart takes the era's accent.
private enum SkinAccentFor {
    static func like(_ model: NowPlayingScreenModel) -> Color { LineupStyle.accent(model.era.tint) }
}
