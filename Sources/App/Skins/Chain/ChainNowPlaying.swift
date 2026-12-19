import SwiftUI

// Chain: Now Playing. The pendant hangs from the top edge, caught mid-swing; the song sits under it.
struct ChainNowPlayingView: View {
    let model: NowPlayingScreenModel
    @Environment(\.saverLook) private var saverLook

    var body: some View {
        let accent = ChainStyle.accent(model.era)
        GeometryReader { geo in
            ZStack(alignment: .top) {
                background
                ChainSwing(bpm: model.song?.bpm, playing: model.isPlaying) {
                    ChainPendantArt(era: model.era, height: geo.size.height * 0.52)
                }
                .frame(height: geo.size.height * 0.52)
                .offset(y: -8)
                .ignoresSafeArea(edges: .top)

                VStack(spacing: 0) {
                    HStack {
                        closeButton
                        Spacer()
                    }
                    Spacer(minLength: 0)
                    details(accent: accent)
                }
            }
        }
        .skinSwapHold(model.actions.openSwap)
    }

    private var background: some View {
        ZStack {
            if saverLook {
                Color.black
            } else {
                ChainStyle.ground
                SkinBlurredCover(era: model.era, darken: 0.2)
                ChainStyle.veil.opacity(0.6)
                LinearGradient(colors: [.clear, ChainStyle.ground.opacity(0.9)], startPoint: .center, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
    }

    private var closeButton: some View {
        Button(action: model.actions.close) {
            Image(systemName: "chevron.down")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .stillMaterial(in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .padding(.leading, 16)
        .accessibilityLabel("Close")
        .accessibilityIdentifier("skinCloseButton")
    }

    private func details(accent: Color) -> some View {
        let song = model.song
        return VStack(alignment: .leading, spacing: 0) {
            SkinArtView(era: model.era, slot: .logo, skin: .chain, titleSize: 30)
                .frame(maxWidth: 236, maxHeight: 56, alignment: .leading)
                .padding(.bottom, 10)

            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(song?.title ?? model.era.albumTitle)
                            .font(ChainStyle.font(28, .semibold, relativeTo: .title))
                            .tracking(-0.4)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                        if let v = song?.version {
                            Text("[\(v)]").font(ChainStyle.font(15)).foregroundStyle(.white.opacity(0.66))
                        }
                    }
                    Text(song?.credit ?? model.era.artist)
                        .font(ChainStyle.font(15))
                        .foregroundStyle(.white.opacity(0.66))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                Spacer(minLength: 0)
                SkinLikeButton(model: model, tint: accent)
            }

            SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
                VStack(spacing: 6) {
                    SkinShapeBar(levels: model.levels, progress: model.duration > 0 ? t / model.duration : 0,
                                 style: .mirror, accent: accent, onSeek: { model.actions.seek($0 * model.duration) })
                        .frame(height: 48)
                    HStack {
                        Text(SkinText.clock(t))
                        Spacer()
                        if let bpm = song?.bpm { Text("\(Int(bpm.rounded())) BPM").foregroundStyle(.white.opacity(0.5)) }
                        Spacer()
                        Text(SkinText.remaining(elapsed: t, duration: model.duration))
                    }
                    .font(ChainStyle.font(11).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.72))
                }
                .padding(.top, 14)
            }

            HStack { Spacer(); SkinTransport(model: model, tint: .white, playSize: 72); Spacer() }
                .padding(.top, 10)

            if model.next != nil {
                GlassPanel(corner: 28) {
                    SkinNextPeek(next: model.next, font: ChainStyle.font(15), action: model.actions.openQueue)
                        .padding(.horizontal, 20)
                }
                .padding(.top, 8)
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
    }
}
