import SwiftUI
import UIKit
import AVFoundation
import MetalKit
import CoreVideo
import Metal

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
    private var renderer: StackedAlphaRenderer?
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
        framebufferOnly = true
        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        isPaused = true                   // we draw ourselves, only when a new frame came
        enableSetNeedsDisplay = false
        alpha = 0
        commands = device?.makeCommandQueue()
        if let device { renderer = StackedAlphaRenderer(device: device, pixelFormat: colorPixelFormat) }
    }

    required init(coder: NSCoder) { fatalError("not used") }

    func start(url: URL, asset: ArtAsset) {
        guard !started else { return }
        started = true
        shownSize = CGSize(width: asset.w, height: asset.h)
        frameMs = max(10, asset.frameMs ?? 40)
        guard commands != nil, renderer != nil else { DispatchQueue.main.async { self.onFailed?() }; return }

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
        guard let out = output, let queue = commands, let renderer else { return }
        let time = out.itemTime(forHostTime: CACurrentMediaTime())
        guard out.hasNewPixelBuffer(forItemTime: time),
              let buffer = out.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else { return }
        guard let drawable = currentDrawable, let cmd = queue.makeCommandBuffer(),
              let frame = renderer.makeTexture(from: buffer) else { return }

        renderer.draw(source: frame.texture, shown: shownSize, into: drawable.texture,
                      commandBuffer: cmd, fit: fit)
        // Keep the video texture alive until the GPU is done with it.
        cmd.addCompletedHandler { _ in _ = frame.keepAlive }
        cmd.present(drawable)
        cmd.commit()
        if !shownFirst {
            shownFirst = true
            UIView.animate(withDuration: 0.3) { self.alpha = 1 }
            onShowing?()
        }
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

// Owns the Metal pieces for drawing stacked-alpha frames: the pipeline and the texture cache.
final class StackedAlphaRenderer {
    let device: MTLDevice
    private let pipeline: MTLRenderPipelineState
    private var cache: CVMetalTextureCache?

    // A video frame as a texture; keepAlive must live until the command buffer completes.
    struct Frame {
        let texture: MTLTexture
        let keepAlive: CVMetalTexture
    }

    init?(device: MTLDevice, pixelFormat: MTLPixelFormat) {
        self.device = device
        guard let library = try? device.makeDefaultLibrary(bundle: Bundle(for: StackedAlphaRenderer.self)),
              let vertex = library.makeFunction(name: "stackedAlphaVertex"),
              let fragment = library.makeFunction(name: "stackedAlphaFragment") else { return nil }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vertex
        desc.fragmentFunction = fragment
        desc.colorAttachments[0].pixelFormat = pixelFormat       // blending stays off
        guard let state = try? device.makeRenderPipelineState(descriptor: desc) else { return nil }
        pipeline = state
        var made: CVMetalTextureCache?
        guard CVMetalTextureCacheCreate(nil, nil, device, nil, &made) == kCVReturnSuccess else { return nil }
        cache = made
    }

    // Wraps a BGRA pixel buffer (the stacked frame, W x 2H) as a Metal texture without copying.
    func makeTexture(from buffer: CVPixelBuffer) -> Frame? {
        guard let cache else { return nil }
        var cvTexture: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            nil, cache, buffer, nil, .bgra8Unorm,
            CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), 0, &cvTexture)
        guard status == kCVReturnSuccess, let cvTexture, let texture = CVMetalTextureGetTexture(cvTexture) else { return nil }
        return Frame(texture: texture, keepAlive: cvTexture)
    }

    // Draws the picture into the target, centred and never stretched. Letterbox bands are cleared.
    // fit = whole picture visible; otherwise it fills the target and the overflow is cropped.
    func draw(source: MTLTexture, shown: CGSize, into target: MTLTexture,
              commandBuffer: MTLCommandBuffer, fit: Bool) {
        let tw = Float(target.width), th = Float(target.height)
        let w = Float(shown.width), h = Float(shown.height)
        guard w > 0, h > 0, tw > 0, th > 0 else { return }
        let s = fit ? min(tw / w, th / h) : max(tw / w, th / h)
        let pw = w * s, ph = h * s
        var map = SIMD4<Float>((tw - pw) / 2 / tw, (th - ph) / 2 / th, pw / tw, ph / th)

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let enc = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentTexture(source, index: 0)
        enc.setFragmentBytes(&map, length: MemoryLayout<SIMD4<Float>>.size, index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        enc.endEncoding()
    }
}
