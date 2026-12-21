import SwiftUI

// Contact sheet: Now Playing. Three covers of the era fanned like prints (the one in use in front, its
// neighbours turned behind it), a strip of every frame with the pick circled, then the song, the shape bar and
// the transport. The ground is the picked cover, blurred (plain colour when the Saver is on).
// With one cover only, the neighbours are blank film.
struct ContactSheetNowPlayingView: View {
    let model: NowPlayingScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.stillLook) private var still
    @ObservedObject private var picks = ContactPicks.shared

    var body: some View {
        let covers = model.era.contactCovers
        let chosen = contactChosenIndex(covers, pick: picks.pick(for: model.era))
        let accent = ContactStyle.accent(model.era.tint)
        GeometryReader { geo in
            let side = max(170, min(300, geo.size.width - 84, geo.size.height - 480))
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 4)
                fan(covers: covers, chosen: chosen, side: side, width: geo.size.width)
                Spacer(minLength: 8)
                ContactFrameStrip(era: model.era, covers: covers, chosen: chosen) { picks.set($0, for: model.era) }
                    .padding(.horizontal, ContactToken.margin + 8)
                meta(accent: accent)
                    .padding(.horizontal, ContactToken.margin + 8)
                    .padding(.top, 4)
                controls(accent: accent)
                    .padding(.horizontal, ContactToken.margin + 8)
                    .padding(.top, 8)
                peek
                    .padding(.horizontal, ContactToken.margin)
                    .padding(.top, 8)
                    .padding(.bottom, 8)
            }
            .foregroundStyle(ContactStyle.ink)
            .frame(width: geo.size.width)
        }
        .background(ContactGround(era: model.era, picture: covers[chosen].picture))
        .skinSwapHold(model.actions.openSwap)
        .allowsHitTesting(!thumbnail)
    }

    // MARK: top row

    private var topBar: some View {
        HStack {
            GlassCircleButton(systemImage: "chevron.down", size: 44, label: "Close", id: "skinClose",
                              action: model.actions.close)
            Spacer()
            GlassCircleButton(systemImage: "ellipsis", size: 44, label: "More", id: "skinMore",
                              action: model.actions.openMore)
        }
        .padding(.horizontal, ContactToken.margin)
        .padding(.top, 4)
    }

    // MARK: the fan of prints

    private func fan(covers: [SkinBookletCover], chosen: Int, side: CGFloat, width: CGFloat) -> some View {
        let count = covers.count
        let before: SkinBookletCover? = count > 1 ? covers[(chosen + count - 1) % count] : nil
        let after: SkinBookletCover? = count > 2 ? covers[(chosen + 1) % count] : nil
        let behind = side * 0.9
        return ZStack {
            sidePrint(before, size: behind).rotationEffect(.degrees(-8)).offset(x: -side * 0.46, y: -10)
            sidePrint(after, size: behind).rotationEffect(.degrees(7)).offset(x: side * 0.46, y: -14)
            ContactPicture(era: model.era, picture: covers[chosen].picture)
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .shadow(color: .black.opacity(still ? 0 : 0.5), radius: 18, y: 10)
                .accessibilityLabel("\(covers[chosen].caption), cover in use")
        }
        .frame(width: width, height: side + 16)
    }

    /// A print behind the front one: a cover, dimmed, or blank film when there is no other cover.
    @ViewBuilder private func sidePrint(_ cover: SkinBookletCover?, size: CGFloat) -> some View {
        Group {
            if let cover {
                ContactPicture(era: model.era, picture: cover.picture).overlay(Color.black.opacity(0.3))
            } else {
                ContactBlankFrame(tint: model.era.tint)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .shadow(color: .black.opacity(still ? 0 : 0.4), radius: 12, y: 6)
        .accessibilityHidden(true)
    }

    // MARK: song

    private func meta(accent: Color) -> some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if model.era.source(.logo) == .logo {
                    SkinArtView(era: model.era, slot: .logo, skin: ContactStyle.look)
                        .frame(maxWidth: 110, maxHeight: 30, alignment: .leading)
                        .accessibilityHidden(true)
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(model.song?.title ?? "Nothing playing")
                        .font(ContactStyle.font(ContactToken.sizeTitle, .bold)).tracking(-0.5)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    if let v = model.song?.version {
                        Text(v).font(ContactStyle.mark(ContactToken.sizeSmall)).foregroundStyle(accent)
                    }
                }
                Text(model.song?.credit ?? "Pick a song from Home")
                    .font(ContactStyle.font(ContactToken.sizeBody)).foregroundStyle(ContactStyle.ink.opacity(0.8))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            SkinLikeButton(model: model, tint: accent)
        }
    }

    // MARK: shape bar, times, transport

    private func controls(accent: Color) -> some View {
        VStack(spacing: 4) {
            SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
                VStack(spacing: 4) {
                    SkinShapeBar(levels: model.levels, progress: model.duration > 0 ? t / model.duration : 0,
                                 style: .bars, accent: accent, barCount: 72,
                                 onSeek: { model.actions.seek($0 * model.duration) })
                        .frame(height: 44)
                    HStack {
                        Text(SkinText.clock(t))
                        Spacer()
                        Text(SkinText.remaining(elapsed: t, duration: model.duration))
                    }
                    .overlay { Text(detail).lineLimit(1).minimumScaleFactor(0.8) }
                    .font(ContactStyle.mark(ContactToken.sizeSmall))
                    .foregroundStyle(ContactStyle.ink.opacity(0.8))
                }
            }
            SkinTransport(model: model, tint: ContactStyle.ink, playSize: 64)
        }
    }

    /// "74 BPM, FLAC 16-bit 44.1 kHz" in the middle of the times row.
    private var detail: String {
        var parts: [String] = []
        if let bpm = model.song?.bpm { parts.append("\(Int(bpm.rounded())) BPM") }
        if let q = model.song?.quality { parts.append(q) }
        return parts.joined(separator: ", ")
    }

    // MARK: next song

    private var peek: some View {
        SkinNextPeek(next: model.next, font: ContactStyle.font(ContactToken.sizeBody, .medium),
                     action: model.actions.openQueue)
            .padding(.horizontal, 16)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.black.opacity(0.25)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 1))
            .opacity(model.next == nil ? 0 : 1)
    }
}
