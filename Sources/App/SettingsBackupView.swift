import SwiftUI

// Settings > Your server > Back up settings (phase 12 batch 7). Rules: Core/SettingsBackup.swift.
struct SettingsBackupView: View {
    var body: some View {
        List {
            Text("Back up settings")   // TODO(builder D): status, Back up now, Restore (asks first), automatic backup
        }
        .navigationTitle("Back up settings")
    }
}
