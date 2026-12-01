import SwiftUI

// Settings and debug tools: server, refresh, sign out, the phase 1 test tone and the log.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var tone: TonePlayer
    @EnvironmentObject private var player: PlayerModel
    @AppStorage(PlaybackQuality.storageKey) private var quality = PlaybackQuality.automatic.rawValue
    @Environment(\.dismiss) private var dismiss

    // Version text, e.g. "v0.1.0 (build 12) abc1234".
    private var versionLine: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let commit = info?["GufyCommit"] as? String ?? "?"
        return "v\(version) (build \(build)) \(commit)"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let server = model.server {
                        LabeledContent("Server", value: server.name)
                        LabeledContent("Connection", value: server.remote ? "Over the internet" : "Home network")
                    } else {
                        Text("Not connected to a server")
                    }
                    LabeledContent("Songs", value: "\(model.index.tracks.count)")
                    if !model.isFake && model.phase == .ready {
                        Button(action: { model.refresh() }) {
                            Text(model.isRefreshing ? "Refreshing…" : "Refresh library")
                        }
                        .disabled(model.isRefreshing)
                    }
                    if !model.isFake && model.phase != .signedOut {
                        Button("Sign out", role: .destructive) {
                            model.signOut()
                            dismiss()
                        }
                    }
                } header: {
                    Text("Plex")
                }

                Section {
                    Picker("Quality", selection: $quality) {
                        ForEach(PlaybackQuality.allCases, id: \.rawValue) { choice in
                            Text(choice.title).tag(choice.rawValue)
                        }
                    }
                    .accessibilityIdentifier("qualityPicker")
                } header: {
                    Text("Playback")
                } footer: {
                    Text("Automatic plays the original on Wi-Fi and a smaller version on mobile data or in Low Data Mode.")
                }

                Section {
                    Button(action: {
                        player.pause()
                        tone.toggle()
                    }) {
                        Text(tone.isPlaying ? "Pause test tone" : "Play test tone")
                    }
                    .accessibilityIdentifier("playButton")
                } header: {
                    Text("Test tone")
                }

                Section {
                    Text(versionLine)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .accessibilityIdentifier("versionLine")
                    ShareLink("Share log", item: Log.shared.fileURL)
                } header: {
                    Text("About")
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
