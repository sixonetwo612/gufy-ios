import SwiftUI

// Halo: Home. One era per page, swiped up and down; each page is the era's picture, full-bleed, with its name
// logo, its song count, a Play button and a round button that opens the album. The edge light is the whole collection: one part per era, sized by
// its song count, the current page's part marked. A column of five pendants inside the right edge is the page
// index (tap one to go there). The dock holds the mini-player and the Home / Library / Search row.
struct HaloHomeView: View {
    let model: HomeScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.stillLook) private var still
    @Environment(\.saverLook) private var saverLook
    @Environment(\.scenePhase) private var scenePhase
    @State private var pageID: String?

    private var currentIndex: Int? { model.eras.firstIndex { $0.id == pageID } }
    private var tint: RGBColor? { currentIndex.flatMap { model.eras[$0].era.tint } ?? model.eras.first?.era.tint }
    private var hasMini: Bool { model.playing != nil && model.playingSong != nil }

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            // Phones with a home button have no bottom inset, so the ring would cross the tabs and the clock.
            // There the tabs and text move up inside the ring, and the ring starts under the status bar.
            // (Thumbnails have no insets on any phone, so they keep the normal layout.)
            let square = !thumbnail && safe.bottom < 1
            let lift = square ? HaloToken.edgeInset + HaloToken.currentPartLength + 4 : 0
            let ringTop = square ? safe.top : 0
            ZStack {
                Color.black.ignoresSafeArea()
                if model.eras.isEmpty {
                    Text("No eras yet. Add an album and its light will show up here.")
                        .font(HaloStyle.font(HaloToken.sizeMeta)).foregroundStyle(.white.opacity(0.8))
                        .multilineTextAlignment(.center).padding(HaloToken.margin)
                } else {
                    pages(safe: safe, lift: lift)
                    if let i = currentIndex, model.eras[i].isPlaying, model.playingDuration > 0 {
                        // The shown era is the playing one: the playhead follows the song.
                        SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
                            HaloFrame(weights: model.eras.map { Double(max(1, $0.songCount)) }, current: currentIndex,
                                      progress: min(1, max(0, t / model.playingDuration)), tint: tint,
                                      touch: .pick { go(to: $0) })
                                .padding(.top, ringTop)
                                .ignoresSafeArea()
                        }
                    } else {
                        HaloFrame(weights: model.eras.map { Double(max(1, $0.songCount)) }, current: currentIndex,
                                  progress: HaloToken.headInPart, tint: tint,
                                  touch: .pick { go(to: $0) })
                            .padding(.top, ringTop)
                            .ignoresSafeArea()
                    }
                    // short phones have room for three pendants only
                    pendants(limit: geo.size.height < 700 ? 3 : 5)
                }
                dock().padding(.bottom, lift)
            }
            .foregroundStyle(.white)
        }
        .allowsHitTesting(!thumbnail)
        .onAppear {
            if pageID == nil { pageID = (model.eras.first { $0.isPlaying } ?? model.eras.first)?.id }
        }
    }

    private func go(to index: Int) {
        guard model.eras.indices.contains(index) else { return }
        let id = model.eras[index].id
        let animate = StillRule.mayAnimate(still: still, reduceMotion: reduceMotion, playing: true,
                                           sceneActive: scenePhase == .active, thumbnail: thumbnail)
        if animate { withAnimation(.easeOut(duration: 0.2)) { pageID = id } } else { pageID = id }
    }

    // MARK: pages

    private func pages(safe: EdgeInsets, lift: CGFloat) -> some View {
        let bottom = safe.bottom + lift + HaloToken.tabHeight + (hasMini ? HaloToken.miniHeight + 8 : 0) + 12
        return ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(model.eras) { item in
                    page(item, bottom: bottom, top: safe.top)
                        .containerRelativeFrame([.horizontal, .vertical])
                        .id(item.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $pageID)
        .scrollIndicators(.hidden)
        .ignoresSafeArea()
    }

    private func page(_ item: HomeEra, bottom: CGFloat, top: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            HaloPicture(era: item.era)
            HaloFade(tint: item.era.tint, from: 0.5)
            SkinArtView(era: item.era, slot: .logo, skin: HaloStyle.look, titleSize: 56)
                .frame(maxWidth: 330, maxHeight: 140)
                .shadow(color: HaloStyle.dark(item.era.tint, level: 0.04).opacity(saverLook ? 0 : 0.55), radius: 14)
                .frame(maxWidth: .infinity)
                .padding(.top, top + 88)   // clear of the pendant column
                .accessibilityLabel(item.era.albumTitle)
            VStack(alignment: .leading, spacing: 4) {
                Spacer(minLength: 0)
                Text("\(item.songCount) \(item.songCount == 1 ? "song" : "songs")")
                    .font(HaloStyle.font(HaloToken.sizeTitle, .semibold)).tracking(-0.4)
                Text(sub(item)).font(HaloStyle.font(HaloToken.sizeMeta, .medium)).foregroundStyle(.white.opacity(0.85))
                // the Play button says less when the row would not fit the phone
                ViewThatFits(in: .horizontal) {
                    buttonRow(item, playLabel: playTitle(item))
                    buttonRow(item, playLabel: "Play album")
                    buttonRow(item, playLabel: "Play")
                }
                .padding(.top, 12)
            }
            .haloShadow(item.era.tint)
            .padding(.horizontal, HaloToken.margin)
            .padding(.bottom, bottom)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
    }

    private func buttonRow(_ item: HomeEra, playLabel: String) -> some View {
        HStack(spacing: 10) {
            GlassCapsuleButton(title: playLabel, systemImage: "play.fill",
                               font: HaloStyle.font(HaloToken.sizeButton, .semibold), id: "haloPlay.\(item.id)") {
                model.playEra(item.id)
            }
            GlassCircleButton(systemImage: "square.stack", size: 48, label: "Open \(item.era.albumTitle)",
                              id: "haloOpen.\(item.id)") {
                model.openAlbum(item.id)
            }
            GlassCircleButton(systemImage: "cube", size: 48, label: "Album shelf", id: "skinShelf",
                              action: model.openShelf)
            GlassCircleButton(systemImage: "sparkles", size: 48, label: "Made for you", id: "skinMadeForYou",
                              action: model.openMadeForYou)
        }
    }

    private func sub(_ item: HomeEra) -> String {
        var parts = [item.era.albumTitle]
        if let y = item.year { parts.append(String(y)) }
        if item.isPlaying { parts.append("playing now") }
        return parts.joined(separator: ", ")
    }

    private func playTitle(_ item: HomeEra) -> String {
        item.era.albumTitle.count <= 14 ? "Play \(item.era.albumTitle)" : "Play album"
    }

    // MARK: page index: up to five pendants inside the right edge

    private func pendants(limit: Int) -> some View {
        let count = model.eras.count
        let cur = currentIndex ?? 0
        let first = max(0, min(cur - 1, count - limit))
        let shown = Array(first..<min(count, first + limit))
        return VStack(spacing: 4) {
            ForEach(shown, id: \.self) { i in
                let item = model.eras[i]
                let isCur = i == cur
                let size: CGFloat = isCur ? 76 : 56   // chain included
                Button { go(to: i) } label: {
                    pendant(item.era)
                        .frame(width: size, height: size)
                        .shadow(color: isCur && !still ? HaloStyle.accent(item.era.tint).opacity(0.6) : .clear, radius: 8)
                        .opacity(isCur ? 1 : 0.8)
                        .frame(width: 76, height: size)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.era.albumTitle)
                .accessibilityIdentifier("haloPage.\(item.id)")
            }
        }
        .padding(.vertical, 8)
        // one dark capsule behind the whole column, so every pendant reads on any picture
        .background(Capsule().fill(saverLook ? Color.black : HaloStyle.dark(tint).opacity(0.6)))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .padding(.trailing, HaloToken.margin)   // clear of the edge light
    }

    /// The pendant when the era has one; else the picture in a small round crop.
    @ViewBuilder private func pendant(_ era: SkinEraArt) -> some View {
        if era.source(.pendant) == .pendant {
            SkinArtView(era: era, slot: .pendant, contentMode: .fit)
        } else {
            SkinArtView(era: era, slot: .cover, contentMode: .fill, round: true)
        }
    }

    // MARK: dock: mini-player and the Home / Library / Search row

    private func dock() -> some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            if let era = model.playing, let song = model.playingSong {
                GlassPanel(corner: HaloToken.miniHeight / 2) {
                    HStack(spacing: 12) {
                        SkinHomeMiniOpen(model: model) {
                            HStack(spacing: 12) {
                                SkinArtView(era: era, slot: .cover, contentMode: .fill)
                                    .frame(width: 40, height: 40)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(song.title).font(HaloStyle.font(HaloToken.sizeButton, .semibold)).lineLimit(1)
                                    Text(era.albumTitle).font(HaloStyle.font(HaloToken.sizeSmall, .medium))
                                        .foregroundStyle(.white.opacity(0.78)).lineLimit(1)
                                }
                                Spacer(minLength: 8)
                            }
                        }
                        SkinHomePlayPause(model: model, color: .white, size: 20)
                    }
                    .padding(.leading, 12).padding(.trailing, 8)
                    .frame(height: HaloToken.miniHeight)
                }
                .padding(.horizontal, HaloToken.margin - 14)
            }
            SkinHomeTabRow(model: model, font: HaloStyle.font(HaloToken.sizeTab, .medium),
                           on: HaloStyle.accent(tint), off: .white.opacity(0.75))
                .padding(.horizontal, HaloToken.margin)
                .haloShadow(tint)
        }
    }
}
