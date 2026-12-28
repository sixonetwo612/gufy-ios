import SwiftUI

// Halo: the album page. The picture fills the top, the name logo and one facts line sit on it, then Play and
// Shuffle as clear-glass capsules and the song list with no panel. The edge light is the album: one part per
// song, sized by its length; songs already heard are lit, the playing song shows its long bars. Tap a part to
// jump to that song.
// The playhead inside the playing song follows the song (SkinProgressReader); other songs keep the fixed dot.
struct HaloAlbumView: View {
    let model: AlbumScreenModel
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.saverLook) private var saverLook

    private static let heroHeight: CGFloat = 600
    private static let listTop: CGFloat = 356

    private var playingIndex: Int? { model.tracks.firstIndex { $0.id == model.playingID } }

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            // on home-button phones the ring starts under the status bar; its foot stays behind the mini player
            let fit = HaloFit(safeTop: safe.top, thumbnail: thumbnail)
            ZStack {
                (saverLook ? Color.black : HaloStyle.dark(model.era.tint)).ignoresSafeArea()
                ScrollView {
                    ZStack(alignment: .top) {
                        hero
                        header(top: safe.top)
                        list
                            .padding(.top, Self.listTop + safe.top)
                    }
                }
                .scrollIndicators(.hidden)
                .ignoresSafeArea(edges: .top)
                if playingIndex != nil && model.playingDuration > 0 {
                    // The playing song is on this album: the playhead follows the song.
                    SkinProgressReader(elapsed: model.elapsed, playing: model.isPlaying) { t in
                        HaloFrame(weights: model.tracks.map { max(1, $0.duration) }, current: playingIndex,
                                  progress: min(1, max(0, t / model.playingDuration)), tint: model.era.tint,
                                  touch: .pick { model.play($0) })
                            .padding(.top, fit.ringTop)
                            .ignoresSafeArea()
                    }
                } else {
                    HaloFrame(weights: model.tracks.map { max(1, $0.duration) }, current: playingIndex,
                              progress: HaloToken.headInPart, tint: model.era.tint,
                              touch: .pick { model.play($0) })
                        .padding(.top, fit.ringTop)
                        .ignoresSafeArea()
                }
                if let back = model.back {
                    HStack {
                        Button(action: back) {
                            Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold))
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Back").accessibilityIdentifier("skinBack")
                        .haloShadow(model.era.tint)
                        Spacer()
                    }
                    .padding(.leading, HaloToken.margin - 22)
                    .padding(.top, 4 + fit.lift / 2)   // clear of the ring's top corner
                    .frame(maxHeight: .infinity, alignment: .top)
                }
            }
            .foregroundStyle(.white)
        }
        .allowsHitTesting(!thumbnail)
    }

    /// The picture with a dark fade that starts near the buttons and is deep under the list.
    private var hero: some View {
        ZStack(alignment: .top) {
            GeometryReader { geo in
                if saverLook {
                    Color.black
                    SkinArtView(era: model.era, slot: .cover, contentMode: .fit)
                        .frame(width: geo.size.width - 96).frame(maxWidth: .infinity)
                        .padding(.top, 72)
                } else {
                    SkinArtView(era: model.era, slot: model.era.source(.scene) == .scene ? .scene : .cover,
                                contentMode: .fill, skin: HaloStyle.look)
                        .frame(width: geo.size.width, height: Self.heroHeight)
                        .clipped()
                }
            }
            .frame(height: Self.heroHeight)
            HaloFade(tint: model.era.tint, from: 0.6, to: 0.93, depth: 1).frame(height: Self.heroHeight)
        }
        .frame(height: Self.heroHeight)
        .clipped()
        .accessibilityHidden(true)
    }

    /// The name logo (or the title as text) at the top left, one facts line under it.
    private func header(top: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SkinArtView(era: model.era, slot: .logo, skin: HaloStyle.look, titleSize: 36)
                .frame(maxWidth: 240, alignment: .leading)
                .frame(height: 90)
                .shadow(color: HaloStyle.dark(model.era.tint, level: 0.04).opacity(saverLook ? 0 : 0.55), radius: 14)
                .accessibilityLabel(model.era.albumTitle)
            if let line = model.facts.first {
                Text(line).font(HaloStyle.font(HaloToken.sizeRow, .medium)).modifier(HaloPill(tint: model.era.tint))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, HaloToken.margin)
        .padding(.top, top + 56)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                GlassCapsuleButton(title: "Play", systemImage: "play.fill", tint: HaloStyle.accent(model.era.tint),
                                   font: HaloStyle.font(HaloToken.sizeButton, .semibold), id: "albumPlay",
                                   action: model.playAll)
                GlassCapsuleButton(title: "Shuffle", systemImage: "shuffle",
                                   font: HaloStyle.font(HaloToken.sizeButton, .semibold), id: "albumShuffle",
                                   action: model.shuffle)
            }
            .padding(.bottom, 16)
            if model.tracks.isEmpty {
                Text("No songs here yet. Add some and the light will count them.")
                    .font(HaloStyle.font(HaloToken.sizeMeta)).foregroundStyle(.white.opacity(0.75))
                    .padding(.vertical, 24)
            }
            ForEach(Array(model.tracks.enumerated()), id: \.element.id) { i, song in
                HaloTrackRow(song: song, index: i, playing: song.id == model.playingID, tint: model.era.tint) {
                    model.play(i)
                }
            }
            Color.clear.frame(height: 40)
        }
        .padding(.horizontal, HaloToken.margin)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
