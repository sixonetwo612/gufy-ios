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
                    piecesStrip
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
                    Spacer()
                }
                .padding(.leading, 16)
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
            ChainPendantArt(era: model.era, height: 330, coverSide: 152)   // clear of the facts beside it
                .frame(width: 200, height: 330, alignment: .top)
                .offset(x: 12, y: -16)     // clear of the back button, top left
            VStack(alignment: .leading, spacing: 8) {
                SkinArtView(era: model.era, slot: .logo, skin: .chain, titleSize: 24)
                    .frame(maxWidth: 160, alignment: .leading)
                    .frame(height: 60)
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

    // "Pieces from this era": the era's jewellery as bare stills. Draws nothing (no gap) when there are none.
    @ViewBuilder
    private var piecesStrip: some View {
        let pieces = model.era.art?.strip ?? []
        if !pieces.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Pieces from this era")
                    .font(ChainStyle.font(15, .medium))
                    .foregroundStyle(.white)
                    .padding(.leading, 24)
                    .accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(Array(pieces.enumerated()), id: \.offset) { i, piece in
                            pieceItem(piece, index: i)
                        }
                    }
                }
                .contentMargins(.horizontal, 24, for: .scrollContent)
            }
            .padding(.top, 24)
            .padding(.bottom, 16)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("chainPieces")
        }
    }

    private func pieceItem(_ piece: ArtPiece, index: Int) -> some View {
        VStack(spacing: 8) {
            ArtAssetView(asset: piece.image, source: ArtStore.shared, contentMode: .fit) { Color.clear }
                .frame(width: 76, height: 76)
            if let name = piece.name {
                Text(name)
                    .font(ChainStyle.font(11))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineSpacing(3)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: 76)
            }
        }
        .frame(width: 76, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(piece.name ?? "Piece \(index + 1)")
        .accessibilityIdentifier("chainPiece.\(index)")
    }
}
