import SwiftUI
import UIKit

// Batch 9e (Sing and record): the sheet from Now Playing > More. Record your voice over the
// playing song, keep the takes, listen back and share them mixed with the song.
struct SingRecordSheet: View {
    @EnvironmentObject private var player: PlayerModel
    @StateObject private var model = SingRecordModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let currentKey = player.currentTrack?.key
        let here = model.takes.items.filter { $0.trackKey == currentKey }
        let others = model.takes.items.filter { $0.trackKey != currentKey }
        VStack(spacing: 0) {
            recorder
            List {
                if !here.isEmpty {
                    Section("This song") { ForEach(here) { row($0) } }
                }
                if !others.isEmpty {
                    Section("Other songs") { ForEach(others) { row($0) } }
                }
                if model.takes.items.isEmpty {
                    Text("No takes yet. Press Record and sing along.")
                        .foregroundStyle(.secondary)
                }
            }
            .listStyle(.insetGrouped)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("singRecordSheet")
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.stop() }      // never record in the background
        }
        .onChange(of: currentKey) { _, _ in model.stop() }   // the song changed
        .onDisappear { model.close() }
        .sheet(item: $model.shareFile) { file in
            ShareFileSheet(url: file.url)
        }
    }

    // The top part: advice, button, time and meter.
    private var recorder: some View {
        VStack(spacing: 12) {
            Text("Sing and record").font(.headline).padding(.top, 20)
            Text("Use headphones so the song is not recorded twice")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                model.toggle(player: player)
            } label: {
                Label(model.isRecording ? "Stop" : "Record", systemImage: model.isRecording ? "stop.fill" : "mic.fill")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: 220)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(model.isRecording ? .red : .accentColor)
            .accessibilityLabel(model.isRecording ? "Stop" : "Record")
            .accessibilityIdentifier("recordButton")
            if model.isRecording {
                Text(SingRecordSheet.clock(model.seconds))
                    .font(.title2.monospacedDigit())
                    .accessibilityIdentifier("recordTime")
                meter
            }
            if let message = model.message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("singRecordMessage")
            }
            if model.micDenied {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .accessibilityIdentifier("openSettingsButton")
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    // The level bar.
    private var meter: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.25))
                Capsule().fill(Color.green).frame(width: max(6, proxy.size.width * CGFloat(model.level)))
            }
        }
        .frame(height: 10)
        .padding(.horizontal, 30)
        .accessibilityHidden(true)
    }

    private func row(_ take: Take) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(take.title).font(.body).lineLimit(1)
                Text("\(take.artist) · \(Date(timeIntervalSince1970: take.created).formatted(date: .abbreviated, time: .shortened)) · \(SingRecordSheet.clock(take.length))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if model.workingId == take.id {
                ProgressView()
            }
            Button {
                model.listen(take, player: player)
            } label: {
                Image(systemName: model.listeningId == take.id ? "stop.circle" : "play.circle")
                    .font(.title2)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(model.listeningId == take.id ? "Stop listening" : "Listen back")
            .accessibilityIdentifier("takeListen")
            Button {
                model.share(take, player: player)
            } label: {
                Image(systemName: "square.and.arrow.up").font(.title3)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Share")
            .accessibilityIdentifier("takeShare")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("takeRow")
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                model.delete(take)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    // 1:07
    static func clock(_ seconds: Double) -> String {
        let whole = Int(max(0, seconds).rounded())
        return "\(whole / 60):" + String(format: "%02d", whole % 60)
    }
}

// The iOS share sheet for one file.
private struct ShareFileSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
