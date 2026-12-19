import SwiftUI

// Sandwich, Now Playing: scene, then the name logo, then the cut-out figure in front of it; the song
// controls sit below on one glass panel. Signature motion: the three layers settle into place at
// slightly different offsets when the screen appears (off with Reduce Motion and in thumbnails).
struct SandwichNowPlaying: View {
    let model: NowPlayingScreenModel

    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.stillLook) private var still
    @Environment(\.saverLook) private var saverLook
    @State private var settled = false

    private var animated: Bool { !thumbnail && !reduceMotion && !still }

    var body: some View {
        let palette = SandwichPalette(model.era)
        ZStack {
            (saverLook ? Color.black : palette.dark).ignoresSafeArea()
            layers(palette)
                .ignoresSafeArea()
                .skinSwapHold(model.actions.openSwap)
            VStack(spacing: 0) {
                HStack {
                    SandwichIconButton(systemImage: "chevron.down", label: "Close", id: "skinClose", action: model.actions.close)
                    Spacer()
                }
                .padding(.horizontal, 12)
                Spacer(minLength: 0)
                controls(palette)
                SkinNextPeek(next: model.next, font: .sandwich(13), action: model.actions.openQueue)
                    .padding(.horizontal, 24)
            }
        }
        .onAppear {
            guard animated else { settled = true; return }
            withAnimation(.easeOut(duration: 0.25)) { settled = true }
        }
    }

    // MARK: the three layers

    private func layers(_ palette: SandwichPalette) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let move = animated && !settled
            let hasFigure = model.era.source(.figure) == .figure
            ZStack(alignment: .top) {
                // 1. the scene, fading into the dark
                if !saverLook {
                    SkinArtView(era: model.era, slot: .scene, contentMode: .fill)
                        .frame(width: w, height: h * 0.72)
                        .clipped()
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
                                             startPoint: .top, endPoint: .bottom))
                        .scaleEffect(move ? 1.05 : 1)
                        .frame(maxHeight: .infinity, alignment: .top)
                    LinearGradient(colors: [palette.dark.opacity(0.8), palette.dark.opacity(0.3), .clear],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: h * 0.35)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
                // 2. the name logo
                SkinArtView(era: model.era, slot: .logo, skin: .sandwich, titleSize: 56)
                    .frame(width: w - 48, height: h * 0.14)
                    .shadow(color: saverLook ? .clear : palette.accent.opacity(0.5), radius: 12)
                    .padding(.top, h * 0.13)
                    .offset(y: move ? -8 : 0)
                // 3. the figure, in front of the logo; its feet fade into the dark
                if hasFigure {
                    SandwichFigure(era: model.era)
                        .frame(width: w, height: h * 0.56)
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0.72), .init(color: .clear, location: 0.97)],
                                             startPoint: .top, endPoint: .bottom))
                        .shadow(color: .black.opacity(0.6), radius: 12, y: 6)
                        .padding(.top, h * 0.16)
                        .offset(y: move ? 14 : 0)
                } else {
                    SandwichFigure(era: model.era, cardSize: w * 0.5)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, 24)
                        .padding(.top, h * 0.2)
                        .offset(y: move ? 14 : 0)
                }
                // the dark under the controls
                LinearGradient(colors: [.clear, (saverLook ? Color.black : palette.dark).opacity(0.45), (saverLook ? Color.black : palette.dark).opacity(0.8)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: h * 0.55)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
            }
            .frame(width: w, height: h, alignment: .top)
        }
    }

    // MARK: the glass panel with the song and its controls

    private func controls(_ palette: SandwichPalette) -> some View {
        let song = model.song
        let title = song?.title ?? model.era.albumTitle
        let credit = song?.credit ?? model.era.artist
        var facts: [String] = []
        if let bpm = song?.bpm { facts.append("\(Int(bpm.rounded())) BPM") }
        if let q = song?.quality { facts.append(q) }
        let factsLine = facts.joined(separator: ", ")
        let panel = RoundedRectangle(cornerRadius: 30, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.sandwich(30, .bold)).tracking(-0.6)
                    .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                if let v = song?.version { SandwichVersionBadge(text: v, accent: palette.accent) }
                Spacer(minLength: 0)
                SkinLikeButton(model: model, tint: palette.accent).padding(.trailing, -8)
            }
            Text(credit).font(.sandwich(13)).foregroundStyle(.white.opacity(0.66)).lineLimit(1)
            if !factsLine.isEmpty {
                Text(factsLine).font(.sandwich(12, .medium)).foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1).padding(.top, 2)
            }
            SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
                VStack(spacing: 2) {
                    SkinShapeBar(levels: model.levels, progress: model.duration > 0 ? min(1, t / model.duration) : 0,
                                 accent: palette.accent, onSeek: { model.actions.seek($0 * model.duration) })
                        .frame(height: 40)
                    HStack {
                        Text(SkinText.clock(t))
                        Spacer()
                        Text(SkinText.remaining(elapsed: t, duration: model.duration))
                    }
                    .font(.sandwich(12, .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.72))
                }
                .padding(.top, 8)
            }
            SkinTransport(model: model, playSize: 68)
                .frame(maxWidth: .infinity)
                .padding(.top, 6)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background {
            ZStack {
                if still {
                    // Still (Saver or Low Power Mode): a solid panel, no material.
                    panel.fill(Velvet.Color.bar)
                } else {
                    panel.fill(.ultraThinMaterial).fxMarker(.blur)
                    panel.fill(LinearGradient(colors: [.white.opacity(0.14), palette.dark.opacity(0.34), .white.opacity(0.06)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                panel.strokeBorder(.white.opacity(0.22), lineWidth: 1)
            }
        }
        .padding(.horizontal, 12)
    }
}
