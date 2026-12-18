import SwiftUI

// Look: Sandwich (mockups: gufy_ios-next docs/design/round3/, SPEC.md and out/*-sheet.png).
// TODO(sandwich): first version; the Sandwich builder replaces these bodies. Contract: SkinScreens.swift, SkinModels.swift.
struct SandwichSkin: SkinScreens {
    static let skin = LookSkin.sandwich

    func nowPlaying(_ model: NowPlayingScreenModel) -> some View {
        ZStack {
            SkinArtView(era: model.era, slot: .scene, contentMode: .fill).ignoresSafeArea()
            VStack(spacing: 20) {
                Spacer()
                SkinArtView(era: model.era, slot: .logo, skin: Self.skin).frame(maxHeight: 90)
                Text(model.song?.title ?? "").font(.skin(Self.skin, size: 28, weight: .bold)).foregroundStyle(.white)
                SkinProgressReader(elapsed: model.elapsed) { t in
                    SkinShapeBar(levels: model.levels, progress: model.duration > 0 ? t / model.duration : 0,
                                 onSeek: { model.actions.seek($0 * model.duration) })
                        .frame(height: 44)
                }
                SkinTransport(model: model)
                SkinNextPeek(next: model.next, action: model.actions.openQueue)
            }
            .padding(24)
        }
        .skinSwapHold(model.actions.openSwap)
    }

    func album(_ model: AlbumScreenModel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                SkinArtView(era: model.era, slot: .logo, skin: Self.skin).frame(height: 120)
                ForEach(model.facts, id: \.self) { Text($0).foregroundStyle(.white.opacity(0.7)) }
                GlassCapsuleButton(title: "Play", systemImage: "play.fill", filled: true, id: "albumPlay", action: model.playAll)
                ForEach(Array(model.tracks.enumerated()), id: \.element.id) { i, song in
                    SkinTrackRow(song: song, index: i, isPlaying: song.id == model.playingID) { model.play(i) }
                }
            }
            .padding(20)
        }
        .background(SkinBlurredCover(era: model.era).ignoresSafeArea())
    }

    func home(_ model: HomeScreenModel) -> some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                ForEach(model.eras) { item in
                    Button { model.openAlbum(item.id) } label: {
                        SkinArtView(era: item.era, slot: .logo, skin: Self.skin).frame(height: 100)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .background(Color.black.ignoresSafeArea())
    }
}
