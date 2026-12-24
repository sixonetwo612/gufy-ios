import SwiftUI

// Sandwich, Album: a banner of three layers (scene, logo, figure), with the figure's legs dropping
// over the page below the banner; facts and the Play / Shuffle pills sit to the left of the legs.
struct SandwichAlbum: View {
    let model: AlbumScreenModel
    @Environment(\.saverLook) private var saverLook

    var body: some View {
        let palette = SandwichPalette(model.era)
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                (saverLook ? Color.black : palette.dark).ignoresSafeArea()
                if !saverLook { SkinBlurredCover(era: model.era, darken: 0.6).ignoresSafeArea() }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        // 8 pt under the back button (it sits at twice the top inset + 2, and is 44 tall)
                        banner(width: w, logoTop: geo.safeAreaInsets.top * 2 + 54, palette: palette)
                        list(palette)
                    }
                }
                .ignoresSafeArea(edges: .top)
                if let back = model.back {
                    SandwichIconButton(systemImage: "chevron.left", label: "Back", id: "skinBack", action: back)
                        .padding(.leading, 12).padding(.top, geo.safeAreaInsets.top + 2)
                }
            }
        }
    }

    private func banner(width w: CGFloat, logoTop: CGFloat, palette: SandwichPalette) -> some View {
        let hasFigure = model.era.source(.figure) == .figure
        return ZStack(alignment: .topLeading) {
            // the scene, fading into the page
            if !saverLook {
                SkinArtView(era: model.era, slot: .scene, contentMode: .fill)
                    .frame(width: w, height: 400).clipped()
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.72), .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                    .allowsHitTesting(false)
                LinearGradient(colors: [palette.dark.opacity(0.85), palette.dark.opacity(0.4), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(width: w, height: 230).allowsHitTesting(false)
            }
            // the name logo: beside the figure, not behind it (its shoulder starts near the middle)
            SkinArtView(era: model.era, slot: .logo, skin: .sandwich, titleSize: 44)
                .frame(width: w * (hasFigure ? 0.46 : 0.66), height: 130, alignment: .topLeading)
                .padding(.leading, 20).padding(.top, logoTop)
                .allowsHitTesting(false)
            // facts and the two pills, to the left of the legs
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    if let first = model.facts.first {
                        Text(first).font(.sandwich(15, .semibold)).foregroundStyle(.white).lineLimit(1)
                    }
                    ForEach(Array(model.facts.dropFirst()), id: \.self) { fact in
                        Text(fact).font(.sandwich(12, .medium)).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
                    }
                }
                HStack(spacing: 8) {
                    SandwichPill(title: "Play", systemImage: "play.fill", accent: palette.accent, id: "albumPlay", action: model.playAll)
                    SandwichPill(title: "Shuffle", systemImage: "shuffle", id: "albumShuffle", action: model.shuffle)
                }
            }
            .padding(.leading, 20).padding(.top, 404)
            // the figure in front, its legs reaching over the page below the banner
            Group {
                if hasFigure {
                    SandwichFigure(era: model.era)
                        .frame(width: w * 0.62, height: 430)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, -16)
                        .padding(.top, 60)
                } else {
                    SandwichFigure(era: model.era, cardSize: w * 0.42)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, 24).padding(.top, 250)
                }
            }
            .allowsHitTesting(false)
        }
        .frame(width: w, height: 512, alignment: .topLeading)
    }

    private func list(_ palette: SandwichPalette) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(model.tracks.enumerated()), id: \.element.id) { i, song in
                SandwichTrackRow(song: song, index: i, isPlaying: song.id == model.playingID, accent: palette.accent) {
                    model.play(i)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 40)
    }
}

/// One song row: number (or play mark), title with its version, credit, length; a hairline above.
private struct SandwichTrackRow: View {
    let song: SkinSong
    let index: Int
    let isPlaying: Bool
    let accent: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                numberOrMark
                    .font(.sandwich(13)).monospacedDigit()
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(song.title).font(.sandwich(17, .semibold))
                            .foregroundStyle(isPlaying ? accent : Color.white).lineLimit(1)
                        if let v = song.version {
                            SandwichVersionBadge(text: v, accent: isPlaying ? accent : Color.white.opacity(0.7))
                        }
                    }
                    Text(song.credit).font(.sandwich(13)).foregroundStyle(.white.opacity(0.58)).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(SkinText.clock(song.duration)).font(.sandwich(13)).monospacedDigit().foregroundStyle(.white.opacity(0.62))
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.10)).frame(height: 1) }
            .overlay(alignment: .leading) {
                if isPlaying { Capsule().fill(accent).frame(width: 3).padding(.vertical, 8).offset(x: -20) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("skinTrack.\(index)")
    }

    @ViewBuilder private var numberOrMark: some View {
        if isPlaying { Image(systemName: "play.fill").foregroundStyle(accent) }
        else { Text("\(song.number ?? index + 1)").foregroundStyle(.white.opacity(0.55)) }
    }
}
