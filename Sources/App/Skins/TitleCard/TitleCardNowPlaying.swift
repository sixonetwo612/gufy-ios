import SwiftUI

// Title card: Now Playing. The scene fills the screen, the name logo is the title card with its caption,
// the song's title is set big like a film title with the producers' billing block under it,
// then one glass panel (timecode, song shape, transport) and the "Next scene" peek.
struct TitleCardNowPlayingView: View {
    let model: NowPlayingScreenModel
    @Environment(\.skinThumbnail) private var thumbnail

    @Environment(\.saverLook) private var saverLook
    /// The screen's width, to tell narrow phones apart.
    @State private var width: CGFloat = 0

    var body: some View {
        let accent = TitleCardStyle.accent(model.era.tint)
        VStack(spacing: 0) {
            topBar
            Spacer(minLength: 0)
            SkinArtView(era: model.era, slot: .logo, skin: TitleCardStyle.look, titleSize: 44)
                .frame(maxWidth: 300, maxHeight: 150)
                .shadow(color: TitleCardStyle.ground.opacity(0.8), radius: 14)
                .accessibilityLabel(model.era.albumTitle)
            Text("♪ \(model.era.title) ♪")
                .font(TitleCardStyle.text(13, .medium))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.9), radius: 3, y: 1)
                .lineLimit(1)
                // a tight box, like a film subtitle
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 4)
                    .fill(saverLook ? Color.black : TitleCardStyle.ground.opacity(0.72)))
                .padding(.top, 8)
                .padding(.horizontal, TitleCardStyle.edge)
            Spacer(minLength: 8)
            poster
                .padding(.horizontal, TitleCardStyle.edge)
            panel(accent: accent)
                .padding(.horizontal, 12)
                .padding(.top, 16)
            peek
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 8)
        }
        .foregroundStyle(TitleCardStyle.ink)
        .background { backdrop.ignoresSafeArea() }
        .skinSwapHold(model.actions.openSwap)
        .allowsHitTesting(!thumbnail)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    // MARK: pieces

    /// The scene full-bleed, a dark veil at the top and a heavier one from the middle down (the text sits there).
    private var backdrop: some View {
        ZStack {
            TitleCardStyle.ground
            TitleCardScene(era: model.era)
            LinearGradient(stops: [
                .init(color: TitleCardStyle.ground.opacity(0.55), location: 0),
                .init(color: TitleCardStyle.ground.opacity(0), location: 0.16),
                .init(color: TitleCardStyle.ground.opacity(0), location: 0.45),
                .init(color: TitleCardStyle.ground.opacity(0.62), location: 0.68),
                .init(color: TitleCardStyle.ground.opacity(0.9), location: 1)
            ], startPoint: .top, endPoint: .bottom)
        }
    }

    private var topBar: some View {
        HStack {
            Button(action: model.actions.close) {
                Image(systemName: "chevron.down").font(.system(size: 22, weight: .semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Close").accessibilityIdentifier("skinClose")
            Spacer()
            Button(action: model.actions.openMore) {
                Image(systemName: "ellipsis").font(.system(size: 22, weight: .semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("More").accessibilityIdentifier("skinMore")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    /// The song's title, a rule, then "produced by" and the producers in tall capitals.
    private var poster: some View {
        let credit = model.song?.credit ?? ""
        let names = TitleCardCredits.names(in: credit)
        return VStack(spacing: 0) {
            Text((model.song?.title ?? "Nothing playing").uppercased())
                .font(TitleCardStyle.cond(68, .bold))
                .tracking(1.4)
                .lineSpacing(-8)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.45)
                .shadow(color: TitleCardStyle.ground.opacity(0.7), radius: 16, y: 2)
            Rectangle().fill(TitleCardStyle.ink.opacity(0.4)).frame(height: 1)
                .padding(.horizontal, 28).padding(.top, 8).padding(.bottom, 10)
            Group {
                if names.isEmpty {
                    Text(credit.isEmpty ? "" : credit.uppercased())
                } else {
                    Text("produced by ").foregroundStyle(TitleCardStyle.ink.opacity(0.7))
                        + Text(names.joined(separator: "  ").uppercased())
                }
            }
            .font(TitleCardStyle.cond(16, .medium))
            .tracking(1.1)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
        }
        .frame(minHeight: 120, alignment: .top)
    }

    /// One glass panel: timecode, song shape, heart and transport.
    private func panel(accent: Color) -> some View {
        GlassPanel(corner: TitleCardStyle.panelCorner) {
            VStack(spacing: 6) {
                SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
                    VStack(spacing: 6) {
                        HStack {
                            Text(TitleCardStyle.timecode(t)).foregroundStyle(.white)
                            Spacer()
                            Text("-" + TitleCardStyle.timecode(max(0, model.duration - t)))
                        }
                        .font(TitleCardStyle.cond(15, .medium).monospacedDigit())
                        .tracking(0.6)
                        SkinShapeBar(levels: model.levels, progress: model.duration > 0 ? t / model.duration : 0,
                                     style: .bars, accent: accent, barCount: 72,
                                     onSeek: { model.actions.seek($0 * model.duration) })
                            .frame(height: 40)
                    }
                }
                // on narrow phones the heart and AirPlay would crowd Previous and Next: one evenly spread row
                if SkinNarrow.isNarrow(width) {
                    SkinTransport(model: model, tint: .white, playSize: 64, spreadAccent: accent)
                } else {
                    ZStack {
                        SkinTransport(model: model, tint: .white, playSize: 64)
                        HStack {
                            SkinLikeButton(model: model, tint: accent)
                            Spacer()
                            SkinAirPlay(accent: accent)
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
    }

    /// "Next scene" and the next song's title; tap opens the queue.
    @ViewBuilder private var peek: some View {
        if let next = model.next {
            GlassPanel(corner: 26) {
                Button(action: model.actions.openQueue) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Next scene").font(TitleCardStyle.text(11)).foregroundStyle(TitleCardStyle.dim)
                            Text(next.title).font(TitleCardStyle.text(17, .semibold)).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Text(TitleCardStyle.timecode(next.duration))
                            .font(TitleCardStyle.cond(15, .medium).monospacedDigit())
                            .foregroundStyle(TitleCardStyle.dim)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .frame(minHeight: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("skinNextPeek")
            }
        }
    }
}
