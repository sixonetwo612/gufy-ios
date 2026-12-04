import SwiftUI

// Makes a picture of the album (cover, title, artist) and shares it with a link that opens it in Gufy.
struct AlbumShareSheet: View {
    let album: Album
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var cover: UIImage?
    @State private var tint: RGBColor?
    @State private var format: ShareFormat = .story

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Share album")
                    .font(Velvet.Font.serif(24, relativeTo: .title2))
                    .foregroundColor(Velvet.Color.text)
                Spacer()
                Button("Done") { dismiss() }
                    .foregroundColor(Velvet.Color.muted)
                    .accessibilityIdentifier("shareDone")
            }
            if let cover = cover {
                ShareCardPreview(format: format, card: card(cover: cover, size: format.size))
                ShareControls(format: $format, fileName: ShareFileName.make(title: album.title, artist: album.artist),
                              shareTitle: album.title, renderKey: album.id, shareId: "albumShareButton",
                              link: GufyLink.album(title: album.title, artist: album.artist).url) { shape in
                    card(cover: cover, size: shape.size)
                }
            } else {
                ProgressView().tint(Velvet.Color.muted).frame(maxHeight: .infinity)
            }
        }
        .padding(20)
        .background(Velvet.Color.groundFoot.ignoresSafeArea())
        .presentationDetents([.large])
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("albumShareSheet")
        .task(id: album.id) {
            if let first = album.tracks.first {
                cover = await CoverPicture.load(track: first, model: model)
            } else {
                cover = CoverPicture.placeholder(title: album.title)
            }
            tint = await CoverTint.tint(thumb: album.thumb, title: album.title, model: model)
        }
    }

    private func card(cover: UIImage, size: CGSize) -> some View {
        SharePictureCard(title: album.title, subtitle: album.artist, cover: cover, tint: tint, size: size)
    }
}
