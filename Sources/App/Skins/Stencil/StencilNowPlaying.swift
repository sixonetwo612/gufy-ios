import SwiftUI

// Stencil: Now Playing. The era's logo is turned to read from the bottom of the screen up, and the cover shows
// through its letters: full colour where the song has been, frosted where it has not. A hairline crosses the
// letters at the playhead, so the logo is the song bar. A rail on the right holds the title (set upright
// the same way as the logo), the buttons and the time left. Hold the background to change the look.
struct StencilNowPlayingView: View {
    let model: NowPlayingScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook
    @State private var fat: Bool?

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                stencilArea
                    .padding(.leading, 12)
                rail
                    .frame(width: StencilStyle.railWidth)
            }
            .padding(.top, 4)
            SkinNextPeek(next: model.next, font: StencilStyle.text(14, .medium), action: model.actions.openQueue)
                .padding(.horizontal, StencilStyle.edge)
        }
        .foregroundStyle(StencilStyle.ink)
        .background { backdrop.ignoresSafeArea() }
        .stencilChecksLogo(of: model.era, fat: $fat)
        .skinSwapHold(model.actions.openSwap)
        .allowsHitTesting(!thumbnail)
    }

    /// Near-black, with a breath of the cover's colour behind it (plain black on the Saver look).
    private var backdrop: some View {
        ZStack {
            if saverLook {
                Color.black
            } else {
                StencilStyle.dark(model.era.tint, level: 0.05)
                SkinBlurredCover(era: model.era, darken: 0.8)
                StencilStyle.ground.opacity(0.45)
            }
        }
    }

    // MARK: the stencil

    private var stencilArea: some View {
        GeometryReader { geo in
            let len = geo.size.height
            let wid = max(1, geo.size.width - 4)
            ZStack {
                ZStack(alignment: .leading) {
                    layer(frosted: true, len: len, wid: wid)
                    SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
                        let f = fraction(t)
                        ZStack(alignment: .leading) {
                            layer(frosted: false, len: len, wid: wid)
                                .mask(alignment: .leading) { Rectangle().frame(width: len * f) }
                            if model.song != nil { playhead(len: len, wid: wid, fraction: f) }
                        }
                        .frame(width: len, height: wid)
                    }
                }
                .frame(width: len, height: wid)
                .modifier(StencilEdge())
                // laid on its side: the start of the song is at the bottom of the screen
                .rotationEffect(.degrees(-90))
                .frame(width: wid, height: len)

                if model.song != nil {
                    SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
                        let f = fraction(t)
                        Text(SkinText.clock(t))
                            .font(StencilStyle.text(12, .semibold).monospacedDigit())
                            .shadow(color: .black, radius: 3)
                            .position(x: (geo.size.width + wid) / 2 - 22,
                                      y: min(len - 12, max(12, len * (1 - f) - 11)))
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.era.albumTitle)
    }

    private func fraction(_ t: Double) -> Double {
        model.duration > 0 ? min(1, max(0, t / model.duration)) : 0
    }

    /// The picture through the letters, drawn on its side in a box `len` long and `wid` wide (the whole
    /// stencil is turned later, so the picture is turned the other way first and ends up upright).
    private func layer(frosted: Bool, len: CGFloat, wid: CGFloat) -> some View {
        StencilPicture(era: model.era, kind: .cover)
            .modifier(StencilFrost(on: frosted))
            .frame(width: max(len, wid), height: max(len, wid))
            .rotationEffect(.degrees(90))
            .frame(width: len, height: wid)
            .clipped()
            .mask { StencilLetters(era: model.era, word: fat == false).frame(width: len, height: wid) }
    }

    /// The hairline at the playhead, across the letters.
    private func playhead(len: CGFloat, wid: CGFloat, fraction: Double) -> some View {
        Rectangle()
            .fill(.white)
            .frame(width: 1, height: wid)
            .shadow(color: saverLook ? .clear : StencilStyle.accent(model.era.tint).opacity(0.9), radius: 4)
            .offset(x: len * fraction - 0.5)
    }

    // MARK: the rail

    private var rail: some View {
        VStack(spacing: 8) {
            Button(action: model.actions.close) {
                Image(systemName: "chevron.down").font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Close").accessibilityIdentifier("skinClose")
            Button(action: model.actions.openMore) {
                Image(systemName: "ellipsis").font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("More").accessibilityIdentifier("skinMore")
            SkinArtView(era: model.era, slot: .pendant, contentMode: .fit)
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
            titles
            buttons
            SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
                Text(SkinText.remaining(elapsed: t, duration: model.duration))
                    .font(StencilStyle.text(12, .medium).monospacedDigit())
                    .foregroundStyle(StencilStyle.dim)
            }
            .frame(height: 20)
        }
        .buttonStyle(.plain)
        .padding(.trailing, 4)
    }

    /// The song's title and credit, standing up the same way as the logo (reading from the bottom).
    private var titles: some View {
        GeometryReader { box in
            let name = (model.song?.title ?? "Nothing playing") + (model.song?.version.map { " [\($0)]" } ?? "")
            HStack(spacing: 4) {
                StencilVertical(text: name, font: StencilStyle.display(38, .heavy), color: StencilStyle.ink,
                                length: box.size.height, thickness: 40)
                StencilVertical(text: model.song?.credit ?? "Pick a song from Home", font: StencilStyle.text(12, .medium),
                                color: StencilStyle.accent(model.era.tint), length: box.size.height, thickness: 16)
            }
            .frame(width: box.size.width, height: box.size.height)
        }
    }

    private var buttons: some View {
        VStack(spacing: 8) {
            GlassCircleButton(systemImage: model.isLiked ? "heart.fill" : "heart", size: 44, tint: .white,
                              label: model.isLiked ? "Unlike" : "Like", id: "skinLikeButton",
                              action: model.actions.toggleLike)
            GlassCircleButton(systemImage: "backward.end.fill", size: 44, tint: .white, label: "Previous",
                              id: "previousButton", action: model.actions.previous)
            GlassCircleButton(systemImage: model.isPlaying ? "pause.fill" : "play.fill", size: 60, tint: .white,
                              label: model.isPlaying ? "Pause" : "Play", id: "playPauseButton",
                              action: model.actions.playPause)
            GlassCircleButton(systemImage: "forward.end.fill", size: 44, tint: .white, label: "Next",
                              id: "nextButton", action: model.actions.next)
        }
    }
}

/// The frosted look of the part of the song not yet played: blurred and paler. When the screen is still
/// (Saver or Low Power Mode) there is no blur: the picture is just dimmed and drained of colour.
struct StencilFrost: ViewModifier {
    let on: Bool
    @Environment(\.stillLook) private var still

    @ViewBuilder func body(content: Content) -> some View {
        if !on {
            content.saturation(1.1)
        } else if StillRule.mayBlur(still: still) {
            content.blur(radius: 10).saturation(0.75).brightness(-0.12).fxMarker(.blur)
        } else {
            content.saturation(0.5).brightness(-0.25)
        }
    }
}

/// One line of text turned to read from the bottom up, in a column `thickness` wide and `length` tall.
/// It starts at the bottom and is cut with "..." when it is too long.
struct StencilVertical: View {
    let text: String
    let font: Font
    let color: Color
    let length: CGFloat
    let thickness: CGFloat

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(color)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: max(1, length), height: thickness, alignment: .leading)
            .rotationEffect(.degrees(-90))
            .frame(width: thickness, height: max(1, length))
    }
}
