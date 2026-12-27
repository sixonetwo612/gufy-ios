import SwiftUI

// Title card: Home, "Now showing". Title cards stacked edge to edge (200 pt of scene and logo, then a 40 pt strip
// with one plain line), the app name on top, a floating bar with the mini-player and Home / Library / Search.
struct TitleCardHomeView: View {
    let model: HomeScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                // room under the status bar and the app name, so the first logo is not under the header
                Color.clear.frame(height: 72)
                ForEach(model.eras) { item in card(item) }
                if model.eras.isEmpty { empty }
            }
            .padding(.bottom, 110)   // the last card can scroll clear of the bar
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .top) { header }
        .overlay(alignment: .bottom) { bar }
        .foregroundStyle(TitleCardStyle.ink)
        .background { (saverLook ? Color.black : TitleCardStyle.ground).ignoresSafeArea() }
        .allowsHitTesting(!thumbnail)
    }

    // MARK: header

    private var nameText: some View {
        Text(model.artistName)
            .font(TitleCardStyle.cond(34, .bold)).tracking(1)
            .textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.6)
    }

    private var nowShowing: some View {
        Text("Now showing").font(TitleCardStyle.text(13, .medium)).foregroundStyle(.white)
    }

    private func doorIcon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 20, weight: .medium))
    }

    private var header: some View {
        HStack(spacing: 8) {
            // on a narrow phone "Now showing" moves under the name
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    nameText
                    Spacer(minLength: 12)
                    nowShowing
                }
                VStack(alignment: .leading, spacing: 0) {
                    nameText
                    nowShowing
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            SkinShelfButton(model: model) { doorIcon("cube") }
            SkinMadeForYouButton(model: model) { doorIcon("sparkles") }
        }
        .padding(.horizontal, TitleCardStyle.edge)
        .padding(.top, 8).padding(.bottom, 24)
        .background(alignment: .top) {
            // a dark fade from the top edge so the name reads over any scene
            LinearGradient(colors: [TitleCardStyle.ground.opacity(0.85), TitleCardStyle.ground.opacity(0)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .top)
        }
        .shadow(color: .black.opacity(0.6), radius: 4, y: 1)
    }

    // MARK: one title card and its strip

    private func card(_ item: HomeEra) -> some View {
        Button { model.openAlbum(item.id) } label: {
            VStack(spacing: 0) {
                TitleCardFrame(era: item.era, logoWidth: 240, logoY: 0.55)
                    .frame(height: TitleCardStyle.cardHeightHome)
                strip(item)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.era.albumTitle), \(scenes(item.songCount))")
        .accessibilityIdentifier("titleCard.\(item.id)")
    }

    private func scenes(_ n: Int) -> String { n == 1 ? "1 scene" : "\(n) scenes" }

    /// "23 scenes, playing now" (the accent marks the playing one), else "23 scenes, 2024".
    private func strip(_ item: HomeEra) -> some View {
        HStack(spacing: 0) {
            Text(scenes(item.songCount))
            if item.isPlaying {
                Text(", ").foregroundStyle(TitleCardStyle.dim)
                Text("playing now").foregroundStyle(TitleCardStyle.accent(item.era.tint))
            } else if let year = item.year {
                Text(", " + String(year))
            }
            Spacer(minLength: 0)
        }
        .font(TitleCardStyle.text(13))
        .foregroundStyle(TitleCardStyle.dim)
        .padding(.horizontal, TitleCardStyle.edge)
        .frame(height: TitleCardStyle.stripHeight)
        .background(saverLook ? Color.black : TitleCardStyle.dark(item.era.tint))
    }

    private var empty: some View {
        Text("Nothing is showing yet. Add music and each album opens here as a title card.")
            .font(TitleCardStyle.text(15)).foregroundStyle(TitleCardStyle.dim)
            .padding(.horizontal, TitleCardStyle.edge).padding(.top, 140)
    }

    // MARK: floating bar: mini-player and the three places (the app's own bar is hidden here)

    private var bar: some View {
        let accent = TitleCardStyle.accent((model.playing ?? model.eras.first?.era)?.tint)
        return GlassPanel(corner: 29) {
            HStack(spacing: 0) {
                if let era = model.playing, let song = model.playingSong {
                    SkinHomeMiniOpen(model: model) {
                        HStack(spacing: 10) {
                            SkinArtView(era: era, slot: .cover, contentMode: .fill)
                                .frame(width: 42, height: 42)
                                .clipShape(Circle())
                            VStack(alignment: .leading, spacing: 1) {
                                Text(song.title).font(TitleCardStyle.text(15, .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                                Text(era.albumTitle).font(TitleCardStyle.text(11))
                                    .foregroundStyle(TitleCardStyle.dim).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                        }
                    }
                    SkinHomePlayPause(model: model, color: TitleCardStyle.ink, size: 20)
                    Rectangle().fill(TitleCardStyle.ink.opacity(0.22)).frame(width: 1, height: 26).padding(.horizontal, 4)
                }
                SkinHomeTabRow(model: model, font: TitleCardStyle.text(11, .medium), on: accent,
                               off: TitleCardStyle.ink.opacity(0.7), itemWidth: model.playing == nil ? nil : 48)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
        }
        .foregroundStyle(TitleCardStyle.ink)
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }
}
