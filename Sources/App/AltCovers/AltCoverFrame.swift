import SwiftUI

// Batch 9a (B5): wraps an album cover. When the album has alternate pictures (AltCoverStore) and
// Batch9Keys.altCoverSeconds is not 0, it shows the cover and the pictures in turn (AltCoverMath), else just `content`.
// A picture is drawn over `content` at content's size, clipped to `corner`, so the layout never moves.
// Stops while the app is in the background or in Low Power Mode.
struct AltCoverFrame<Content: View>: View {
    let albumKey: String
    let corner: CGFloat
    let content: Content

    init(albumKey: String, corner: CGFloat = Velvet.Shape.cover, @ViewBuilder content: () -> Content) {
        self.albumKey = albumKey
        self.corner = corner
        self.content = content()
    }

    var body: some View {
        // TODO(B5)
        content
    }
}
