import SwiftUI

struct ContentView: View {
    @StateObject private var player = TonePlayer()

    // Version text shown on screen, e.g. "v0.1.0 (build 12) abc1234".
    private var versionLine: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let commit = info?["GufyCommit"] as? String ?? "?"
        return "v\(version) (build \(build)) \(commit)"
    }

    var body: some View {
        VStack(spacing: 32) {
            Text("Gufy")
                .font(.largeTitle)
                .fontWeight(.bold)

            Button(action: { player.toggle() }) {
                Text(player.isPlaying ? "Pause" : "Play")
                    .font(.title)
                    .frame(maxWidth: .infinity, minHeight: 80)
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal, 40)
            .accessibilityIdentifier("playButton")

            Text(versionLine)
                .font(.footnote)
                .foregroundColor(.secondary)
                .accessibilityIdentifier("versionLine")

            ShareLink("Share log", item: Log.shared.fileURL)
        }
        .padding()
    }
}
