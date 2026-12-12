import SwiftUI
import UIKit

// The two picture shapes a card can be shared in.
enum ShareFormat: String, CaseIterable, Identifiable {
    case story = "Story"
    case square = "Square"

    var id: String { rawValue }
    // Real pixel size of the finished picture (rendered at scale 1).
    var size: CGSize {
        switch self {
        case .story: return CGSize(width: 1080, height: 1920)
        case .square: return CGSize(width: 1080, height: 1080)
        }
    }
}

// Turns a card view into a JPEG file in a temporary folder.
enum ShareCardImage {
    // Draws the card at exactly its pixel size, with a fixed text size so the phone's setting
    // never changes the picture. Returns nil if drawing or saving failed.
    // The picture holds only what the card shows: a JPEG made from pixels has no server address,
    // token or path in it, and the file name is built from the safe title and artist only.
    // Only the drawing runs on the main thread; the JPEG encode and file write run in the background.
    @MainActor
    static func makeFile<Card: View>(card: Card, format: ShareFormat, name: String) async -> URL? {
        let renderStart = Date()
        let size = format.size
        let view = card
            .frame(width: size.width, height: size.height)
            .environment(\.dynamicTypeSize, .large)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        renderer.proposedSize = ProposedViewSize(size)
        guard let image = renderer.uiImage else { return nil }
        let renderMs = Int(Date().timeIntervalSince(renderStart) * 1000)
        let saveStart = Date()
        let url = await Task.detached(priority: .userInitiated) { () -> URL? in
            guard let data = image.jpegData(compressionQuality: 0.9) else { return nil }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("gufy-share", isDirectory: true)
            // Remove older pictures so the folder never grows.
            try? FileManager.default.removeItem(at: folder)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let url = folder.appendingPathComponent(name + ".jpg")
                try data.write(to: url, options: .atomic)
                return url
            } catch {
                return nil
            }
        }.value
        let saveMs = Int(Date().timeIntervalSince(saveStart) * 1000)
        Log.shared.write("share card \(name): render \(renderMs) ms, save \(saveMs) ms")
        return url
    }
}

// Shows a finished card small, so it fits the sheet.
struct ShareCardPreview<Card: View>: View {
    let format: ShareFormat
    let card: Card

    var body: some View {
        GeometryReader { proxy in
            let size = format.size
            let scale = min(proxy.size.width / size.width, proxy.size.height / size.height)
            card
                .frame(width: size.width, height: size.height)
                .environment(\.dynamicTypeSize, .large)
                .scaleEffect(scale)
                .frame(width: size.width * scale, height: size.height * scale)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }
}

// The Story/Square choice and the Share button. The picture is redrawn when `renderKey` changes.
struct ShareControls<Card: View>: View {
    @Binding var format: ShareFormat
    let fileName: String
    let shareTitle: String
    let renderKey: String
    let shareId: String
    // A link that opens this in Gufy; it travels with the picture as text. Nil = picture only.
    var link: URL? = nil
    // False while the card is not on screen (e.g. a pager page nobody is looking at): no drawing then.
    var active: Bool = true
    let card: (ShareFormat) -> Card
    @State private var file: URL?

    var body: some View {
        VStack(spacing: 14) {
            Picker("Shape", selection: $format) {
                ForEach(ShareFormat.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("shareFormatPicker")
            if let file = file {
                ShareLink(item: file,
                          message: link.map { Text("\(shareTitle) in Gufy\n\($0.absoluteString)") },
                          preview: SharePreview(shareTitle)) { shareLabel }
                    .accessibilityIdentifier(shareId)
            } else {
                shareLabel.opacity(0.4)
                    .accessibilityIdentifier(shareId)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Not ready yet")
            }
        }
        .task(id: "\(renderKey)|\(format.rawValue)|\(active)") {
            file = nil
            guard active else { return }
            // Let the page draw first, then do the heavy work.
            await Task.yield()
            if Task.isCancelled { return }
            let made = await ShareCardImage.makeFile(card: card(format), format: format, name: fileName)
            // Skip a stale picture if the key changed while it was being made.
            if Task.isCancelled { return }
            file = made
        }
    }

    private var shareLabel: some View {
        Label("Share", systemImage: "square.and.arrow.up")
            .font(Velvet.Font.semibold(17, relativeTo: .body))
            .foregroundColor(Velvet.Color.ink)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Velvet.Color.primary, in: RoundedRectangle(cornerRadius: 14))
    }
}
