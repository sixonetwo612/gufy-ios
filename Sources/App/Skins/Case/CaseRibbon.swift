import SwiftUI

// Case: one neighbour ribbon on Now Playing. It looks like the spine of a case stacked behind the open one:
// dark era colour, hinge band at the left, the name logo, the song count. A tap opens that album.
// No blur, no shadow, no animation. The logo is always a still (moving logos would restart on every screen).
struct CaseRibbon: View {
    let item: HomeEra
    let height: CGFloat
    let openAlbum: (String) -> Void
    @Environment(\.saverLook) private var saverLook

    static let farHeight: CGFloat = 38
    static let nearHeight: CGFloat = 40

    var body: some View {
        // the tint is read from the cover (HomeEra's own tint is nil)
        CoverTintReader(thumb: item.era.thumb, title: item.era.albumTitle) { tint in
            Button { openAlbum(item.id) } label: {
                ZStack(alignment: .leading) {
                    (saverLook ? Color.black : CaseStyle.dark(tint, level: 0.12))
                    Rectangle().fill(.black.opacity(0.3)).frame(width: 7)
                    SkinArtView(era: item.era, slot: .logo, skin: CaseStyle.look, titleSize: 17)
                        .environment(\.skinThumbnail, true)  // stills only
                        .frame(maxWidth: 170, maxHeight: height - 8, alignment: .leading)
                        .padding(.leading, 62)
                    HStack {
                        Spacer(minLength: 0)
                        Text("\(item.songCount)")
                            .font(CaseStyle.font(13, .medium).monospacedDigit())
                            .foregroundStyle(CaseStyle.ink.opacity(0.62))
                    }
                    .padding(.trailing, 24)
                }
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.22)).frame(height: 1) }
                .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.5)).frame(height: 1) }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(item.era.albumTitle), \(item.songCount) songs")
            .accessibilityHint("Opens the album")
            .accessibilityIdentifier("caseNeighbour.\(item.id)")
        }
    }
}
