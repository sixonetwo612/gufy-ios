import SwiftUI

// Stencil: the album page. Three slats of the era's logo, all windows onto one picture, like a blind in front
// of one scene; the cut-out figure steps out in front of them. Then the facts, Play and Shuffle as clear glass,
// and the song list with no panel. The song playing has its title set large and filled with the cover.
struct StencilAlbumView: View {
    let model: AlbumScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook
    @State private var fat: Bool?

    private static let heroHeight: CGFloat = 330

    var body: some View {
        let accent = StencilStyle.accent(model.era.tint)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero
                    .padding(.top, 52)
                facts
                    .padding(.horizontal, StencilStyle.edge)
                    .padding(.top, 8)
                progressLine(shown: model.playingID != nil, accent: accent).padding(.top, 10)
                buttons
                    .padding(.horizontal, StencilStyle.edge)
                    .padding(.top, 16)
                // in its own stack, so the gap goes above the list once, not on every row
                VStack(alignment: .leading, spacing: 0) { songs(accent: accent) }
                    .padding(.top, 20)
                Color.clear.frame(height: 24)
            }
            .foregroundStyle(StencilStyle.ink)
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .topLeading) {
            if let back = model.back {
                Button(action: back) {
                    Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.black.opacity(0.5)))
                        .overlay(Circle().strokeBorder(StencilStyle.hair, lineWidth: 1))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(StencilStyle.ink)
                .accessibilityLabel("Back").accessibilityIdentifier("skinBack")
                .padding(.leading, 12).padding(.top, 4)
            }
        }
        .background { (saverLook ? Color.black : StencilStyle.dark(model.era.tint, level: 0.05)).ignoresSafeArea() }
        .stencilChecksLogo(of: model.era, fat: $fat)
        .allowsHitTesting(!thumbnail)
    }

    // MARK: the slats and the figure

    private var hero: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .bottomTrailing) {
                StencilPicture(era: model.era, kind: .scene)
                    .frame(width: w, height: h)
                    .mask {
                        VStack(spacing: 8) {
                            ForEach(0..<3, id: \.self) { _ in
                                StencilLetters(era: model.era, word: fat == false)
                                    .frame(width: w - 24, height: (h - 16) / 3)
                            }
                        }
                        .frame(width: w, height: h)
                    }
                    .modifier(StencilEdge())
                if model.era.source(.figure) == .figure {
                    SkinArtView(era: model.era, slot: .figure)
                        .frame(width: w * 0.5, height: h)
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                                             startPoint: .top, endPoint: .bottom))
                        .shadow(color: .black.opacity(saverLook ? 0 : 0.5), radius: 8, y: 4)
                }
            }
            .frame(width: w, height: h)
        }
        .frame(height: Self.heroHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.era.albumTitle)
    }

    // MARK: facts and buttons

    /// A thin line of how far the playing song is, laid out like the other facts. Hidden unless `shown`.
    @ViewBuilder
    private func progressLine(shown: Bool, accent: Color) -> some View {
        if shown && model.playingDuration > 0 {
            SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
                let f = min(1, max(0, t / model.playingDuration))
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(StencilStyle.hair)
                        Rectangle().fill(accent).frame(width: geo.size.width * f)
                    }
                }
                .frame(height: 2)
            }
            .padding(.horizontal, StencilStyle.edge)
            .accessibilityElement().accessibilityLabel("Song progress")
            .accessibilityIdentifier("stencilProgressLine")
        }
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.facts.first ?? model.era.albumTitle)
                .font(StencilStyle.display(40, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
            if model.facts.count > 1 {
                Text(model.facts.dropFirst().joined(separator: ". "))
                    .font(StencilStyle.text(14)).foregroundStyle(StencilStyle.dim).lineLimit(2)
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            GlassCapsuleButton(title: "Play", systemImage: "play.fill", font: StencilStyle.text(16, .semibold),
                               id: "albumPlay", action: model.playAll)
            GlassCapsuleButton(title: "Shuffle", systemImage: "shuffle", font: StencilStyle.text(16, .semibold),
                               id: "albumShuffle", action: model.shuffle)
            Spacer(minLength: 0)
        }
    }

    // MARK: the song list

    @ViewBuilder private func songs(accent: Color) -> some View {
        if model.tracks.isEmpty {
            Text("No songs here yet. Add some and they line up under the letters.")
                .font(StencilStyle.text(14)).foregroundStyle(StencilStyle.dim)
                .padding(.horizontal, StencilStyle.edge)
        } else {
            ForEach(Array(model.tracks.enumerated()), id: \.element.id) { i, song in
                row(song, index: i, on: song.id == model.playingID, accent: accent)
            }
        }
    }

    private func row(_ song: SkinSong, index: Int, on: Bool, accent: Color) -> some View {
        let title = song.version.map { "\(song.title) [\($0)]" } ?? song.title
        return Button { model.play(index) } label: {
            HStack(alignment: .center, spacing: 0) {
                Text("\(song.number ?? index + 1)")
                    .font(StencilStyle.text(14, .medium).monospacedDigit())
                    .foregroundStyle(on ? accent : StencilStyle.dim)
                    .frame(width: 36, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    if on {
                        filledTitle(title, accent: accent)
                        Text(song.credit).font(StencilStyle.text(13)).foregroundStyle(StencilStyle.dim).lineLimit(1)
                    } else {
                        Text(title).font(StencilStyle.text(17, .medium)).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Text(SkinText.clock(song.duration))
                    .font(StencilStyle.text(14, .medium).monospacedDigit())
                    .foregroundStyle(on ? accent : StencilStyle.dim)
            }
            .padding(.horizontal, StencilStyle.edge)
            .padding(.vertical, on ? 12 : 0)
            .frame(minHeight: on ? 76 : 52)
            .overlay(alignment: .top) { Rectangle().fill(StencilStyle.hair).frame(height: 1).padding(.horizontal, StencilStyle.edge) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("skinTrack.\(index)")
    }

    /// The playing song's title in big letters filled with the cover (a plain accent colour on the Saver look).
    @ViewBuilder private func filledTitle(_ title: String, accent: Color) -> some View {
        let font = StencilStyle.display(30, .heavy)
        if saverLook {
            Text(title).font(font).foregroundStyle(accent).lineLimit(1).minimumScaleFactor(0.6)
        } else {
            Text(title).font(font).lineLimit(1).minimumScaleFactor(0.6).opacity(0)
                .overlay {
                    StencilPicture(era: model.era, kind: .cover)
                        .brightness(0.2).saturation(1.2)
                        // lifted so dark pictures still read on the near-black ground
                        .overlay(Color.white.opacity(0.55))
                        .mask(alignment: .leading) {
                            Text(title).font(font).lineLimit(1).minimumScaleFactor(0.6)
                        }
                }
        }
    }
}
