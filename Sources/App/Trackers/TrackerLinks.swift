import SwiftUI

// Batch 9a (B3): the tracker entry points. On an artist page (artist = the artist's name) a row per tracker of
// that artist ("Eras" and "News" with the unseen count); on Home (artist = nil) a shelf of all trackers.
// Shows nothing when there is no matching tracker.
struct TrackerLinks: View {
    let artist: String?

    var body: some View {
        // TODO(B3)
        EmptyView()
    }
}
