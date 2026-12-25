import SwiftUI
import UIKit
import ImageIO

// Works out a cover's main colour once, off the main thread, and remembers it:
// in memory and in a small JSON file (Caches/cover-colours.json) keyed by the thumb path.
actor CoverColorStore {
    static let shared = CoverColorStore()

    private var table = CoverColorTable()
    private var loaded = false
    private var saving = false
    private let file: URL

    private init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        file = caches.appendingPathComponent("cover-colours.json")
    }

    // Forgets every remembered colour (memory and file). They are worked out again when a cover shows.
    func clearAll() {
        table = CoverColorTable()
        loaded = true
        try? FileManager.default.removeItem(at: file)
    }

    func colour(for key: String) -> RGBColor? {
        loadIfNeeded()
        return table.colours[key]
    }

    func remember(_ colour: RGBColor, for key: String) {
        loadIfNeeded()
        table.colours[key] = colour
        scheduleSave()
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        if let data = try? Data(contentsOf: file), let saved = CoverColorTable.decode(data) {
            table = saved
        }
    }

    // Writes the file a moment after the last change, so a screen full of new covers is one write.
    private func scheduleSave() {
        guard !saving else { return }
        saving = true
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            self.writeNow()
        }
    }

    private func writeNow() {
        saving = false
        if let data = table.encoded() {
            try? data.write(to: file, options: .atomic)
        }
    }
}

// Shrinks a picture to 8x8 and gives its main colour.
enum CoverColorSampler {
    static func mainColour(of image: UIImage) -> RGBColor? {
        guard let cg = image.cgImage else { return nil }
        let side = 8
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        return CoverColorMath.mainColour(rgba: bytes)
    }
}

@MainActor
enum CoverTint {
    // Colours already known this run, so a page that opens again shows its tint at once.
    private static var memory: [String: RGBColor] = [:]

    // The cover's colour: from the memory/disk cache, else worked out once from the small cover picture.
    static func tint(thumb: String?, title: String, model: AppModel) async -> RGBColor? {
        // Screenshot tests (-FakeRichArt): take the colour from the drawn cover, as with a real one.
        if FakeRichArt.isOn, let cover = await FakeRichArt.coverImage(title: title) {
            return CoverColorSampler.mainColour(of: cover)
        }
        if let thumb = thumb, let known = memory[thumb] { return known }
        guard let thumb = thumb, !model.isFake else {
            // The fake library and covers without a picture use the placeholder's colour.
            return CoverColorMath.placeholder(hash: Format.fnv1a64(title))
        }
        if let known = await CoverColorStore.shared.colour(for: thumb) {
            memory[thumb] = known
            return known
        }
        guard let server = model.server,
              let image = await CoverStore.shared.image(thumb: thumb, side: 150, server: server) else { return nil }
        let colour = await Task.detached(priority: .utility) {
            CoverColorSampler.mainColour(of: image)
        }.value
        if let colour = colour {
            memory[thumb] = colour
            await CoverColorStore.shared.remember(colour, for: thumb)
        }
        return colour
    }
}

// Gives its content the colour of a cover (nil until it is known).
struct CoverTintReader<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    let thumb: String?
    let title: String
    let content: (RGBColor?) -> Content
    @State private var tint: RGBColor?

    init(thumb: String?, title: String, @ViewBuilder content: @escaping (RGBColor?) -> Content) {
        self.thumb = thumb
        self.title = title
        self.content = content
    }

    var body: some View {
        content(tint)
            .task(id: "\(thumb ?? "")|\(title)") {
                tint = await CoverTint.tint(thumb: thumb, title: title, model: model)
            }
    }
}
