import SwiftUI

// The Download button on an album or playlist page.
// Nothing downloaded: an arrow. Downloading: a small ring that fills. Done: a filled check.
// Tapping starts the download; tapping again asks before stopping or removing it.
struct DownloadButton: View {
    @EnvironmentObject private var downloads: DownloadsModel
    let kind: DownloadKind
    let key: String
    let start: () -> Void

    @State private var asking = false

    private var progress: DownloadProgress? {
        // Reading revision makes this redraw when a song finishes.
        _ = downloads.revision
        return downloads.state(kind: kind, key: key)
    }

    var body: some View {
        let state = progress
        let isDone = state?.isComplete ?? false
        let isRunning = state != nil && !isDone
        return Button(action: {
            if state == nil {
                start()
            } else {
                asking = true
            }
        }) {
            icon(state: state, isDone: isDone)
                .frame(width: 22, height: 22)
        }
        .buttonStyle(VelvetPillStyle(filled: false))
        .accessibilityLabel(isDone ? "Downloaded" : (isRunning ? "Downloading" : "Download"))
        .accessibilityIdentifier("downloadButton")
        .accessibilityValue(isDone ? "done" : (isRunning ? "downloading" : "none"))
        .confirmationDialog(isDone ? "Remove download?" : "Stop downloading?",
                            isPresented: $asking, titleVisibility: .visible) {
            Button(isDone ? "Remove download" : "Stop downloading", role: .destructive) {
                downloads.remove(kind: kind, key: key)
            }
            .accessibilityIdentifier(isDone ? "downloadRemove" : "downloadStop")
            Button("Keep", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func icon(state: DownloadProgress?, isDone: Bool) -> some View {
        if let state = state, !isDone {
            // A ring: the share of songs already on the phone.
            let share = state.total > 0 ? Double(state.done) / Double(state.total) : 0
            ZStack {
                Circle().stroke(Color.white.opacity(0.25), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: max(0.04, share))
                    .stroke(Velvet.Color.text, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 18, height: 18)
        } else if isDone {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 20, weight: .semibold))
        } else {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 20, weight: .semibold))
        }
    }
}
