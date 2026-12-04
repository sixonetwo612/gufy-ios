import SwiftUI

// Makes a picture of the song (cover, title, artist) and shares it.
struct SongShareSheet: View {
    let track: Track
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var cover: UIImage?
    @State private var tint: RGBColor?
    @State private var format: ShareFormat = .story

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Share song")
                    .font(Velvet.Font.serif(24, relativeTo: .title2))
                    .foregroundColor(Velvet.Color.text)
                Spacer()
                Button("Done") { dismiss() }
                    .foregroundColor(Velvet.Color.muted)
                    .accessibilityIdentifier("shareDone")
            }
            if let cover = cover {
                ShareCardPreview(format: format, card: SongShareCard(track: track, cover: cover, tint: tint, size: format.size))
                ShareControls(format: $format, fileName: ShareFileName.make(title: track.title, artist: track.shownArtist),
                              shareTitle: track.title, renderKey: track.key, shareId: "songShareButton",
                              link: GufyLink.song(title: track.title, artist: track.shownArtist, album: track.album).url) { shape in
                    SongShareCard(track: track, cover: cover, tint: tint, size: shape.size)
                }
            } else {
                ProgressView().tint(Velvet.Color.muted).frame(maxHeight: .infinity)
            }
        }
        .padding(20)
        .background(Velvet.Color.groundFoot.ignoresSafeArea())
        .presentationDetents([.large])
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("songShareSheet")
        .task(id: track.key) {
            cover = await CoverPicture.load(track: track, model: model)
            tint = await CoverTint.tint(thumb: track.thumb, title: track.album, model: model)
        }
    }
}

// The song's picture.
struct SongShareCard: View {
    let track: Track
    let cover: UIImage
    let tint: RGBColor?
    let size: CGSize

    var body: some View {
        SharePictureCard(title: track.title, subtitle: track.shownArtist, cover: cover, tint: tint, size: size)
    }
}

// The picture itself: cover, title, subtitle (artist) and a small Gufy mark on the cover's colour.
struct SharePictureCard: View {
    let title: String
    let subtitle: String
    let cover: UIImage
    let tint: RGBColor?
    let size: CGSize

    var body: some View {
        let story = size.height > size.width * 1.2
        let coverSide = story ? size.width * 0.78 : size.height * 0.5
        let base = tint.map { Velvet.Color.from($0) } ?? Velvet.Color.primary
        ZStack {
            LinearGradient(colors: [base.opacity(0.85), Velvet.Color.groundFoot], startPoint: .top, endPoint: .bottom)
            VStack(spacing: story ? 64 : 40) {
                Spacer(minLength: 0)
                Image(uiImage: cover)
                    .resizable().scaledToFill()
                    .frame(width: coverSide, height: coverSide)
                    .clipShape(RoundedRectangle(cornerRadius: coverSide * 0.04))
                    .shadow(color: .black.opacity(0.5), radius: 40, y: 20)
                VStack(spacing: 14) {
                    Text(title)
                        .font(Velvet.Font.serif(story ? 76 : 62, relativeTo: .largeTitle))
                        .foregroundColor(Velvet.Color.text)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .minimumScaleFactor(0.5)
                    Text(subtitle)
                        .font(Velvet.Font.medium(story ? 44 : 38, relativeTo: .title2))
                        .foregroundColor(Velvet.Color.muted)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.5)
                }
                .padding(.horizontal, 80)
                Spacer(minLength: 0)
                Text("Gufy")
                    .font(Velvet.Font.bold(30, relativeTo: .title3))
                    .tracking(6)
                    .foregroundColor(Velvet.Color.text.opacity(0.6))
                    .padding(.bottom, story ? 90 : 50)
            }
            .padding(.top, story ? 100 : 60)
        }
        .frame(width: size.width, height: size.height)
    }
}
