import SwiftUI

// The screensaver: the full-screen visualizer (with the user's look settings) and a dim
// song title low down. Any tap closes it; that tap does nothing else.
struct ScreensaverView: View {
    var body: some View {
        ZStack {
            MilkView()
            VStack {
                Spacer()
                SongCaption(showCover: false, visibleSeconds: 4, brightness: 0.55, unit: 1)
                    .padding(.bottom, 40)
            }
            .allowsHitTesting(false)
            // Catches every tap so the visualizer under it never sees one.
            Color.black.opacity(0.001)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { ScreensaverController.shared.tapped() }
                .accessibilityElement()
                .accessibilityLabel("Screensaver, tap to close")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("screensaver")
        }
        .ignoresSafeArea()
        .statusBarHidden(true)
    }
}
