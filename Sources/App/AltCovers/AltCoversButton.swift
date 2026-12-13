import PhotosUI
import SwiftUI

// Batch 9a (B5): the album page button that opens the alternate covers sheet (add from Photos, up to
// AltCoverMath.maxPictures, remove, reorder).
struct AltCoversButton: View {
    let album: Album

    @State private var showing = false

    var body: some View {
        Button(action: { showing = true }) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Velvet.Color.text)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Velvet.Color.cardRaised))
        }
        .accessibilityLabel("Alternate covers")
        .accessibilityIdentifier("altCoversButton")
        .sheet(isPresented: $showing) {
            AltCoversSheet(album: album)
        }
    }
}

// The sheet: the album's pictures in a grid, add from Photos, remove and move through each picture's menu.
private struct AltCoversSheet: View {
    let album: Album

    @ObservedObject private var store = AltCoverStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var picked: [PhotosPickerItem] = []
    @State private var message: String?

    private var names: [String] { store.names(for: album.id) }
    private var room: Int { AltCoverMath.roomLeft(count: names.count) }

    var body: some View {
        NavigationStack {
            ScrollView {
                if names.isEmpty {
                    Text("No extra pictures yet. Add some from your photos and they will take turns with this album's own cover.")
                        .foregroundColor(Velvet.Color.muted)
                        .multilineTextAlignment(.center)
                        .padding(30)
                        .accessibilityIdentifier("altCoversEmpty")
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 12) {
                        ForEach(Array(names.enumerated()), id: \.element) { place, name in
                            AltCoverThumb(url: store.url(for: name))
                                .accessibilityIdentifier("altCoverThumb")
                                .contextMenu {
                                    if place > 0 {
                                        Button("Move earlier", systemImage: "arrow.left") {
                                            store.move(name, in: album.id, to: place - 1)
                                        }
                                    }
                                    if place < names.count - 1 {
                                        Button("Move later", systemImage: "arrow.right") {
                                            store.move(name, in: album.id, to: place + 1)
                                        }
                                    }
                                    Button("Remove", systemImage: "trash", role: .destructive) {
                                        store.remove(name, from: album.id)
                                    }
                                }
                        }
                    }
                    .padding(16)
                    Text("Touch and hold a picture to move or remove it.")
                        .font(.footnote)
                        .foregroundColor(Velvet.Color.muted)
                }
                // Your art: the era picture and alternate covers from the server. Read-only.
                WithArtEntry(album: album.title, artist: album.artist) { entry in
                    let items = ArtCoverItem.items(for: entry)
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("From your art")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(Velvet.Color.muted)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 12) {
                                ForEach(items) { item in
                                    ArtCoverThumb(item: item)
                                }
                            }
                        }
                        .padding(16)
                    }
                }
                if let message = message {
                    Text(message).font(.footnote).foregroundColor(Velvet.Color.muted).padding(.top, 8)
                }
            }
            .navigationTitle("Alternate covers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("altCoversDone")
                }
                ToolbarItem(placement: .primaryAction) {
                    if room > 0 {
                        PhotosPicker(selection: $picked, maxSelectionCount: room, matching: .images) {
                            Label("Add", systemImage: "plus")
                        }
                        .accessibilityIdentifier("altCoversAdd")
                    }
                }
            }
            .onChange(of: picked) { _, items in
                guard !items.isEmpty else { return }
                picked = []
                Task { await add(items) }
            }
        }
    }

    // Loads each chosen picture's bytes and hands them to the store (which works off the main thread).
    private func add(_ items: [PhotosPickerItem]) async {
        var failed = 0
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self), await store.add(data: data, to: album.id) {
                continue
            }
            failed += 1
        }
        message = failed > 0 ? "\(failed) picture(s) could not be added." : nil
    }
}

// One square thumbnail, shrunk with ImageIO off the main thread.
private struct AltCoverThumb: View {
    let url: URL
    @State private var picture: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let picture = picture {
                    Image(uiImage: picture).resizable().scaledToFill()
                } else {
                    Velvet.Color.card
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Extra cover")
            .task(id: url) {
                let file = url
                picture = await Task.detached(priority: .utility) { AltCoverStore.loadImage(at: file, maxPixel: 300) }.value
            }
    }
}

// One picture from the owner's art for the alternate covers sheet: the era image or an alternate cover.
struct ArtCoverItem: Identifiable, Equatable {
    let asset: ArtAsset
    let isEra: Bool
    var id: String { (isEra ? "era-" : "alt-") + asset.sha256 }

    /// The era image first, then the alternate covers. Empty when there is no art.
    static func items(for entry: ArtAlbum?) -> [ArtCoverItem] {
        guard let entry = entry else { return [] }
        var out: [ArtCoverItem] = []
        if let era = entry.era?.image { out.append(ArtCoverItem(asset: era, isEra: true)) }
        for alt in entry.altCovers { out.append(ArtCoverItem(asset: alt, isEra: false)) }
        return out
    }
}

// A square thumbnail of one art picture with a small badge (it cannot be removed or moved).
private struct ArtCoverThumb: View {
    let item: ArtCoverItem

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                ArtAssetView(asset: item.asset, source: ArtStore.shared, contentMode: .fill) { Velvet.Color.card }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Text(item.isEra ? "ERA" : "ART")
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Capsule().fill(Color.black.opacity(0.65)))
                    .foregroundColor(.white)
                    .padding(5)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.isEra ? "Era picture from your art" : "Alternate cover from your art")
            .accessibilityIdentifier("artCoverThumb")
    }
}
