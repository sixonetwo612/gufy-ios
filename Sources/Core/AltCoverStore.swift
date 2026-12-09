import CoreGraphics
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

// Batch 9a (B5): the user's own extra pictures for an album (desktop: alt_covers.rs).
// Pictures are kept as square copies of their middle under a name made from the file's contents.
// Videos and moving pictures are not supported yet (still pictures only).

// The pure part: which picture files belong to which album, in order. Easy to test.
struct AltCoverIndex: Codable, Equatable {
    var pictures: [String: [String]] = [:]

    // Reads the saved file. Missing or broken data gives an empty index; odd names are dropped.
    static func decode(_ data: Data?) -> AltCoverIndex {
        guard let data = data, var index = try? JSONDecoder().decode(AltCoverIndex.self, from: data) else {
            return AltCoverIndex()
        }
        for (key, names) in index.pictures {
            let clean = names.filter { !$0.isEmpty && !$0.contains("/") && !$0.contains("..") }
            index.pictures[key] = clean.isEmpty ? nil : clean
        }
        return index
    }

    func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(self)) ?? Data()
    }

    func names(for key: String) -> [String] { pictures[key] ?? [] }

    // Every picture file any album uses.
    var allNames: Set<String> { Set(pictures.values.flatMap { $0 }) }

    func isUsed(_ name: String) -> Bool { pictures.values.contains { $0.contains(name) } }

    // Adds a picture to the end of an album's list. False when the album is full or already has it.
    @discardableResult
    mutating func add(_ name: String, to key: String) -> Bool {
        var list = names(for: key)
        guard list.count < AltCoverMath.maxPictures, !list.contains(name) else { return false }
        list.append(name)
        pictures[key] = list
        return true
    }

    // Takes a picture out of one album's list.
    @discardableResult
    mutating func remove(_ name: String, from key: String) -> Bool {
        var list = names(for: key)
        guard let at = list.firstIndex(of: name) else { return false }
        list.remove(at: at)
        pictures[key] = list.isEmpty ? nil : list
        return true
    }

    // Moves a picture to a new place in the list (clamped to the ends).
    @discardableResult
    mutating func move(_ name: String, in key: String, to newPlace: Int) -> Bool {
        var list = names(for: key)
        guard let at = list.firstIndex(of: name) else { return false }
        list.remove(at: at)
        list.insert(name, at: max(0, min(newPlace, list.count)))
        pictures[key] = list
        return true
    }
}

// The store on disk. Changes are published so the frames and the button update.
@MainActor
final class AltCoverStore: ObservableObject {
    // The side of the saved square picture (desktop SIDE).
    nonisolated static let side = 1000

    // The real store, or with -FakePlex -FakeAltCovers a throw-away one in the temp folder with two made-up pictures.
    static let shared: AltCoverStore = {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-FakePlex") && arguments.contains("-FakeAltCovers") {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("alt_covers_demo", isDirectory: true)
            try? FileManager.default.removeItem(at: folder)
            let store = AltCoverStore(folder: folder)
            store.seedDemo()
            return store
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return AltCoverStore(folder: base)
    }()

    @Published private(set) var index: AltCoverIndex

    private let indexFile: URL
    private let pictureFolder: URL

    // `folder` holds alt_covers.json and the alt_covers/ folder of pictures.
    init(folder: URL) {
        indexFile = folder.appendingPathComponent("alt_covers.json")
        pictureFolder = folder.appendingPathComponent("alt_covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: pictureFolder, withIntermediateDirectories: true)
        index = AltCoverIndex.decode(try? Data(contentsOf: indexFile))
    }

    func names(for key: String) -> [String] { index.names(for: key) }
    func url(for name: String) -> URL { pictureFolder.appendingPathComponent(name) }

    // Adds a picture from its file bytes. Done off the main thread. False when full or not a picture.
    func add(data: Data, to key: String) async -> Bool {
        guard AltCoverMath.roomLeft(count: index.names(for: key).count) > 0 else { return false }
        let folder = pictureFolder
        let name: String? = await Task.detached(priority: .utility) {
            guard let jpeg = Self.squareJPEG(from: data) else { return nil }
            let name = ContentHash.of(data) + ".jpg"
            let file = folder.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: file.path) {
                guard (try? jpeg.write(to: file, options: .atomic)) != nil else { return nil }
            }
            return name
        }.value
        guard let name = name else { return false }
        guard AltCoverMath.roomLeft(count: index.names(for: key).count) > 0, index.add(name, to: key) else {
            deleteIfUnused(name)
            return false
        }
        save()
        return true
    }

    func remove(_ name: String, from key: String) {
        guard index.remove(name, from: key) else { return }
        save()
        deleteIfUnused(name)
    }

    func move(_ name: String, in key: String, to place: Int) {
        guard index.move(name, in: key, to: place) else { return }
        save()
    }

    private func save() {
        try? index.encoded().write(to: indexFile, options: .atomic)
    }

    // A picture file goes only when no album uses it any more.
    private func deleteIfUnused(_ name: String) {
        if !index.isUsed(name) { try? FileManager.default.removeItem(at: url(for: name)) }
    }

    // Two solid-colour pictures for the first fake album (UI tests).
    private func seedDemo() {
        let colours: [UIColor] = [.systemRed, .systemBlue]
        for colour in colours {
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64),
                                                   format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
            let jpeg = renderer.jpegData(withCompressionQuality: 0.9) { context in
                colour.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            }
            let name = ContentHash.of(jpeg) + ".jpg"
            try? jpeg.write(to: url(for: name))
            index.add(name, to: "album-0")
        }
        save()
    }

    // MARK: picture work (no main thread needed)

    // The middle square of a picture, at most `side` across, as JPEG bytes. nil when the bytes are no picture.
    nonisolated static func squareJPEG(from data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        // Decode a reduced copy (turned upright) so a huge photo never sits whole in memory.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: side * 3,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let box = AltCoverMath.centreSquare(width: CGFloat(image.width), height: CGFloat(image.height))
        guard box.width >= 1, let cropped = image.cropping(to: box.integral) else { return nil }
        let out = min(side, cropped.width)
        guard let context = CGContext(data: nil, width: out, height: out, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: out, height: out))
        guard let square = context.makeImage() else { return nil }
        let bytes = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, square, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { return nil }
        return bytes as Data
    }

    // A picture file shrunk to about `maxPixel` across with ImageIO (never the full size in memory).
    nonisolated static func loadImage(at url: URL, maxPixel: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(32, maxPixel),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}
