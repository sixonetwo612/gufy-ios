import SwiftUI

// The cover alone on black, full size, with pinch and double-tap to zoom.
// TODO(worker A)
struct CoverViewer: View {
    let track: Track
    let close: () -> Void

    var body: some View {
        Color.black.ignoresSafeArea().onTapGesture { close() }
    }
}
