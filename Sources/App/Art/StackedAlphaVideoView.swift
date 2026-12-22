import SwiftUI
import UIKit
import AVFoundation
import MetalKit
import CoreImage

// A transparent art video (stacked alpha, see StackedAlpha). The player decodes the frames, a
// display link draws each new frame through StackedAlpha into a see-through Metal view.
// Like the cover player it never touches the music: muted, no audio session, no Now Playing.
// The display link runs only while the view is on screen, the app is active and the video plays.
final class StackedAlphaUIView: MTKView {
    var onShowing: (() -> Void)?
    var onFailed: (() -> Void)?
    var fit = false                       // true = whole picture visible, false = fill and crop
    private var shownSize = CGSize(width: 1, height: 1)   // asset.w x asset.h

    private var player: AVPlayer?
    private var output: AVPlayerItemVideoOutput?
    private var link: CADisplayLink?
    private var commands: MTLCommandQueue?
    private var noteTokens: [NSObjectProtocol] = []
    private var endObserver: NSObjectProtocol?
    private var started = false
    private var shownFirst = false
    private var frameMs = 40

    init() {
        let device = MTLCreateSystemDefaultDevice()
        super.init(frame: .zero, device: device)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        framebufferOnly = false           // Core Image writes into the drawable
        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        isPaused = true                   // we draw ourselves, only when a new frame came
        enableSetNeedsDisplay = false
        alpha = 0
        commands = device?.makeCommandQueue()
    }

    required init(coder: NSCoder) { fatalError("not used") }

    func start(url: URL, asset: ArtAsset) {
        guard !started else { return }
        started = true
        shownSize = CGSize(width: asset.w, height: asset.h)
        frameMs = max(10, asset.frameMs ?? 40)
        guard commands != nil else { DispatchQueue.main.async { self.onFailed?() }; return }

        let item = AVPlayerItem(url: url)
        let out = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        item.add(out)
        output = out

        let p = AVPlayer(playerItem: item)
        p.isMuted = true
        p.volume = 0
        p.allowsExternalPlayback = false
        p.preventsDisplaySleepDuringVideoPlayback = false
        p.audiovisualBackgroundPlaybackPolicy = .pauses
        p.actionAtItemEnd = .none
        player = p

        // Loop: at the end go back to the start (an event, not a timer).
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.player?.seek(to: .zero)
                self?.player?.play()
            }
        }
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            AVAudioSession.interruptionNotification,
            AVAudioSession.mediaServicesWereResetNotification,
            AVPlayerItem.playbackStalledNotification,
            UIApplication.didBecomeActiveNotification,
            UIApplication.willEnterForegroundNotification,
            UIApplication.willResignActiveNotification,
            UIApplication.didEnterBackgroundNotification,
        ]
        noteTokens = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        refresh()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refresh()
    }

    // Play + draw only when on screen and the app is active; otherwise pause both.
    private func refresh() {
        guard started, let p = player else { return }
        let shouldRun = window != nil && UIApplication.shared.applicationState == .active
        if shouldRun {
            if link == nil { makeLink() }
            link?.isPaused = false
            if p.timeControlStatus == .paused { p.play() }
        } else {
            link?.isPaused = true
            p.pause()
        }
    }

    private func makeLink() {
        let l = CADisplayLink(target: LinkTarget(self), selector: #selector(LinkTarget.tick))
        let fps = Float(1000) / Float(frameMs)
        l.preferredFrameRateRange = CAFrameRateRange(minimum: fps / 2, maximum: max(fps, 24), preferred: fps)
        l.add(to: .main, forMode: .common)
        link = l
    }

    // Called by the display link: draw a frame if the video has a new one.
    fileprivate func tick() {
        guard let out = output, let queue = commands else { return }
        let time = out.itemTime(forHostTime: CACurrentMediaTime())
        guard out.hasNewPixelBuffer(forItemTime: time),
              let buffer = out.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else { return }
        guard let drawable = currentDrawable, let cmd = queue.makeCommandBuffer() else { return }

        Self.draw(Self.picture(from: buffer), into: drawable.texture,
                  commandBuffer: cmd, fit: fit)
        cmd.present(drawable)
        cmd.commit()
        if !shownFirst {
            shownFirst = true
            UIView.animate(withDuration: 0.3) { self.alpha = 1 }
            onShowing?()
        }
    }

    // A video frame (stacked, from the player) turned into the see-through picture.
    static func picture(from buffer: CVPixelBuffer) -> CIImage {
        StackedAlpha.composite(CIImage(cvPixelBuffer: buffer))
    }

    // The per-frame drawing: place the picture in the texture and render it there.
    // `place` flips the picture, because render-to-texture does not (pinned by StackedAlphaDrawTests).
    static func draw(_ picture: CIImage, into texture: MTLTexture, commandBuffer: MTLCommandBuffer, fit: Bool) {
        let target = CGSize(width: texture.width, height: texture.height)
        let placed = place(picture, in: target, fit: fit)
        StackedAlpha.context.render(placed, to: texture, commandBuffer: commandBuffer,
                                    bounds: CGRect(origin: .zero, size: target), colorSpace: CGColorSpaceCreateDeviceRGB())
    }

    // Scales the picture (keeping its aspect) into the target, centred, and flips it for Metal
    // (Core Image's y goes up, a texture's y goes down). Never stretches.
    static func place(_ picture: CIImage, in target: CGSize, fit: Bool) -> CIImage {
        let e = picture.extent
        guard e.width > 0, e.height > 0 else { return picture }
        let sx = target.width / e.width
        let sy = target.height / e.height
        let s = fit ? min(sx, sy) : max(sx, sy)
        let w = e.width * s, h = e.height * s
        let tx = (target.width - w) / 2, ty = (target.height - h) / 2
        let placed = picture
            .transformed(by: CGAffineTransform(scaleX: s, y: s))
            .transformed(by: CGAffineTransform(translationX: tx, y: ty))
        // Over clear across the whole target, so letterbox bands are cleared every frame.
        let clear = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0))
            .cropped(to: CGRect(origin: .zero, size: target))
        // Flip vertically inside the target.
        return placed.composited(over: clear)
            .transformed(by: CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -target.height))
    }

    func stop() {
        started = false
        link?.invalidate()
        link = nil
        for t in noteTokens { NotificationCenter.default.removeObserver(t) }
        noteTokens = []
        if let o = endObserver { NotificationCenter.default.removeObserver(o) }
        endObserver = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        output = nil
    }

    deinit {
        link?.invalidate()
        for t in noteTokens { NotificationCenter.default.removeObserver(t) }
    }
}

// The display link keeps its target alive, so it points at this small go-between instead.
private final class LinkTarget: NSObject {
    weak var view: StackedAlphaUIView?
    init(_ view: StackedAlphaUIView) { self.view = view }
    @objc func tick() { view?.tick() }
}

struct StackedAlphaVideoView: UIViewRepresentable {
    let url: URL
    let asset: ArtAsset
    var contentMode: ContentMode = .fit
    var onShowing: () -> Void = {}
    var onFailed: () -> Void = {}

    func makeUIView(context: Context) -> StackedAlphaUIView {
        let view = StackedAlphaUIView()
        view.fit = contentMode == .fit
        view.onShowing = onShowing
        view.onFailed = onFailed
        view.start(url: url, asset: asset)
        return view
    }

    func updateUIView(_ uiView: StackedAlphaUIView, context: Context) {
        uiView.fit = contentMode == .fit
        uiView.onShowing = onShowing
        uiView.onFailed = onFailed
    }

    static func dismantleUIView(_ uiView: StackedAlphaUIView, coordinator: ()) {
        uiView.stop()
    }
}
