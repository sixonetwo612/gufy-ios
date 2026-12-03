import SwiftUI

// "Feel the beat": while `on`, the phone taps along with the kick drum.
// Sets `on` back to false by itself when it should stop for good (the app leaves the screen).
// TODO(worker B)
struct BeatTaps: ViewModifier {
    @Binding var on: Bool

    func body(content: Content) -> some View {
        content
    }
}
