import SwiftUI
import UIKit
import ImageIO

// Loads album covers through Plex's photo transcoder and keeps them
// in memory and on disk (Caches/covers), so each is fetched once.
@MainActor
final class CoverStore {
    static let shared = CoverStore()

    private let memory = NSCache<NSString, UIImage>()
    let folder: URL

    // Decoded covers held in memory, in bytes (about 270 covers of 300 x 300).
    static let memoryLimit = 100 * 1024 * 1024

    // Tests pass their own folder.
    init(folder: URL? = nil) {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        self.folder = folder ?? caches.appendingPathComponent("covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
        memory.countLimit = 600
        memory.totalCostLimit = CoverStore.memoryLimit
    }

    // Clears the Covers cache: the memory and the files on disk. Covers on screen just load again.
    // The file work runs off the main thread.
    func clearAll() async {
        memory.removeAllObjects()
        let folder = self.folder
        await Task.detached(priority: .utility) {
            StorageReport.empty(folder: folder)
        }.value
    }

    // Lets go of the covers held in memory (they stay on disk and load again when needed).
    func trimMemory() { memory.removeAllObjects() }

    // The file name is a hash of server + picture + size; no token in it.
    nonisolated static func key(machine: String, thumb: String, side: Int) -> String {
        Format.fnv1a64Hex("\(machine)|\(thumb)|\(side)")
    }

    // Rules that must always hold (CoverStoreTests):
    // - Reading, decoding and shrinking never happen on the main thread; a cover in memory comes back without waiting.
    // - The picture always belongs to `thumb`. A caller that was cancelled gets nil or that same picture, and must
    //   check Task.isCancelled before showing it.
    func image(thumb: String, side: Int, server: PlexServer) async -> UIImage? {
        let key = CoverStore.key(machine: server.machine, thumb: thumb, side: side)
        if let found = memory.object(forKey: key as NSString) {
            return found
        }
        let file = folder.appendingPathComponent(key + ".img")
        if let image = await CoverStore.offMain({ CoverStore.decode(file: file, side: side) }) {
            remember(image, key: key)
            SpeedProbe.shared?.coverReads += 1
            return image
        }
        if Task.isCancelled { return nil }
        // A speed run never uses the network: count the cover that was not there.
        if let probe = SpeedProbe.shared {
            probe.coverMisses += 1
            return nil
        }
        guard let request = PlexClient.coverRequest(server: server, thumb: thumb, side: side) else { return nil }
        guard let result = try? await URLSession.shared.data(for: request) else { return nil }
        let (data, response) = result
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            return nil
        }
        guard let image = await CoverStore.offMain({ () -> UIImage? in
            guard let image = CoverStore.decode(data: data, side: side) else { return nil }
            try? data.write(to: file, options: .atomic)
            return image
        }) else { return nil }
        remember(image, key: key)
        return image
    }

    // A cover kept somewhere else on the phone (saved with a download), read the same way.
    func image(file: URL, side: Int) async -> UIImage? {
        let key = "\(file.path)|\(side)"
        if let found = memory.object(forKey: key as NSString) { return found }
        guard let image = await CoverStore.offMain({ CoverStore.decode(file: file, side: side) }) else { return nil }
        remember(image, key: key)
        return image
    }

    private func remember(_ image: UIImage, key: String) {
        let bytes = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        memory.setObject(image, forKey: key as NSString, cost: bytes)
    }

    // Runs `work` off the main thread, one cover at a time: a fast scroll must not fill every core with decoding,
    // because drawing the frames needs them too. Work whose caller is already gone (a row that scrolled away) is
    // skipped when its turn comes.
    private actor Reader {
        func run(_ work: @Sendable () -> UIImage?) -> UIImage? { Task.isCancelled ? nil : work() }
    }
    private static let reader = Reader()

    private nonisolated static func offMain(_ work: @escaping @Sendable () -> UIImage?) async -> UIImage? {
        await reader.run(work)
    }

    nonisolated static func decode(file: URL, side: Int) -> UIImage? {
        let plain = [kCGImageSourceShouldCache: false] as CFDictionary
        return CGImageSourceCreateWithURL(file as CFURL, plain).flatMap { decode($0, side: side) }
    }

    nonisolated static func decode(data: Data, side: Int) -> UIImage? {
        let plain = [kCGImageSourceShouldCache: false] as CFDictionary
        return CGImageSourceCreateWithData(data as CFData, plain).flatMap { decode($0, side: side) }
    }

    // Ready-to-draw pixels, no bigger than needed: the SHORT side becomes `side` (covers fill a square), never larger
    // than the picture itself.
    private nonisolated static func decode(_ source: CGImageSource, side: Int) -> UIImage? {
        let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = (facts?[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 1
        let height = (facts?[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? 1
        let stretch = min(4, max(width, height) / max(1, min(width, height)))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(16, Int((Double(side) * stretch).rounded(.up))),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}

// A square cover. Shows a coloured tile with the first letter until the picture
// arrives (and always in the fake library). Callers set the width. Given an album it can move.
struct CoverView: View {
    @EnvironmentObject private var model: AppModel
    let thumb: String?
    let title: String
    var pixels: Int = 300
    var corner: CGFloat = 8
    // The album this cover shows, when it is one album's cover: then it may move (Apple's motion cover).
    // Mixes, playlists and artist portraits leave it nil and stay still.
    var motion: MotionAlbum? = nil
    var motionIdSuffix = ""

    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image = image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    placeholder
                }
            }
            .overlay {
                // The moving cover fades in over the still one once its first picture is ready.
                if let motion = motion {
                    ArtCoverLayer(album: motion) {
                        MotionCoverLayer(album: motion, isFake: model.isFake, network: { model.network.state }, idSuffix: motionIdSuffix)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner))
            .task(id: FakeRichArt.isOn ? title : thumb) {
                await load()
            }
    }

    private var placeholder: some View {
        let hash = Format.fnv1a64(title)
        let hue = Double(hash % 360) / 360.0
        let top = Color(hue: hue, saturation: 0.55, brightness: 0.85)
        let bottom = Color(hue: hue, saturation: 0.75, brightness: 0.45)
        let letter = title.first.map { String($0).uppercased() } ?? "♪"
        return LinearGradient(colors: [top, bottom], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                GeometryReader { geometry in
                    Text(letter)
                        .font(.system(size: geometry.size.width * 0.42, weight: .bold, design: .rounded))
                        .foregroundColor(.white.opacity(0.9))
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
    }

    private func load() async {
        // Screenshot tests (-FakeRichArt): the made-up library's covers are drawn pictures.
        if FakeRichArt.isOn {
            let drawn = await FakeRichArt.coverImage(title: title)
            guard !Task.isCancelled else { return }
            image = drawn
            return
        }
        // A cover saved with a download is used first: no network needed.
        if let thumb = thumb, let saved = DownloadStore.shared.coverFile(thumb: thumb),
           let picture = await CoverStore.shared.image(file: saved, side: pixels) {
            guard !Task.isCancelled else { return }
            image = picture
            return
        }
        guard !Task.isCancelled else { return }
        // No picture for this song: don't keep the previous song's one on screen.
        if thumb == nil { image = nil }
        // (A speed run reads its made-up covers the same way as real ones.)
        guard !model.isFake || SpeedProbe.isOn, let thumb = thumb, let server = model.server else { return }
        let loaded = await CoverStore.shared.image(thumb: thumb, side: pixels, server: server)
        // A load that was replaced by a newer one must not overwrite the newer cover.
        guard !Task.isCancelled else { return }
        image = loaded
    }
}
