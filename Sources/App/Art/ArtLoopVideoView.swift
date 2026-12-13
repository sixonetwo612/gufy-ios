import SwiftUI
import AVFoundation

// A plain (not transparent) art video: loops forever, muted, never stretched.
// It reuses the cover player (MotionPlayerUIView), so it never touches the music, pauses in the
// background and starts again after iOS stops it.
struct ArtLoopVideoView: UIViewRepresentable {
    let url: URL
    var contentMode: ContentMode = .fill
    var onShowing: () -> Void = {}
    var onFailed: () -> Void = {}

    func makeUIView(context: Context) -> MotionPlayerUIView {
        let view = MotionPlayerUIView()
        view.gravity = contentMode == .fit ? .resizeAspect : .resizeAspectFill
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
