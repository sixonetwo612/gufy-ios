import SwiftUI
import UIKit

// The "Music videos" row on an artist page. It uses the same switches as the Deezer extras: with both
// "Fan counts" and "Fans also like" off, nothing is looked up outside. Offline or on an error nothing shows.
struct ArtistVideosSection: View {
    let artist: Artist
    @EnvironmentObject private var model: AppModel
    @AppStorage(Batch9Keys.fanCounts) private var fanCounts = Batch9Keys.fanCountsDefault
    @AppStorage(Batch9Keys.alsoLike) private var alsoLike = Batch9Keys.alsoLikeDefault
    // Cards grow with the text size, up to a width that still fits the screen.
    @ScaledMetric(relativeTo: .subheadline) private var scaledWidth: CGFloat = 220

    @State private var videos: [AppleVideo] = []

    private var allowed: Bool { fanCounts || alsoLike }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if allowed, !videos.isEmpty {
                VelvetSectionTitle("Music videos")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(videos) { video in
                            VideoCard(video: video, artistName: artist.name, width: min(scaledWidth, 300))
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("videosShelf")
        // Asked only when the page is open.
        .task(id: "\(artist.name)|\(allowed)") {
            guard allowed else { return }
            let found: [AppleVideo]
            if model.isFake {
                found = AppleVideosFake.videos(artist: artist.name)
            } else {
                found = await AppleVideoClient.shared.videos(for: artist.name)
            }
            if !Task.isCancelled { videos = found }
        }
    }
}

// One video: a 16:9 picture, the title and the year. Tapping searches YouTube for it.
private struct VideoCard: View {
    let video: AppleVideo
    let artistName: String
    let width: CGFloat
    @Environment(\.openURL) private var openURL
    @State private var image: UIImage?

    var body: some View {
        Button {
            let by = video.artist.isEmpty ? artistName : video.artist
            if let url = AppleVideos.watchURL(artist: by, title: video.title) { openURL(url) }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                // The dark box shows until the picture arrives.
                Velvet.Color.card
                    .frame(width: width, height: width * 9 / 16)
                    .overlay {
                        if let image {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(video.title)
                    .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.text)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                Text(video.year.map { String($0) } ?? " ")
                    .font(Velvet.Font.medium(11, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.muted)
            }
            .frame(width: width, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel([video.title, video.year.map { String($0) }, "opens YouTube"]
            .compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier("videoCard.\(video.title)")
        .task(id: video.picture) {
            guard let address = video.picture else { return }
            image = await VideoPictures.shared.image(address)
        }
    }
}

// Video pictures in memory (small and size-limited); on disk they are kept by AppleVideoClient.
@MainActor
private final class VideoPictures {
    static let shared = VideoPictures()
    private let memory = NSCache<NSString, UIImage>()
    private init() {
        memory.countLimit = 40
    }

    func image(_ address: String) async -> UIImage? {
        if let found = memory.object(forKey: address as NSString) { return found }
        let made = await Task.detached(priority: .utility) { () -> UIImage? in
            guard let data = await AppleVideoClient.shared.pictureData(address) else { return nil }
            return LockScreenStill.downsample(data, maxPixel: 640)
        }.value
        if let made { memory.setObject(made, forKey: address as NSString) }
        return made
    }
}
