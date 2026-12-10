import SwiftUI

// Batch 9e (Sing and record): the sheet from Now Playing > More. TODO(B2): stub; B2 builds it.
struct SingRecordSheet: View {
    @EnvironmentObject private var player: PlayerModel

    var body: some View {
        VStack {
            Text("Sing and record")
        }
        .accessibilityIdentifier("singRecordSheet")
    }
}
