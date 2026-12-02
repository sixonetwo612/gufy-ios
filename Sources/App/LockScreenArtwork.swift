import Foundation
import UIKit
import ImageIO
import MediaPlayer
import AVFoundation
import Accessibility

// The big, sharp cover for the lock screen, and (on iOS 26) the moving Apple Music cover.
//
// Battery rules (DESIGN.md "Performance and battery"):
// - Everything here runs off the main thread.
// - Only the CURRENT album's still picture is kept in memory (PlayerModel holds it).
// - The moving video is fetched once per album when the album starts (iOS only plays video that is
//   already a local file, so it must be on disk BEFORE the artwork is offered). It is cached, so
//   each album downloads once; Low Data Mode is respected. No timers, no repeating work.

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
            // A still saved with a downloaded album works with no network (about 600 px; enough for the lock screen).
            if let saved = DownloadStore.shared.coverFile(thumb: thumb),
               let data = try? Data(contentsOf: saved), let image = downsample(data, maxPixel: side) {
                Log.shared.write("lock art kind=still size=\(side) cache=downloaded")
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
    // The video's width / height must be this close to the shape iOS wants (3:4 or 1:1).
    static let aspectTolerance = 0.06

    // Pure test: does a video of this size fit the shape? (Unit tested.)
    static func aspectFits(width: Double, height: Double, kind: MotionKind) -> Bool {
        guard width > 0, height > 0 else { return false }
        let wanted = kind == .tall ? 0.75 : 1.0
        return abs(width / height - wanted) <= aspectTolerance
    }

    // Builds the now-playing entries for one album, ready to attach. For each shape this iOS
    // supports, the video is fetched FIRST (from the cache when we have it), checked, and only
    // then offered. A shape with no video (or a video of the wrong shape) is left out, so an
    // album without a motion cover gets no animated artwork at all.
    @MainActor
    static func prepare(albumKey: String, artist: String, album: String, still: UIImage,
                        network: NetworkState = NetworkState()) async -> [String: Any] {
        let supported = MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys
        // Settings > "Fill the lock screen" off: square only, no tall shape at all.
        let fillScreen = UserDefaults.standard.object(forKey: "lock.fillScreen") as? Bool ?? true
        var shapes: [(key: String, kind: MotionKind)] = []
        if fillScreen && supported.contains(MPNowPlayingInfoProperty3x4AnimatedArtwork) {
            shapes.append((key: MPNowPlayingInfoProperty3x4AnimatedArtwork, kind: .tall))
        }
        if supported.contains(MPNowPlayingInfoProperty1x1AnimatedArtwork) {
            shapes.append((key: MPNowPlayingInfoProperty1x1AnimatedArtwork, kind: .square))
        }

        let offered = shapes.map { $0.kind.rawValue }
        let thermal: String
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = "nominal"
        case .fair: thermal = "fair"
        case .serious: thermal = "serious"
        case .critical: thermal = "critical"
        @unknown default: thermal = "unknown"
        }
        func flag(_ on: Bool) -> Int { on ? 1 : 0 }
        Log.shared.write("lock art motion offered=\(offered.isEmpty ? "none" : offered.joined(separator: ",")) ios=\(UIDevice.current.systemVersion) lowPower=\(flag(ProcessInfo.processInfo.isLowPowerModeEnabled)) reduceMotion=\(flag(UIAccessibility.isReduceMotionEnabled)) autoplayVideo=\(flag(UIAccessibility.isVideoAutoplayEnabled)) animatedImages=\(flag(AccessibilitySettings.animatedImagesEnabled)) thermal=\(thermal)")

        // The screen's real pixel width: the video is chosen at least this wide.
        let side = Int(UIScreen.main.nativeBounds.width)
        var result: [String: Any] = [:]
        for shape in shapes {
            let mayDownload = OwnMotionCoverStore.mayDownload(network: network)
            let store = OwnMotionCoverStore.shared
            var found: URL? = DownloadStore.shared.motionFile(albumKey: albumKey, kind: shape.kind)   // kept with a downloaded album: no network needed
            if found != nil {
                // nothing more to look for
            } else if shape.kind == .tall {
                // Tall: Apple first, then the user's own, then a pan made on the phone (cached on disk).
                let apple = await AppleMotionService.shared.videoFile(
                    albumKey: albumKey, artist: artist, album: album, kind: .tall, side: side)
                let own = apple != nil ? nil
                    : await store.videoFile(artist: artist, album: album, tall: true, mayDownload: mayDownload)
                switch MotionSourcePick.lockTall(apple: apple != nil, own: own != nil, canMake: true) {
                case .apple: found = apple
                case .own: found = own
                case .phoneMade: found = await TallCoverMaker.shared.file(albumKey: albumKey, still: still, width: side)
                case .none: found = nil
                }
            } else {
                // Square: the user's own first, then Apple.
                let own = await store.videoFile(artist: artist, album: album, tall: false, mayDownload: mayDownload)
                let apple = own != nil ? nil
                    : await AppleMotionService.shared.videoFile(
                        albumKey: albumKey, artist: artist, album: album, kind: .square, side: side)
                switch MotionSourcePick.lockSquare(own: own != nil, apple: apple != nil) {
                case .own: found = own
                case .apple: found = apple
                default: found = nil
                }
            }
            guard let file = found else { continue }
            guard let video = await inspect(file) else {
                Log.shared.write("lock art kind=\(shape.kind.rawValue) skipped reason=unreadable")
                continue
            }
            let w = Int(video.size.width.rounded()), h = Int(video.size.height.rounded())
            guard aspectFits(width: Double(video.size.width), height: Double(video.size.height), kind: shape.kind) else {
                Log.shared.write("lock art kind=\(shape.kind.rawValue) skipped reason=aspect video=\(w)x\(h)")
                continue
            }
            result[shape.key] = make(kind: shape.kind, albumKey: albumKey, file: file,
                                     firstFrame: video.firstFrame, still: still)
            Log.shared.write("lock art motion ready kind=\(shape.kind.rawValue) video=\(w)x\(h)")
        }
        return result
    }

    // The video's shown size (turned the right way up) and its first picture.
    private static func inspect(_ file: URL) async -> (size: CGSize, firstFrame: UIImage?)? {
        let asset = AVURLAsset(url: file)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let natural = try? await track.load(.naturalSize),
              let transform = try? await track.load(.preferredTransform) else { return nil }
        let turned = natural.applying(transform)
        let size = CGSize(width: abs(turned.width), height: abs(turned.height))
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        var frame: UIImage?
        if let made = try? await generator.image(at: .zero) {
            frame = UIImage(cgImage: made.image, scale: 1, orientation: .up)
        }
        return (size, frame)
    }

    // One animated artwork. Both answers come straight from memory / disk: no network here.
    private static func make(kind: MotionKind, albumKey: String, file: URL,
                             firstFrame: UIImage?, still: UIImage) -> MPMediaItemAnimatedArtwork {
        return MPMediaItemAnimatedArtwork(
            artworkID: "gufy-\(albumKey)-\(kind.rawValue)",
            previewImageRequestHandler: { size in
                // iOS wants the video's first frame; the still is the fallback.
                let source = firstFrame ?? still
                Log.shared.write("lock art kind=\(kind.rawValue) asked=preview size=\(Int(size.width))x\(Int(size.height)) gave=\(firstFrame != nil ? "first-frame" : "still")")
                return LockScreenStill.fill(source, to: size)
            },
            videoAssetFileURLRequestHandler: { size in
                Log.shared.write("lock art kind=\(kind.rawValue) asked=video size=\(Int(size.width))x\(Int(size.height))")
                Log.shared.write("lock art kind=\(kind.rawValue) handed=video")
                return file
            })
    }
}
