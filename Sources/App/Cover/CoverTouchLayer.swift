import SwiftUI

// The invisible layer over the Now Playing cover that takes the finger:
// double-tap = like, hold = menu, pinch = full size. It never draws the cover itself.
// `busy` is true while two fingers are pinching, so the page does not pull down.
// TODO(worker A): the gestures, the heart and the menu.
struct CoverTouchLayer: View {
    let track: Track
    let accent: Color
    @Binding var busy: Bool
    @Binding var feelBeat: Bool
    let open: (CoverChoice) -> Void

    var body: some View {
        Color.clear.allowsHitTesting(false)
    }
}
