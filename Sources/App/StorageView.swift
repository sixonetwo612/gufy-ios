import SwiftUI

// Settings > Downloads > Storage (phase 12 batch 7). Rules: Core/StorageReport.swift.
// It measures when it opens and after a clear, never on a timer.
struct StorageView: View {
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var karaoke: KaraokeModel
    @EnvironmentObject private var stemMixer: StemMixerModel
    @StateObject private var model = StorageModel()

    // The kind waiting for a "Clear?" answer, or the whole set.
    @State private var askKind: StorageKind?
    @State private var askAll = false

    private func size(_ bytes: Int64) -> String { DownloadPlan.sizeText(bytes) }

    var body: some View {
        List {
            Section {
                HStack {
                    Text("Used by Gufy")
                    Spacer()
                    Text(model.measured ? size(model.totalBytes) : "…").foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("storageUsed")
                HStack {
                    Text("Free on this phone")
                    Spacer()
                    Text(model.freeBytes.map(size) ?? "Unknown").foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("storageFree")
            }

            Section {
                ForEach(model.items) { item in
                    row(item)
                }
                Button("Clear all caches", role: .destructive) { askAll = true }
                    .disabled(model.clearing != nil)
                    .accessibilityIdentifier("storageClearAll")
            } footer: {
                Text("Clearing a cache never removes downloads, your history or your settings. Cleared files are fetched again when needed.")
                    .footerText()
            }
        }
        .navigationTitle("Storage")
        .task {
            model.attach(player: player, karaoke: karaoke, stemMixer: stemMixer)
            await model.refresh()
        }
        .confirmationDialog(askKind.map { "Clear \($0.title)?" } ?? "", isPresented: Binding(
            get: { askKind != nil }, set: { if !$0 { askKind = nil } }), titleVisibility: .visible) {
            Button("Clear", role: .destructive) {
                if let kind = askKind { Task { await model.clear(kind) } }
                askKind = nil
            }
            .accessibilityIdentifier("storageClearConfirm")
            Button("Cancel", role: .cancel) { askKind = nil }
        }
        .confirmationDialog("Clear all caches?", isPresented: $askAll, titleVisibility: .visible) {
            Button("Clear all caches", role: .destructive) { Task { await model.clearAll() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Downloads stay.")
        }
    }

    @ViewBuilder
    private func row(_ item: StorageItem) -> some View {
        if item.kind == .downloads {
            NavigationLink(destination: DownloadsView()) {
                HStack {
                    Text(item.kind.title)
                    Spacer()
                    Text(model.measured ? size(item.bytes) : "…").foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("storageRow-\(item.kind.rawValue)")
        } else {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.kind.title)
                    if let note = model.notes[item.kind] {
                        Text(note).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(model.measured ? size(item.bytes) : "…").foregroundStyle(.secondary)
                Button("Clear") { askKind = item.kind }
                    .buttonStyle(.borderless)
                    .disabled(model.clearing != nil)
                    .accessibilityIdentifier("storageClear-\(item.kind.rawValue)")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("storageRow-\(item.kind.rawValue)")
        }
    }
}
