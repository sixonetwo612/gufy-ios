import SwiftUI

// Looks as themes: the quick-swap screen, opened by holding the Now Playing background.
// Mockup: gufy_ios-next docs/design/round3/themes/swap.html (out/themes-swap.png).
// TODO(swap): first version; the swap builder replaces it.
//
// Rules that must always hold:
// - Picking a look applies at once (LookStore.shared.setSkin) to Now Playing, Album and Home.
// - Unbuilt looks are shown but cannot be picked (marked "Soon").
// - Identifiers: lookSwap (root), swap.<skin name> (each tray item), swapDone, swapFollowEra.
struct LookSwapView: View {
    let close: () -> Void

    var body: some View {
        let store = LookStore.shared
        NavigationStack {
            List(LookSkin.allCases) { skin in
                Button {
                    store.setSkin(skin)
                } label: {
                    HStack {
                        Text(skin.title)
                        Spacer()
                        if store.skin == skin { Image(systemName: "checkmark") }
                        if !skin.isBuilt { Text("Soon").foregroundStyle(.secondary) }
                    }
                }
                .disabled(!skin.isBuilt)
                .accessibilityIdentifier("swap.\(skin.rawValue)")
            }
            .navigationTitle("Looks")
            .toolbar { Button("Done", action: close).accessibilityIdentifier("swapDone") }
        }
        .accessibilityIdentifier("lookSwap")
    }
}
