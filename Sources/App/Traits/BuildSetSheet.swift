import SwiftUI

// Build a set: pick a starting song, a length and a shape; the songs are chosen from the whole library
// (only songs the Gufy server has analysed) and can be played or saved as a playlist.
struct BuildSetSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var store = TraitsStore.shared
    @Environment(\.dismiss) private var dismiss

    let startSeed: Track?
    @State private var seed: Track?
    @State private var minutes = 60
    @State private var shape = SetShape.steady
    @State private var songs: [Track] = []
    @State private var totalSeconds = 0.0
    @State private var unavailable = false
    @State private var working = false
    @State private var picking = false
    @State private var saving = false

    private static let lengths = [30, 60, 90, 120]

    // Changes whenever the set has to be worked out again.
    private var planKey: String {
        "\(seed?.key ?? "-")|\(minutes)|\(shape.rawValue)|\(store.known)"
    }

    private var summary: String {
        let minutesLong = Int((totalSeconds / 60).rounded())
        return "\(songs.count) \(songs.count == 1 ? "song" : "songs") · \(minutesLong) min"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Starting song") {
                    Button(action: { picking = true }) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(seed?.title ?? "No song").lineLimit(1)
                                    .accessibilityIdentifier("setSeedTitle")
                                Text(seed?.shownArtist ?? "")
                                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                                    .foregroundColor(Velvet.Color.muted)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text("Change").foregroundColor(Velvet.Color.muted)
                        }
                    }
                    .accessibilityIdentifier("setSeed")
                }
                Section("Length") {
                    Picker("Length", selection: $minutes) {
                        ForEach(Self.lengths, id: \.self) { Text("\($0) min").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("setLength")
                }
                Section("Shape") {
                    Picker("Shape", selection: $shape) {
                        ForEach(SetShape.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("setShape")
                }
                Section {
                    if unavailable {
                        Text(SoundText.needsAnalysis)
                            .foregroundColor(Velvet.Color.muted)
                            .accessibilityIdentifier("setUnavailable")
                    } else {
                        Text(working && songs.isEmpty ? "Choosing songs…" : summary)
                            .accessibilityIdentifier("setSummary")
                    }
                    Button(action: play) {
                        Label("Play", systemImage: "play.fill")
                    }
                    .disabled(songs.isEmpty)
                    .accessibilityIdentifier("setPlay")
                    Button(action: { saving = true }) {
                        Label("Save as playlist", systemImage: "text.badge.plus")
                    }
                    .disabled(songs.isEmpty)
                    .accessibilityIdentifier("setSave")
                }
            }
            .navigationTitle("Build a set")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
            }
            .sheet(isPresented: $picking) {
                SongPickerSheet { seed = $0 }
            }
            .sheet(isPresented: $saving) {
                SaveQueueSheet(tracks: songs)
            }
        }
        .onAppear {
            if seed == nil { seed = startSeed ?? player.currentTrack ?? model.index.tracks.first }
        }
        .task(id: planKey) { await plan() }
    }

    // Works the set out off the main thread.
    private func plan() async {
        guard let seed = seed else { return }
        working = true
        defer { working = false }
        guard let traits = store.traits(for: seed) else {
            songs = []
            unavailable = true
            return
        }
        let pool = await SoundPool.shared.data(for: model.index.tracks, store: store)
        let first = SetCandidate(id: seed.key, artist: seed.shownArtist, genre: seed.genre,
                                 seconds: Double(seed.durationMs ?? 0) / 1000, traits: traits)
        let length = Double(minutes)
        let chosenShape = shape
        let held = SuggestLessStore.shared.list
        let ids = await Task.detached(priority: .userInitiated) {
            MixOrder.buildSet(seed: first, pool: pool.allowedCandidates(held), minutes: length, shape: chosenShape)
        }.value
        guard !Task.isCancelled else { return }
        let found = pool.songs(ids)
        songs = found
        totalSeconds = found.reduce(0) { $0 + ((($1.durationMs ?? 0) > 0) ? Double($1.durationMs ?? 0) / 1000 : 210) }
        unavailable = pool.candidates.count < 2
    }

    // Plays the set as a new queue (the old queue goes into Earlier queues first).
    private func play() {
        guard !songs.isEmpty else { return }
        player.play(tracks: songs, from: 0, shuffle: false)
        dismiss()
    }
}

// A small song chooser for the set's starting song: the library, with a search box.
private struct SongPickerSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let pick: (Track) -> Void
    @State private var query = ""
    @State private var shown: [Track] = []

    var body: some View {
        NavigationStack {
            List(shown, id: \.key) { track in
                Button(action: { pick(track); dismiss() }) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title).lineLimit(1)
                        Text(track.shownArtist)
                            .font(Velvet.Font.medium(12, relativeTo: .caption))
                            .foregroundColor(Velvet.Color.muted)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .searchable(text: $query)
            .navigationTitle("Starting song")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
            }
        }
        .task(id: query) {
            let all = model.index.tracks
            let text = query.trimmingCharacters(in: .whitespaces).lowercased()
            shown = await Task.detached(priority: .userInitiated) {
                let found = text.isEmpty ? all : all.filter {
                    $0.title.lowercased().contains(text) || $0.shownArtist.lowercased().contains(text)
                }
                return Array(found.prefix(100))
            }.value
        }
    }
}
