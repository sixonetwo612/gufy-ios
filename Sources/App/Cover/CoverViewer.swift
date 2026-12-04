import SwiftUI
import UIKit

// The cover alone on black, full size, with pinch and double-tap to zoom.
// One tap closes it; so does pulling down while not zoomed in. No controls on screen.
struct CoverViewer: View {
    let track: Track
    let close: () -> Void

    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @State private var image: UIImage?
    @State private var sharper = false      // the sharper picture is already loading or loaded
    @State private var pull: CGFloat = 0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let image = image {
                ZoomingCover(
                    image: image,
                    label: "Cover of \(track.album), \(track.artist)",
                    onFirstZoom: { loadSharper() },
                    onTap: close,
                    onPull: { pull = $0 },
                    onPullEnd: { distance, velocity in
                        if distance > 120 || velocity > 900 {
                            close()
                        } else {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { pull = 0 }
                        }
                    })
                .ignoresSafeArea()
                .offset(y: pull)
                .opacity(1 - min(pull / 600, 0.4))
            }
            // For VoiceOver and Switch Control only; a finger just taps the picture.
            Button(action: close) { Color.clear.frame(width: 120, height: 60).contentShape(Rectangle()) }
                .accessibilityLabel("Close")
                .accessibilityIdentifier("coverViewerClose")
                .allowsHitTesting(voiceOver || switchControl)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityAction(.escape) { close() }
        .task { image = await CoverPicture.load(track: track, model: model) }
        .statusBarHidden(true)
    }

    // On the first zoom: a sharper picture (about 3000 px). Not in Low Data Mode, offline or the
    // demo. It is only kept in memory, never saved in the cover store.
    private func loadSharper() {
        guard !sharper, !model.isFake, let thumb = track.thumb, let server = model.server else { return }
        let state = model.network.state
        guard state.isOnline, !state.isConstrained else { return }
        sharper = true
        guard let request = PlexClient.coverRequest(server: server, thumb: thumb, side: 3000, upscale: false) else { return }
        Task {
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            let big = await Task.detached(priority: .userInitiated) {
                LockScreenStill.downsample(data, maxPixel: 3000)
            }.value
            if let big = big { image = big }
        }
    }
}

// A UIScrollView that zooms its one picture. UIKit does this far better than SwiftUI can.
private struct ZoomingCover: UIViewRepresentable {
    let image: UIImage
    let label: String
    let onFirstZoom: () -> Void
    let onTap: () -> Void
    let onPull: (CGFloat) -> Void
    let onPullEnd: (CGFloat, CGFloat) -> Void    // distance pulled down, speed

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> FittingScrollView {
        let scroll = FittingScrollView()
        scroll.delegate = context.coordinator
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 4
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.backgroundColor = .clear
        let picture = UIImageView(image: image)
        picture.contentMode = .scaleAspectFit
        scroll.picture = picture
        scroll.addSubview(picture)
        scroll.isAccessibilityElement = true
        scroll.accessibilityLabel = label
        scroll.accessibilityTraits = .image

        let single = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.singleTap))
        let double = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        double.numberOfTapsRequired = 2
        single.require(toFail: double)
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pulled(_:)))
        pan.delegate = context.coordinator
        for recognizer in [single, double, pan] { scroll.addGestureRecognizer(recognizer) }
        return scroll
    }

    func updateUIView(_ scroll: FittingScrollView, context: Context) {
        context.coordinator.parent = self
        if scroll.picture?.image !== image { scroll.picture?.image = image }
        scroll.accessibilityLabel = label
    }

    // Keeps the picture exactly as big as the screen while not zoomed.
    final class FittingScrollView: UIScrollView {
        var picture: UIImageView?
        override func layoutSubviews() {
            super.layoutSubviews()
            if zoomScale <= 1.001, let picture = picture, picture.frame != bounds {
                picture.frame = bounds
                contentSize = bounds.size
            }
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        var parent: ZoomingCover
        private var zoomedOnce = false

        init(_ parent: ZoomingCover) { self.parent = parent }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            return (scrollView as? FittingScrollView)?.picture
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            if scrollView.zoomScale > 1.02 && !zoomedOnce {
                zoomedOnce = true
                parent.onFirstZoom()
            }
        }

        @objc func singleTap() { parent.onTap() }

        // Double tap: zoom in around the finger, or back out.
        @objc func doubleTap(_ tap: UITapGestureRecognizer) {
            guard let scroll = tap.view as? UIScrollView else { return }
            let animated = !UIAccessibility.isReduceMotionEnabled
            if scroll.zoomScale > 1.02 {
                scroll.setZoomScale(1, animated: animated)
            } else {
                let scale: CGFloat = 2.5
                let point = tap.location(in: scroll.subviews.first)
                let size = CGSize(width: scroll.bounds.width / scale, height: scroll.bounds.height / scale)
                let rect = CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                                  width: size.width, height: size.height)
                scroll.zoom(to: rect, animated: animated)
            }
        }

        // Pulling down closes, but only while not zoomed (when zoomed, the scroll view pans).
        @objc func pulled(_ pan: UIPanGestureRecognizer) {
            let distance = max(0, pan.translation(in: pan.view).y)
            switch pan.state {
            case .changed:
                parent.onPull(distance)
            case .ended:
                parent.onPullEnd(distance, pan.velocity(in: pan.view).y)
            case .cancelled, .failed:
                parent.onPullEnd(0, 0)
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer, let scroll = pan.view as? UIScrollView else { return true }
            let speed = pan.velocity(in: scroll)
            return scroll.zoomScale <= 1.02 && speed.y > abs(speed.x)
        }

        func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool {
            return true
        }
    }
}
