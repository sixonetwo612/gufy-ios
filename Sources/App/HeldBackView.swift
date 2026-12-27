import SwiftUI

// Settings > Held back: the songs the listener asked to hear less of, or never to have suggested.
struct HeldBackView: View {
    @ObservedObject private var store = SuggestLessStore.shared

    var body: some View {
        List {
            if store.list.entries.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nothing held back")
                    Text("Press and hold a song, then choose Suggest less or Never suggest.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("heldBackEmpty")
            } else {
                Section {
                    // Newest first.
                    ForEach(store.list.entries.reversed()) { entry in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title).lineLimit(2)
                                Text("\(entry.artist) · \(entry.level.title)")
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            Button("Suggest again") { store.remove(entry) }
                                .buttonStyle(.borderless)
                                .accessibilityIdentifier("heldBackRemove")
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("heldBackRow")
                    }
                } footer: {
                    Text("These are left out of Autoplay, radio, mixes and Home. A song you play yourself still plays. Suggest less lets a song through one day in three.")
                        .footerText()
                }
            }
        }
        .navigationTitle("Held back")
        .navigationBarTitleDisplayMode(.inline)
        .undoBanner()
    }
}
