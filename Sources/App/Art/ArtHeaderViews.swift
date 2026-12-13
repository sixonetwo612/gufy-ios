import SwiftUI

// Looks up the owner's art for one album and hands it to `content` (nil = no art: draw today's look).
// Watches the store and the "Your art" switch, so turning art off updates open screens at once.
struct WithArtEntry<Content: View>: View {
    let album: String
    let artist: String
    let content: (ArtAlbum?) -> Content

    @ObservedObject private var store = ArtStore.shared
    @AppStorage(ArtSettings.enabledKey) private var on = ArtSettings.enabledDefault

    init(album: String, artist: String, @ViewBuilder content: @escaping (ArtAlbum?) -> Content) {
        self.album = album
        self.artist = artist
        self.content = content
    }

    var body: some View {
        content(on ? store.album(album: album, artist: artist) : nil)
    }
}

// The album banner: the scene fills a box of its own shape (cropped, never stretched), the figure is
// drawn aspect-fit over it at its art_right place, and a dark veil fades in at the bottom.
struct ArtBannerView: View {
    let banner: ArtBanner
    var source: ArtFileSource = ArtStore.shared
    var corner: CGFloat = 20

    /// A banner needs at least a scene or a figure to show anything.
    static func hasContent(_ banner: ArtBanner?) -> Bool {
        guard let banner = banner else { return false }
        return banner.scene != nil || banner.art != nil
    }

    private var aspect: Double { banner.scene?.aspect ?? 16.0 / 9.0 }

    var body: some View {
        Color.clear
            .aspectRatio(aspect, contentMode: .fit)
            .overlay {
                GeometryReader { box in
                    ZStack(alignment: .topLeading) {
                        Rectangle().fill(Color.black.opacity(0.35))
                        if let scene = banner.scene {
                            ArtAssetView(asset: scene, source: source, contentMode: .fill) { Color.clear }
                                .frame(width: box.size.width, height: box.size.height)
                                .clipped()
                        }
                        if let art = banner.art {
                            let frame = ArtLayout.figureFrame(bannerSize: box.size, figureAspect: art.aspect,
                                                              artRight: banner.artRight)
                            ArtAssetView(asset: art, source: source, contentMode: .fit) { Color.clear }
                                .frame(width: frame.width, height: frame.height)
                                .offset(x: frame.minX, y: frame.minY)
                        }
                        // The veil: clear at the top, as dark as the manifest says at the bottom.
                        LinearGradient(colors: [.clear, Color.black.opacity(banner.dark)],
                                       startPoint: .center, endPoint: .bottom)
                            .allowsHitTesting(false)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Album banner")
            .accessibilityIdentifier("artBanner")
    }
}

// The name logo, drawn aspect-fit in a box (80% of the width, 90 pt high at most), never cut off.
// It stands in for the title text, so the title stays as its accessibility label.
struct ArtLogoView: View {
    let logo: ArtLogo
    let title: String
    var source: ArtFileSource = ArtStore.shared
    static let maxHeight: CGFloat = 90

    /// Moving logo when video is allowed, else the still, else the other one.
    static func asset(_ logo: ArtLogo?, videoAllowed: Bool) -> ArtAsset? {
        guard let logo = logo else { return nil }
        if videoAllowed, let motion = logo.motion { return motion }
        return logo.still ?? logo.motion
    }

    var body: some View {
        if let asset = Self.asset(logo, videoAllowed: source.videoAllowed) {
            Color.clear
                .frame(height: Self.maxHeight)
                .frame(maxWidth: .infinity)
                .overlay {
                    GeometryReader { box in
                        let size = ArtLayout.fit(aspect: asset.aspect,
                                                 in: CGSize(width: box.size.width * 0.8, height: Self.maxHeight))
                        ArtAssetView(asset: asset, source: source, contentMode: .fit) {
                            // Nothing of the logo yet: the title text, as today.
                            Text(title)
                                .font(Velvet.Font.albumTitle)
                                .foregroundColor(Velvet.Color.text)
                                .multilineTextAlignment(.center)
                        }
                        .frame(width: size.width, height: size.height)
                        .position(x: box.size.width / 2, y: box.size.height / 2)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("artLogo")
        }
    }
}

// The moving layer of a cover. The owner's own moving cover for the album comes first; with none
// (or art off, or nothing loaded yet) `fallback` is today's chain (own moving cover files, Apple's, the still).
struct ArtCoverLayer<Fallback: View>: View {
    let album: MotionAlbum
    @ViewBuilder let fallback: () -> Fallback

    var body: some View {
        WithArtEntry(album: album.name, artist: album.artist) { entry in
            if let cover = entry?.covers.first {
                // Fill the square cover: a cover that is not square is cropped, never stretched.
                ArtAssetView(asset: cover, source: ArtStore.shared, contentMode: .fill, fallback: fallback)
                    .clipped()
                    .allowsHitTesting(false)
            } else {
                fallback()
            }
        }
    }
}
