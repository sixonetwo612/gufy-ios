import SwiftUI

// Batch 5b: Search's "In your library" lyrics section: hits from the Gufy server's library-wide lyrics search (when signed in, 3+
// characters, debounced), minus songs the phone's own Lyrics section already shows (`shownKeys`), mapped to local tracks by key and
// played like the rows above. Shows nothing when signed out, offline, or the server is too old. Built by IF.
struct ServerLyricsSection: View {
    let query: String
    let shownKeys: Set<String>

    var body: some View {
        EmptyView() // TODO(IF)
    }
}
