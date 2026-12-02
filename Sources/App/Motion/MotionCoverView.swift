import SwiftUI
import UIKit
import AVFoundation

// A looping, silent video that fills its frame. It must never touch the music:
// - muted, no external playback, no screen-awake request, pauses in the background;
// - no AVAudioSession call anywhere, no Now Playing info, no remote commands.
// It stays invisible until its first picture is ready, so the still cover underneath
// never flashes black.
final class MotionPlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    private var videoLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var readyObservation: NSKeyValueObservation?
    private var statusObservation: NSKeyValueObservation?
    private var started = false

    // Called once on the main thread when the first picture can be shown / when playing failed.
    var onShowing: (() -> Void)?
    var onFailed: (() -> Void)?

    func start(_ url: URL) {
        guard !started else { return }
        started = true
        alpha = 0
        clipsToBounds = true
        isUserInteractionEnabled = false

        let queue = AVQueuePlayer()
        queue.isMuted = true
        queue.volume = 0
        queue.allowsExternalPlayback = false
        queue.preventsDisplaySleepDuringVideoPlayback = false
        queue.audiovisualBackgroundPlaybackPolicy = .pauses
        queue.actionAtItemEnd = .advance     // AVPlayerLooper keeps the next round queued
        player = queue

        let item = AVPlayerItem(url: url)
        let loop = AVPlayerLooper(player: queue, templateItem: item)
        looper = loop

        videoLayer.videoGravity = .resizeAspectFill
        videoLayer.player = queue

        readyObservation = videoLayer.observe(\.isReadyForDisplay, options: [.new]) { [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            DispatchQueue.main.async { self?.fadeIn() }
        }
        statusObservation = loop.observe(\.status, options: [.new]) { [weak self] looper, _ in
            guard looper.status == .failed else { return }
            DispatchQueue.main.async { self?.onFailed?() }
        }
        queue.play()
    }

    private func fadeIn() {
        guard player != nil, alpha == 0 else { return }
        UIView.animate(withDuration: 0.3) { self.alpha = 1 }
        onShowing?()
    }

    // Stops and lets go of everything. Safe to call twice.
    func stop() {
        readyObservation = nil
        statusObservation = nil
        player?.pause()
        looper?.disableLooping()
        videoLayer.player = nil
        looper = nil
        player = nil
        started = false
    }

    deinit {
        readyObservation = nil
        statusObservation = nil
    }
}

// The SwiftUI wrapper. Creating it starts the video; removing it from the screen stops and
// releases the player at once.
struct MotionCoverView: UIViewRepresentable {
    let url: URL
    var onShowing: () -> Void = {}
    var onFailed: () -> Void = {}

    func makeUIView(context: Context) -> MotionPlayerUIView {
        let view = MotionPlayerUIView()
        view.onShowing = onShowing
        view.onFailed = onFailed
        view.start(url)
        return view
    }

    func updateUIView(_ uiView: MotionPlayerUIView, context: Context) {
        uiView.onShowing = onShowing
        uiView.onFailed = onFailed
    }

    static func dismantleUIView(_ uiView: MotionPlayerUIView, coordinator: ()) {
        uiView.stop()
    }
}

// The moving layer on top of a still cover. Draws nothing until this cover has a video that is
// allowed to play; the cover is shown/hidden by MotionCoverCenter through the slot.
struct MotionCoverLayer: View {
    let album: MotionAlbum
    let isFake: Bool
    let network: () -> NetworkState
    // Part of the test id, so a test can tell which cover is moving ("motionCover.header").
    var idSuffix = ""

    @StateObject private var slot = MotionCoverSlot()
    @State private var showing = false

    var body: some View {
        ZStack {
            if let url = slot.playing {
                MotionCoverView(
                    url: url,
                    onShowing: { showing = true },
                    onFailed: { slot.playbackFailed() })
                    .id(url)
                    // The UI test looks for this once the video is really on screen.
                    .accessibilityElement(children: .ignore)
                    .accessibilityIdentifier(showing ? "motionCover\(idSuffix)" : "motionCoverLoading\(idSuffix)")
            }
        }
        .allowsHitTesting(false)
        .onChange(of: slot.playing) { _, _ in showing = false }
        .onAppear { slot.appear(album: album, isFake: isFake, network: network) }
        .onDisappear { slot.disappear() }
        // The same cover view reused for another album (a recycled row): start over.
        .onChange(of: album) { _, new in
            slot.disappear()
            slot.appear(album: new, isFake: isFake, network: network)
        }
    }
}
