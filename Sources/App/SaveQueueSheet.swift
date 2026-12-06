import SwiftUI

// Queue > menu > Save as playlist: asks for a name and makes a Plex playlist of `tracks` (in queue order).
// TODO(playlists builder): name field, Save makes the playlist on Plex, then the Playlists tab shows it.
struct SaveQueueSheet: View {
    let tracks: [Track]

    var body: some View {
        Text("Save as playlist")
    }
}
