import SwiftUI

// The karaoke controls: Normal / Karaoke / Voice only, the voice level (Karaoke only) and one
// status line. Opened from Now Playing ("music.mic").
struct KaraokeSheet: View {
    @EnvironmentObject private var karaoke: KaraokeModel

    var body: some View {
        // TODO(builder-C)
        NavigationStack {
            Text("Karaoke")
                .accessibilityIdentifier("karaokeSheet")
                .navigationTitle("Karaoke")
        }
    }
}
