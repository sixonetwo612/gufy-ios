import SwiftUI

// Chain: the album page. The era's pendant hangs on the left, the logo, facts and buttons sit on the right,
// the song list runs underneath.
struct ChainAlbumView: View {
    let model: AlbumScreenModel
    @Environment(\.saverLook) private var saverLook

    private let warm = Color(red: 13 / 255, green: 10 / 255, blue: 7 / 255)

    var body: some View {
        let accent = ChainStyle.accent(model.era)
        ZStack(alignment: .top) {
            background
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header(accent: accent)
                    VStack(spacing: 0) {
                        ForEach(Array(model.tracks.enumerated()), id: \.element.id) { i, song in
                            ChainHairline()
                            SkinTrackRow(song: song, index: i, isPlaying: song.id == model.playingID, accent: accent,
                                         titleFont: ChainStyle.font(15)) { model.play(i) }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
            }
            .ignoresSafeArea(edges: .top)

            if let back = model.back {
                HStack {
                    Spacer()
                    Button(action: back) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .stillMaterial(in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back")
                    .accessibilityIdentifier("skinBackButton")
                }
                .padding(.trailing, 16)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    private var background: some View {
        ZStack {
            if saverLook {
                Color.black
            } else {
                warm
                SkinBlurredCover(era: model.era, darken: 0.3)
                warm.opacity(0.55)
            }
        }
        .ignoresSafeArea()
    }

    private func header(accent: Color) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ChainPendantArt(era: model.era, height: 330)
                .frame(width: 200, height: 330, alignment: .top)
                .offset(x: -8, y: -16)
            VStack(alignment: .leading, spacing: 8) {
                SkinArtView(era: model.era, slot: .logo, skin: .chain, titleSize: 24)
                    .frame(maxWidth: 160, maxHeight: 60, alignment: .leading)
                ForEach(model.facts, id: \.self) { line in
                    Text(line)
                        .font(ChainStyle.font(13))
                        .foregroundStyle(.white.opacity(0.78))
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 8) {
                    ChainCapsuleButton(title: "Play", systemImage: "play.fill", tint: accent, id: "albumPlay", action: model.playAll)
                    ChainCapsuleButton(title: "Shuffle", systemImage: "shuffle", id: "albumShuffle", action: model.shuffle)
                }
                .padding(.top, 8)
            }
            .padding(.trailing, 24)
            .padding(.top, 76)
        }
    }
}
