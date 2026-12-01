import Foundation
import UIKit
import ImageIO
import MediaPlayer

// The big, sharp cover for the lock screen, and (on iOS 26) the moving Apple Music cover.
//
// Battery rules (DESIGN.md "Performance and battery"):
// - Everything here runs off the main thread.
// - Only the CURRENT album's still picture is kept in memory (PlayerModel holds it).
// - The moving video is fetched ONLY when iOS asks for it (someone is looking at the lock screen,
//   and not in Low Power Mode, Low Data Mode, high heat or Reduce Motion), never ahead of time.

enum LockScreenStill {
    // About the pixel size the lock screen asks for. Never bigger than this.
    static let side = 1400

    // The cover as a picture at most `side` pixels across: from the disk cache, else from Plex.
    // Decoded with ImageIO downsampling (no full-size picture is ever built) on a background thread.
    static func load(thumb: String, server: PlexServer) async -> UIImage? {
        return await Task.detached(priority: .utility) { () -> UIImage? in
            let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("covers", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Same naming as CoverStore: a hash of server + picture + size, no token in it.
            let key = Format.fnv1a64Hex("\(server.machine)|\(thumb)|\(side)")
            let file = folder.appendingPathComponent(key + ".img")
            if let data = try? Data(contentsOf: file), let image = downsample(data, maxPixel: side) {
                Log.shared.write("lock art kind=still size=\(side) cache=hit")
                return image
            }
            guard let request = PlexClient.coverRequest(server: server, thumb: thumb, side: side, upscale: false) else {
                Log.shared.write("lock art kind=still size=\(side) cache=miss result=failed reason=bad-request")
                return nil
            }
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    Log.shared.write("lock art kind=still size=\(side) cache=miss result=failed reason=http-\(http.statusCode)")
                    return nil
                }
                guard let image = downsample(data, maxPixel: side) else {
                    Log.shared.write("lock art kind=still size=\(side) cache=miss result=failed reason=not-an-image")
                    return nil
                }
                try? data.write(to: file, options: .atomic)
                Log.shared.write("lock art kind=still size=\(side) cache=miss result=ok bytes=\(data.count)")
                return image
            } catch {
                let code = (error as? URLError)?.code.rawValue ?? 0
                Log.shared.write("lock art kind=still size=\(side) cache=miss result=failed reason=network-\(code)")
                return nil
            }
        }.value
    }

    // Decodes a picture straight to at most `maxPixel` pixels across.
    static func downsample(_ data: Data, maxPixel: Int) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg, scale: 1, orientation: .up)
    }

    // The picture drawn to fill `size` (pixels), cropping the edges: a square cover becomes a 3:4 one.
    // Never bigger than `side` on a side.
    static func fill(_ image: UIImage, to size: CGSize) -> UIImage {
        guard size.width > 0, size.height > 0, image.size.width > 0, image.size.height > 0 else { return image }
        let shrink = min(1, CGFloat(side) / max(size.width, size.height))
        let target = CGSize(width: (size.width * shrink).rounded(), height: (size.height * shrink).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let scale = max(target.width / image.size.width, target.height / image.size.height)
        let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let origin = CGPoint(x: (target.width - drawn.width) / 2, y: (target.height - drawn.height) / 2)
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: origin, size: drawn))
        }
    }
}

// The iOS 26 moving artwork for the lock screen. Older iOS versions never touch this.
@available(iOS 26.0, *)
enum LockScreenMotion {
    // The now-playing entries to add: the full-screen (3:4) and the small (1:1) moving cover,
    // only those this iOS says it supports. The same artwork ID is used for the same album,
    // so iOS never asks twice for one album.
    static func entries(albumKey: String, artist: String, album: String, still: UIImage) -> [String: Any] {
        let supported = MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys
        var result: [String: Any] = [:]
        var offered: [String] = []
        if supported.contains(MPNowPlayingInfoProperty3x4AnimatedArtwork) { offered.append("tall") }
        if supported.contains(MPNowPlayingInfoProperty1x1AnimatedArtwork) { offered.append("square") }
        Log.shared.write("lock art motion offered=\(offered.isEmpty ? "none" : offered.joined(separator: ",")) ios=\(UIDevice.current.systemVersion)")
        if supported.contains(MPNowPlayingInfoProperty3x4AnimatedArtwork) {
            result[MPNowPlayingInfoProperty3x4AnimatedArtwork] =
                make(kind: .tall, albumKey: albumKey, artist: artist, album: album, still: still)
        }
        if supported.contains(MPNowPlayingInfoProperty1x1AnimatedArtwork) {
            result[MPNowPlayingInfoProperty1x1AnimatedArtwork] =
                make(kind: .square, albumKey: albumKey, artist: artist, album: album, still: still)
        }
        return result
    }

    private static func make(kind: MotionKind, albumKey: String, artist: String, album: String,
                             still: UIImage) -> MPMediaItemAnimatedArtwork {
        return MPMediaItemAnimatedArtwork(
            artworkID: "gufy-\(albumKey)-\(kind.rawValue)",
            previewImageRequestHandler: { size in
                // Fast and from memory: the still we already hold, cropped to the right shape.
                Log.shared.write("lock art kind=\(kind.rawValue) asked=preview size=\(Int(size.width))x\(Int(size.height))")
                return LockScreenStill.fill(still, to: size)
            },
            videoAssetFileURLRequestHandler: { size in
                let side = Int(min(size.width, size.height).rounded())
                Log.shared.write("lock art kind=\(kind.rawValue) asked=video size=\(Int(size.width))x\(Int(size.height))")
                let file = await AppleMotionService.shared.videoFile(
                    albumKey: albumKey, artist: artist, album: album, kind: kind, side: side)
                if file != nil { Log.shared.write("lock art kind=\(kind.rawValue) handed=video") }
                return file
            })
    }
}
