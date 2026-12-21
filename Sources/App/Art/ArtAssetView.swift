import SwiftUI
import UIKit
import ImageIO

// Which art videos may play right now. It reuses the cover rules: MotionRules.pauseReason
// (background, Low Power, heat) and MotionRules.winners / maxPlaying (the newest views win, the
// rest keep their poster). Event driven: it re-decides only on a notification or a view change.
@MainActor
final class ArtPlayCenter {
    static let shared = ArtPlayCenter()

    private var wanting: [(id: ObjectIdentifier, model: ArtAssetModel)] = []
    private var conditions = MotionConditions()

    private init() {
        conditions.appIsActive = UIApplication.shared.applicationState != .background
        conditions.lowPowerMode = SaverWatch.lowPowerOrSaver
        conditions.thermalState = ProcessInfo.processInfo.thermalState
        let notes = NotificationCenter.default
        notes.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.change { $0.appIsActive = false } }
        }
        notes.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.change { $0.appIsActive = true } }
        }
        notes.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.change { $0.lowPowerMode = SaverWatch.lowPowerOrSaver } }
        }
        notes.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.change { $0.thermalState = ProcessInfo.processInfo.thermalState } }
        }
        // The Saver look counts like Low Power Mode: art videos stop and show their poster.
        SaverWatch.watch { [weak self] in
            self?.change { $0.lowPowerMode = SaverWatch.lowPowerOrSaver }
            return self != nil
        }
    }

    private func change(_ edit: (inout MotionConditions) -> Void) {
        var next = conditions
        edit(&next)
        guard next != conditions else { return }
        conditions = next
        decide()
    }

    // A view has a video ready and asks to play (newest asks last).
    func want(_ model: ArtAssetModel) {
        guard !wanting.contains(where: { $0.id == ObjectIdentifier(model) }) else { return }
        wanting.append((ObjectIdentifier(model), model))
        decide()
    }

    func release(_ model: ArtAssetModel) {
        wanting.removeAll { $0.id == ObjectIdentifier(model) }
        model.setPlaying(false)
        decide()
    }

    private func decide() {
        var winners = Set<ObjectIdentifier>()
        if MotionRules.pauseReason(conditions) == nil {
            winners = MotionRules.winners(shownOrder: wanting.map { $0.id })
        }
        for entry in wanting { entry.model.setPlaying(winners.contains(entry.id)) }
    }
}

// What one art view shows and when. Kept apart from SwiftUI so it can be tested with a fake source.
//   1. Poster (or the still itself): from the cache at once, else loaded.
//   2. If the art moves and video is allowed: the video file; it fades in over the poster.
//   3. Nothing at all: the caller's fallback (never an empty or broken view).
@MainActor
final class ArtAssetModel: ObservableObject {
    @Published private(set) var image: UIImage?
    @Published private(set) var imageFile: URL?
    @Published private(set) var videoFile: URL?
    @Published private(set) var playing = false      // the play limits say this video may run now
    @Published var videoShowing = false              // its first frame is on screen
    @Published private var failed = false
    private var loadedAsset: ArtAsset?

    // True when there is nothing of the art to show yet: use the fallback.
    var isFallback: Bool { image == nil }
    // The video view should exist (and so play) only then.
    var showsVideo: Bool { videoFile != nil && playing && !failed }

    func setPlaying(_ on: Bool) {
        if playing != on { playing = on }
        if !on { videoShowing = false }
    }

    func videoFailed() { failed = true; videoShowing = false }

    func load(asset: ArtAsset, source: ArtFileSource, maxPixels: Int) async {
        // A different asset in the same view: forget the old one.
        if loadedAsset != asset {
            loadedAsset = asset
            image = nil; imageFile = nil; videoFile = nil; failed = false; videoShowing = false
            ArtPlayCenter.shared.release(self)
        }
        // 1. the picture to show first
        let (posterSha, posterType): (String?, ArtAsset.Kind) =
            asset.isMoving ? (asset.poster, .png) : (asset.sha256, asset.type)
        var file: URL?
        if let sha = posterSha { file = source.cachedFile(sha256: sha, type: posterType) }
        if file == nil { file = await source.posterFile(for: asset) }
        if Task.isCancelled { return }
        if let file = file, let decoded = await ArtImageLoader.load(file, maxPixels: maxPixels) {
            if Task.isCancelled { return }
            imageFile = file
            image = decoded
        }
        // 2. the video
        guard asset.isMoving, source.videoAllowed, !Task.isCancelled else { return }
        var video = source.cachedFile(sha256: asset.sha256, type: .mp4)
        if video == nil { video = await source.file(for: asset) }
        if Task.isCancelled { return }
        if let video = video {
            videoFile = video
            ArtPlayCenter.shared.want(self)
        }
    }

    func unload() {
        ArtPlayCenter.shared.release(self)
    }
}

// Reads a picture file smaller than the screen needs, off the main thread (ImageIO downsampling:
// the full-size picture is never built). Keeps transparency of PNGs.
enum ArtImageLoader {
    static func load(_ url: URL, maxPixels: Int) async -> UIImage? {
        await Task.detached(priority: .userInitiated) { decode(url, maxPixels: maxPixels) }.value
    }

    nonisolated static func decode(_ url: URL, maxPixels: Int) -> UIImage? {
        let plain: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, plain as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(16, maxPixels),
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// One piece of the owner's art. Never empty or broken: poster/still, else the fallback.
struct ArtAssetView<Fallback: View>: View {
    let asset: ArtAsset
    let source: ArtFileSource
    let contentMode: ContentMode
    let fallback: () -> Fallback

    @StateObject private var model = ArtAssetModel()

    init(asset: ArtAsset, source: ArtFileSource, contentMode: ContentMode,
         @ViewBuilder fallback: @escaping () -> Fallback) {
        self.asset = asset
        self.source = source
        self.contentMode = contentMode
        self.fallback = fallback
    }

    var body: some View {
        ZStack {
            if let image = model.image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    // A see-through video would show the still under it too: hide the still once
                    // the video's first frame is on screen (never before, so there is no gap).
                    .opacity(hidesStill ? 0 : 1)
            } else {
                fallback()
            }
            if model.showsVideo, let url = model.videoFile {
                video(url)
                    .id(url)
                    .fxMarker(.motion)
                    .opacity(model.videoShowing ? 1 : 0)
                    .animation(.easeInOut(duration: 0.3), value: model.videoShowing)
                    .allowsHitTesting(false)
            }
        }
        .aspectRatio(asset.aspect, contentMode: contentMode)
        .task(id: asset) {
            await model.load(asset: asset, source: source, maxPixels: Self.pixelLimit(for: asset))
        }
        .onDisappear { model.unload() }
    }

    private var hidesStill: Bool { asset.alpha == .stacked && model.videoShowing }

    @ViewBuilder
    private func video(_ url: URL) -> some View {
        if asset.alpha == .stacked {
            StackedAlphaVideoView(url: url, asset: asset, contentMode: contentMode,
                                  onShowing: { model.videoShowing = true },
                                  onFailed: { model.videoFailed() })
        } else {
            ArtLoopVideoView(url: url, contentMode: contentMode,
                             onShowing: { model.videoShowing = true },
                             onFailed: { model.videoFailed() })
        }
    }

    // Enough pixels for a big phone screen, never more than the picture has.
    static func pixelLimit(for asset: ArtAsset) -> Int {
        min(max(asset.w, asset.h), 1600)
    }
}
