import SwiftUI

// Settings > Your server > Back up settings (phase 12 batch 7). Rules: Core/SettingsBackup.swift.
struct SettingsBackupView: View {
    @EnvironmentObject private var backup: SettingsBackupModel
    // Read so the page redraws when the sign-in changes.
    @EnvironmentObject private var account: GufyAccountModel
    @State private var confirmRestore = false

    var body: some View {
        List {
            Section {
                Text(statusLine)
                    .accessibilityIdentifier("backupStatus")
                if let message = backup.message {
                    Text(message)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .accessibilityIdentifier("backupMessage")
                }
                if !backup.canUse {
                    Text("Sign in to your Gufy server first.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .accessibilityIdentifier("backupSignInHint")
                }
            }
            Section {
                Toggle("Back up automatically", isOn: $backup.autoBackup)
                    .accessibilityIdentifier("backupAutoToggle")
                    .disabled(!backup.canUse)
                Button("Back up now") { backup.backUpNow() }
                    .accessibilityIdentifier("backupNowButton")
                    .disabled(!backup.canUse || backup.isWorking)
                Button("Restore from server") { confirmRestore = true }
                    .accessibilityIdentifier("backupRestoreButton")
                    .disabled(!backup.canUse || backup.isWorking)
            } footer: {
                Text("Included: your settings and choices, such as sound, looks and playback. Not included: accounts, server addresses, downloads and listening history.")
                    .footerText()
            }
        }
        .navigationTitle("Back up settings")
        .confirmationDialog("Replace the settings on this phone with the backup?", isPresented: $confirmRestore,
                            titleVisibility: .visible) {
            Button("Restore", role: .destructive) { backup.restore() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Your current settings are overwritten.")
        }
    }

    // "Last backup: 5 minutes ago" or "Not backed up yet".
    private var statusLine: String {
        guard let at = backup.lastBackupAt else { return "Not backed up yet" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return "Last backup: " + formatter.localizedString(for: at, relativeTo: Date())
    }
}
