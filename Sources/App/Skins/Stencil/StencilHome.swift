import SwiftUI

// Stencil: Home. The artist's name on top, then a poster stack: each era is its own logo cut out of its picture,
// nearly the full width, with its name and song count underneath. Every fourth one is pushed to the right.
// A thin logo is shown as it is. A glass bar at the foot holds the mini-player (its small logo as a window)
// and Home / Library / Search.
struct StencilHomeView: View {
    let model: HomeScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                progressLine(shown: model.playing != nil, accent: StencilStyle.accent(model.playing?.tint)).padding(.bottom, 16)
                ForEach(Array(model.eras.enumerated()), id: \.element.id) { i, item in
                    poster(item, index: i)
                }
                if model.eras.isEmpty { empty }
            }
            .padding(.bottom, 170)   // the last poster can scroll clear of the bar
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .bottom) { bar }
        .foregroundStyle(StencilStyle.ink)
        .background { (saverLook ? Color.black : StencilStyle.ground).ignoresSafeArea() }
        .allowsHitTesting(!thumbnail)
    }

    // MARK: header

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


    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            title
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                SkinShelfButton(model: model) { doorIcon("cube") }
                SkinMadeForYouButton(model: model) { doorIcon("sparkles") }
            }
        }
        .padding(.horizontal, StencilStyle.edge)
        .padding(.top, 12).padding(.bottom, 20)
    }

    private func doorIcon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 22, weight: .heavy))
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.artistName)
                .font(StencilStyle.display(64, .heavy)).tracking(0.5)
                .textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.5)
            Text(model.totalSongs == 1 ? "1 song" : "\(model.totalSongs) songs")
                .font(StencilStyle.text(14)).foregroundStyle(StencilStyle.dim)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: one era

    private func poster(_ item: HomeEra, index: Int) -> some View {
        let pushed = index % 4 == 3
        // the box hugs the letters: the logo's own shape, else about half a box height per letter of the name
        let wordAspect = 0.5 * Double(max(3, item.era.albumTitle.count))
        let aspect = min(6, max(1.8, StencilStyle.logoAsset(item.era)?.aspect ?? wordAspect))
        return Button { model.openAlbum(item.id) } label: {
            VStack(alignment: pushed ? .trailing : .leading, spacing: 6) {
                StencilWindow(era: item.era, kind: .scene, thin: .plain)
                    .aspectRatio(aspect, contentMode: .fit)
                    .frame(maxHeight: 170)
                    .padding(.leading, pushed ? 96 : 0)
                caption(item)
            }
            .padding(.horizontal, StencilStyle.edge)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: pushed ? .trailing : .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.era.albumTitle), \(item.songCount == 1 ? "1 song" : "\(item.songCount) songs")")
        .accessibilityIdentifier("stencil.\(item.id)")
    }

    /// "DC2  31 songs": the era's name in white, the count dimmer; the playing one marked in the accent.
    private func caption(_ item: HomeEra) -> some View {
        HStack(spacing: 10) {
            Text(item.era.title).font(StencilStyle.text(15, .semibold)).lineLimit(1)
            Text(item.songCount == 1 ? "1 song" : "\(item.songCount) songs")
                .font(StencilStyle.text(15)).foregroundStyle(StencilStyle.dim)
            if item.isPlaying {
                Text("playing").font(StencilStyle.text(13, .medium))
                    .foregroundStyle(StencilStyle.accent(item.era.tint))
            }
        }
    }

    private var empty: some View {
        Text("Nothing here yet. Add music and each album shows up as a stencil of its own logo.")
            .font(StencilStyle.text(15)).foregroundStyle(StencilStyle.dim)
            .padding(.horizontal, StencilStyle.edge).padding(.top, 60)
    }

    // MARK: the bar: mini-player on top, the three places under it

    private var bar: some View {
        let accent = StencilStyle.accent((model.playing ?? model.eras.first?.era)?.tint)
        return GlassPanel(corner: 30) {
            VStack(spacing: 0) {
                if let era = model.playing, let song = model.playingSong {
                    HStack(spacing: 0) {
                        SkinHomeMiniOpen(model: model) {
                            HStack(spacing: 12) {
                                StencilWindow(era: era, kind: .scene, thin: .word)
                                    .frame(width: 88, height: 40)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(song.title).font(StencilStyle.text(15, .semibold)).lineLimit(1)
                                    Text(song.credit).font(StencilStyle.text(12))
                                        .foregroundStyle(StencilStyle.dim).lineLimit(1)
                                }
                                Spacer(minLength: 4)
                            }
                            .frame(minHeight: 44)
                        }
                        SkinHomePlayPause(model: model, color: StencilStyle.ink, size: 20)
                    }
                    .padding(.leading, 14).padding(.trailing, 6)
                    Rectangle().fill(StencilStyle.hair).frame(height: 1).padding(.horizontal, 14)
                }
                SkinHomeTabRow(model: model, font: StencilStyle.text(11, .medium), on: accent,
                               off: StencilStyle.ink.opacity(0.7))
                    .padding(.horizontal, 8)
            }
            .padding(.vertical, 4)
            // nearly opaque, so no caption shows through behind the tab labels
            .background(RoundedRectangle(cornerRadius: 30, style: .continuous).fill(StencilStyle.ground.opacity(0.88)))
        }
        .foregroundStyle(StencilStyle.ink)
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .modifier(SkinBarGround(ground: saverLook ? Color.black : StencilStyle.ground))
    }
}
