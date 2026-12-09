import SwiftUI

// Batch 9a (B5): a tracker's tile: the sheet's looping glow GIF with the artist's name (made once per sheet and
// cached), or a still tile when Batch9Keys.sheetGifs is off, in Low Power Mode or in the background.
// B3 places it in the tracker list.
struct SheetGlowTile: View {
    let sheetID: String
    let artist: String

    var body: some View {
        // TODO(B5)
        EmptyView()
    }
}
