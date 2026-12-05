import SwiftUI

// Settings > Looks: theme, font, flat mode, cover tint, app icon, sideways Now Playing.
// Reads and writes LookStore.shared (theme, font, flat, coverTint), AppIconSwitcher (icon)
// and @AppStorage(NowPlayingSideways.key) (sideways, default true).
struct LooksSettingsView: View {
    var body: some View {
        // TODO(looks-ui): the real screen.
        List {
            Text("Looks")
        }
        .navigationTitle("Looks")
    }
}
