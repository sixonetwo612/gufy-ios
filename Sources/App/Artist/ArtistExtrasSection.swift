import SwiftUI
import UIKit

// Batch 9a (B4): the extras at the bottom of an artist page: the Deezer fan count and reach
// (Batch9Keys.fanCounts) and "Fans also like" (Batch9Keys.alsoLike). Shows nothing when both are off or offline.
struct ArtistExtrasSection: View {
    let artist: Artist
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var account: GufyAccountModel
    @AppStorage(Batch9Keys.fanCounts) private var fanCounts = Batch9Keys.fanCountsDefault
    @AppStorage(Batch9Keys.alsoLike) private var alsoLike = Batch9Keys.alsoLikeDefault

    @State private var fans: Int?
    @State private var cards: [AlsoLikeCard] = []
    @State private var libraryArtists: [String: Artist] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if fanCounts, let fans {
                VStack(alignment: .leading, spacing: 6) {
                    VelvetSectionTitle("On Deezer")
                    Text(FanCount.fansLine(fans))
                        .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.muted)
                        .padding(.horizontal, 20)
                        .accessibilityIdentifier("artistFansLine")
                }
            }
            if alsoLike, !cards.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    VelvetSectionTitle("Fans also like")
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 14) {
                            ForEach(cards) { card in
                                cardView(card)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                }
                .accessibilityIdentifier("alsoLikeShelf")
            }
        }
        // Loads when the page opens (and again if a setting changes); leaving the page stops it.
        .task(id: "\(artist.name)|\(fanCounts)|\(alsoLike)") { await load() }
    }

    @ViewBuilder
    private func cardView(_ card: AlsoLikeCard) -> some View {
        if card.inLibrary, let owned = libraryArtists[card.key] {
            NavigationLink {
                ArtistView(artist: owned)
            } label: {
                AlsoLikeCardView(card: card, owned: owned)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("alsoLikeCard.\(card.name)")
        } else if let link = card.link {
            Link(destination: link) {
                AlsoLikeCardView(card: card, owned: nil)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("alsoLikeCard.\(card.name)")
        } else {
            AlsoLikeCardView(card: card, owned: nil)
                .accessibilityIdentifier("alsoLikeCard.\(card.name)")
        }
    }

    // Finds what to show. Failures show nothing: no banners.
    private func load() async {
        guard fanCounts || alsoLike else { return }
        let name = artist.name
        var serverList: [ServerArtist] = []
        var extras: DeezerExtras?
        if model.isFake {
            // The demo: made-up answers, no network.
            serverList = ArtistExtrasFake.server
            extras = DeezerExtras(savedAt: 0,
                                  artist: DeezerArtist(id: 900_000, name: name, fans: ArtistExtrasFake.fans, link: "", picture: nil),
                                  related: ArtistExtrasFake.deezer)
        } else {
            async let fromDeezer = DeezerClient.shared.extras(for: name)
            if alsoLike, account.username != nil {
                serverList = (try? await account.client.alsoArtists(for: name)) ?? []
            }
            extras = await fromDeezer
        }
        if Task.isCancelled { return }
        let artists = model.index.artists
        let wanted = alsoLike
        let related = extras?.related ?? []
        let selfName = name
        let fromServer = serverList
        // Matching names against the library runs off the main thread.
        let (made, owned) = await Task.detached(priority: .utility) { () -> ([AlsoLikeCard], [String: Artist]) in
            var byKey: [String: Artist] = [:]
            for item in artists { byKey[ArtistExtras.key(item.name)] = item }
            let list = wanted
                ? ArtistExtras.cards(server: fromServer, deezer: related, selfName: selfName, libraryKeys: Set(byKey.keys))
                : []
            return (list, byKey)
        }.value
        if Task.isCancelled { return }
        fans = fanCounts ? extras?.artist?.fans : nil
        libraryArtists = owned
        cards = made
    }
}

// One card: a picture and the name. Library artists show their own cover; others a small Deezer picture.
private struct AlsoLikeCardView: View {
    let card: AlsoLikeCard
    let owned: Artist?
    private let width: CGFloat = 120

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let owned {
                CoverView(thumb: owned.thumb, title: owned.name, pixels: 300, corner: 60)
                    .frame(width: width)
            } else {
                DeezerPicture(address: card.picture, name: card.name)
                    .frame(width: width, height: width)
            }
            Text(card.name)
                .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                .foregroundColor(Velvet.Color.text)
                .lineLimit(1)
            Text(card.under)
                .font(Velvet.Font.medium(11, relativeTo: .caption))
                .foregroundColor(Velvet.Color.muted)
                .lineLimit(1)
        }
        .frame(width: width, alignment: .leading)
    }
}

// A round Deezer picture, decoded small off the main thread; a letter tile until it arrives (or when there is none).
private struct DeezerPicture: View {
    let address: String?
    let name: String
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            CoverView(thumb: nil, title: name, pixels: 300, corner: 60)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .clipShape(Circle())
        .task(id: address) {
            guard let address else { return }
            image = await DeezerPictures.shared.image(address)
        }
    }
}

// Deezer pictures in memory (a small, size-limited cache); on disk they are kept by DeezerClient.
@MainActor
final class DeezerPictures {
    static let shared = DeezerPictures()
    private let memory = NSCache<NSString, UIImage>()
    private init() {
        memory.countLimit = 60
        Task { await DeezerClient.shared.prunePictures() }
    }

    func image(_ address: String) async -> UIImage? {
        if let found = memory.object(forKey: address as NSString) { return found }
        // Reading the file, downloading and shrinking the picture all happen off the main thread.
        let made = await Task.detached(priority: .utility) { () -> UIImage? in
            guard let data = await DeezerClient.shared.pictureData(address) else { return nil }
            return LockScreenStill.downsample(data, maxPixel: 240)
        }.value
        if let made { memory.setObject(made, forKey: address as NSString) }
        return made
    }
}
