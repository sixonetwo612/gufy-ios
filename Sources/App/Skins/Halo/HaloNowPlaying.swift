import SwiftUI

// Halo: Now Playing. Only the art, and the song as light round the screen edge. Title and credit bottom left,
// one clear-glass capsule with previous / play / next, a bare heart and a bare "more".
// The time played sits just inside the playhead; the time left sits above the controls on the right.
// Drag along any edge to seek. Hold the picture to change the look.
struct HaloNowPlayingView: View {
    let model: NowPlayingScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook

    private static let artWidthLogo: CGFloat = 250
    private static let artWidthFigure: CGFloat = 320

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            // on home-button phones the controls and text sit inside the ring
            let fit = HaloFit(safeTop: safe.top, thumbnail: thumbnail)
            ZStack {
                HaloPicture(era: model.era)
                if !saverLook { scene }
                HaloFade(tint: model.era.tint, from: 0.58)
                light(safe: safe, fit: fit)
                VStack(spacing: 0) {
                    closeRow.padding(.top, fit.lift / 2)
                    Spacer(minLength: 0)
                    meta
                    controls
                }
                .padding(.bottom, 4 + fit.lift)
            }
            .foregroundStyle(.white)
        }
        .background(Color.black)
        .skinSwapHold(model.actions.openSwap)
        .allowsHitTesting(!thumbnail)
    }

    // MARK: the logo behind the figure (only when the era has them; otherwise the cover alone)

    @ViewBuilder private var scene: some View {
        GeometryReader { geo in
            let h = geo.size.height
            if model.era.source(.logo) == .logo {
                SkinArtView(era: model.era, slot: .logo, skin: HaloStyle.look)
                    .frame(width: Self.artWidthLogo, height: 90)
                    .shadow(color: HaloStyle.accent(model.era.tint).opacity(0.4), radius: 18)
                    .position(x: geo.size.width / 2, y: h * 0.36)
            }
            if model.era.source(.figure) == .figure {
                SkinArtView(era: model.era, slot: .figure)
                    .frame(width: Self.artWidthFigure, height: h * 0.62)
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.76), .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                    .position(x: geo.size.width / 2, y: h * 0.35 + h * 0.31)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: the edge light and its two times

    private func light(safe: EdgeInsets, fit: HaloFit) -> some View {
        SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
            let fraction = model.duration > 0 ? min(1, max(0, t / model.duration)) : 0
            GeometryReader { geo in
                let size = geo.size
                ZStack {
                    HaloFrame(weights: [1], progress: fraction, levels: model.levels, tint: model.era.tint,
                              touch: .scrub { model.actions.seek($0 * model.duration) })
                        .padding(.top, fit.ringTop)   // drawing and touch share this smaller box
                    if model.song != nil {
                        elapsedLabel(t, fraction: fraction, size: size, safe: safe, fit: fit)
                        Text(SkinText.remaining(elapsed: t, duration: model.duration))
                            .font(HaloStyle.font(HaloToken.sizeSmall, .medium).monospacedDigit())
                            .modifier(HaloPill(tint: model.era.tint))
                            .position(x: size.width - HaloToken.margin - 18,
                                      y: size.height - safe.bottom - fit.lift - 4 - HaloToken.capsuleHeight - 22)
                    }
                }
            }
            .ignoresSafeArea()
        }
    }

    /// "1:16" just inside the playhead, kept clear of the controls and the top row.
    private func elapsedLabel(_ t: Double, fraction: Double, size: CGSize, safe: EdgeInsets,
                              fit: HaloFit) -> some View {
        let edge = HaloEdge(size: CGSize(width: size.width, height: size.height - fit.ringTop))
        let s = edge.sample(CGFloat(fraction) * edge.perimeter)
        let x = min(size.width - HaloToken.margin - 20, max(HaloToken.margin + 16, s.point.x + s.inward.dx * 38))
        let y = min(size.height - safe.bottom - fit.lift - 190,
                    max(safe.top + 60 + fit.lift / 2, fit.ringTop + s.point.y + s.inward.dy * 38))
        return Text(SkinText.clock(t))
            .font(HaloStyle.font(HaloToken.sizeSmall, .medium).monospacedDigit())
            .modifier(HaloPill(tint: model.era.tint))
            .position(x: x, y: y)
    }

    // MARK: controls

    private var closeRow: some View {
        HStack {
            Spacer()
            Button(action: model.actions.close) {
                Image(systemName: "chevron.down").font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("skinClose")
            .haloShadow(model.era.tint)
        }
        .padding(.trailing, HaloToken.margin - 14)
        .padding(.top, 4)
    }

    private var meta: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(model.song?.title ?? "Nothing playing")
                    .font(HaloStyle.font(HaloToken.sizeTitle, .semibold)).tracking(-0.4)
                    .lineLimit(1).minimumScaleFactor(0.8)
                if let v = model.song?.version {
                    Text(v).font(HaloStyle.font(HaloToken.sizeSmall, .semibold))
                        .foregroundStyle(HaloStyle.accent(model.era.tint))
                }
            }
            Text(model.song?.credit ?? "Pick a song from Home")
                .font(HaloStyle.font(HaloToken.sizeMeta, .medium))
                .foregroundStyle(.white.opacity(0.85)).lineLimit(1)
        }
        .haloShadow(model.era.tint)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, HaloToken.margin)
        .padding(.bottom, 16)
    }

    private var controls: some View {
        HStack(spacing: 0) {
            SkinLikeButton(model: model, tint: .white)
                .padding(.leading, HaloToken.margin - 14)
            Spacer(minLength: 0)
            GlassPanel(corner: HaloToken.capsuleHeight / 2) {
                HStack(spacing: 30) {
                    Button(action: model.actions.previous) {
                        Image(systemName: "backward.end.fill").font(.system(size: 24)).frame(width: 52, height: 52)
                    }
                    .accessibilityLabel("Previous").accessibilityIdentifier("previousButton")
                    Button(action: model.actions.playPause) {
                        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30)).frame(width: 52, height: 52)
                    }
                    .accessibilityLabel(model.isPlaying ? "Pause" : "Play").accessibilityIdentifier("playPauseButton")
                    Button(action: model.actions.next) {
                        Image(systemName: "forward.end.fill").font(.system(size: 24)).frame(width: 52, height: 52)
                    }
                    .accessibilityLabel("Next").accessibilityIdentifier("nextButton")
                }
                .buttonStyle(.plain)
                .frame(width: HaloToken.capsuleWidth, height: HaloToken.capsuleHeight)
            }
            .frame(width: HaloToken.capsuleWidth, height: HaloToken.capsuleHeight)
            Spacer(minLength: 0)
            Button(action: model.actions.openMore) {
                Image(systemName: "ellipsis").font(.system(size: 22)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("More").accessibilityIdentifier("skinMore")
            .padding(.trailing, HaloToken.margin - 14)
        }
    }
}
