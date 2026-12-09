import SwiftUI
import UIKit
import ImageIO

// Batch 9a (B3): the pieces the tracker pages share: the page frame, the song row, era pictures,
// and the "which songs are in my library" model.

// A tracker page: back pill, serif title, then the content. Pull down to refresh when `refresh` is given.
struct TrackerPage<Content: View>: View {
    let title: String
    let subtitle: String?
    let identifier: String
    let refresh: (() async -> Void)?
    let content: Content

    init(title: String, subtitle: String? = nil, identifier: String,
         refresh: (() async -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.identifier = identifier
        self.refresh = refresh
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VelvetBackPill()
                    Spacer()
                }
                .padding(.horizontal, 20)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(Velvet.Font.pageTitle)
                        .foregroundColor(Velvet.Color.text)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle = subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                            .foregroundColor(Velvet.Color.muted)
                    }
                }
                .padding(.horizontal, 20)
                content
            }
            .padding(.vertical, 8)
            .padding(.bottom, 24)
        }
        .refreshable { await refresh?() }
        .velvetBackground(nil)
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .accessibilityIdentifier(identifier)
    }
}

// A short note in the muted style (loading, empty, errors).
struct TrackerNote: View {
    let text: String
    var body: some View {
        Text(text)
            .font(Velvet.Font.medium(14, relativeTo: .subheadline))
            .foregroundColor(Velvet.Color.muted)
            .padding(.horizontal, 20)
    }
}

// Which sheet songs are in the library: song row -> the library song. Built off the main thread.
@MainActor
final class TrackerPlayableModel: ObservableObject {
    @Published private(set) var byRow: [Int: Track] = [:]
    @Published private(set) var ready = false

    func update(artist: String, eras: [TrackerEra], index: LibraryIndex) async {
        let stamp = index.albums.reduce(0) { $0 + $1.tracks.count }
        let matcher = await TrackerStore.shared.matcher(artist: artist, stamp: stamp) { index.tracks }
        let found = await TrackerStore.playableRows(eras: eras, matcher: matcher)
        byRow = found
        ready = true
    }

    func isPlayable(_ song: TrackerSong) -> Bool { byRow[song.row] != nil }

    func playableCount(_ era: TrackerEra) -> Int { era.songs.filter { byRow[$0.row] != nil }.count }

    // The songs of `songs` that are in the library, in order.
    func queue(_ songs: [TrackerSong]) -> [(song: TrackerSong, track: Track)] {
        songs.compactMap { song in byRow[song.row].map { (song: song, track: $0) } }
    }
}

// One sheet song: emoji and title, length, kind, tags, leak date, notes on tap, and a play button (when it
// is in the library) or an "Open link" button (when the sheet has a web link).
struct TrackerSongRow: View {
    let song: TrackerSong
    let playable: Bool
    let onPlay: () -> Void
    @State private var showNotes = false

    private var facts: String {
        [song.length, song.kind, song.leakDate].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var linkURL: URL? {
        guard let text = song.link, let url = URL(string: text),
              url.scheme == "https" || url.scheme == "http" else { return nil }
        return url
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Velvet.Shape.card, style: .continuous)
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if let emoji = song.emoji { Text(emoji) }
                    Text(song.displayTitle)
                        .font(Velvet.Font.semibold(16, relativeTo: .body))
                        .foregroundColor(song.isNotAvailable ? Velvet.Color.muted : Velvet.Color.text)
                        .lineLimit(2)
                }
                if !facts.isEmpty {
                    Text(facts)
                        .font(Velvet.Font.medium(12, relativeTo: .caption))
                        .foregroundColor(Velvet.Color.muted)
                }
                if !song.tags.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(Array(song.tags.prefix(4)), id: \.self) { tag in
                            VelvetTag(text: TrackerParse.tagLabel(tag))
                        }
                    }
                }
                if showNotes, !song.notes.isEmpty {
                    Text(song.notes)
                        .font(Velvet.Font.medium(13, relativeTo: .footnote))
                        .foregroundColor(Velvet.Color.text.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("eraSongNotes")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { if !song.notes.isEmpty { showNotes.toggle() } }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("eraSong")

            if playable {
                Button(action: onPlay) {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 30))
                        .foregroundColor(Velvet.Color.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play \(song.displayTitle)")
                .accessibilityIdentifier("songPlay")
            } else if let url = linkURL {
                Link(destination: url) {
                    Text("Open link")
                        .font(Velvet.Font.bold(12, relativeTo: .caption))
                        .foregroundColor(Velvet.Color.text)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(Capsule().fill(Color.white.opacity(0.1)))
                }
                .accessibilityIdentifier("songOpenLink")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(shape.fill(Color.white.opacity(0.045)).overlay(shape.stroke(Velvet.Color.rule, lineWidth: 1)))
    }
}

// Era pictures: loaded once, decoded small with ImageIO (never full size), kept in a memory cache.
enum TrackerPictures {
    private static let cache = NSCache<NSString, UIImage>()

    static func load(_ address: String, maxPixel: Int) async -> UIImage? {
        let key = "\(address)|\(maxPixel)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let url = URL(string: address), url.scheme == "https",
              let data = try? await TrackerStore.download(url) else { return nil }
        let image = await Task.detached(priority: .utility) { downsample(data, maxPixel: maxPixel) }.value
        if let image = image { cache.setObject(image, forKey: key) }
        return image
    }

    nonisolated private static func downsample(_ data: Data, maxPixel: Int) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// A square era picture, or a soft placeholder with the era's first letter.
struct TrackerEraPicture: View {
    let address: String?
    let name: String
    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image = image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(colors: [Velvet.Color.primary.opacity(0.35), Color.white.opacity(0.06)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                        Text(String(name.prefix(1)).uppercased())
                            .font(Velvet.Font.serif(40, relativeTo: .largeTitle))
                            .foregroundColor(Velvet.Color.text.opacity(0.7))
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Velvet.Shape.cover, style: .continuous))
            .task(id: address) {
                guard let address = address else { image = nil; return }
                image = await TrackerPictures.load(address, maxPixel: 400)
            }
            .accessibilityHidden(true)
    }
}
