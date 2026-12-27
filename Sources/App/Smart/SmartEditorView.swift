import SwiftUI

// Makes or changes a smart playlist. The bar at the bottom counts the songs that fit while you edit.
struct SmartEditorView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var listening: ListeningModel
    @EnvironmentObject private var downloads: DownloadsModel
    @Environment(\.dismiss) private var dismiss

    private struct DraftRule: Identifiable {
        let id = UUID()
        var rule: SmartRule
    }

    private let playlistID: UUID
    private let isNew: Bool
    @State private var name: String
    @State private var match: SmartPlaylist.Match
    @State private var rules: [DraftRule]
    @State private var order: SmartPlaylist.Order
    @State private var limited: Bool
    @State private var limit: String
    @State private var count: Int?
    // "Describe it" (new playlists only).
    @State private var sentence = ""
    @State private var sentenceNote: String?
    @State private var filledName: String?
    @FocusState private var describing: Bool

    init(playlist: SmartPlaylist? = nil) {
        isNew = playlist == nil
        playlistID = playlist?.id ?? UUID()
        _name = State(initialValue: playlist?.name ?? "")
        _match = State(initialValue: playlist?.match ?? .all)
        _rules = State(initialValue: (playlist?.rules ?? []).map { DraftRule(rule: $0) })
        _order = State(initialValue: playlist?.order ?? .library)
        _limited = State(initialValue: playlist?.limit != nil)
        _limit = State(initialValue: String(playlist?.limit ?? 50))
    }

    private var draft: SmartPlaylist {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let most = min(max(Int(limit) ?? SmartPlaylist.maxLimit, 1), SmartPlaylist.maxLimit)
        return SmartPlaylist(id: playlistID, name: trimmed.isEmpty ? "Smart playlist" : trimmed, match: match,
                             rules: rules.map { $0.rule }, order: order, limit: limited ? most : nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                if isNew { describeSection }

                Section("Name") {
                    TextField("Name", text: $name)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("smartName")
                }
                .listRowBackground(Velvet.Color.card)

                Section("Songs must fit") {
                    Picker("Songs must fit", selection: $match) {
                        Text("Every rule").tag(SmartPlaylist.Match.all)
                        Text("Any rule").tag(SmartPlaylist.Match.any)
                    }
                    .pickerStyle(.segmented)
                }
                .listRowBackground(Velvet.Color.card)

                Section("Rules") {
                    ForEach($rules) { $item in
                        SmartRuleRow(rule: $item.rule) { rules.removeAll { $0.id == item.id } }
                    }
                    Menu {
                        ForEach(SmartRuleKind.allCases) { kind in
                            Button(kind.title) { rules.append(DraftRule(rule: kind.start)) }
                        }
                    } label: {
                        Label("Add rule", systemImage: "plus")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityIdentifier("smartAddRule")
                }
                .listRowBackground(Velvet.Color.card)

                Section("Order and size") {
                    Picker("Order", selection: $order) {
                        ForEach(SmartPlaylist.Order.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .frame(minHeight: 44)
                    Toggle("Limit the number of songs", isOn: $limited)
                        .frame(minHeight: 44)
                    if limited {
                        HStack {
                            Text("At most (1 to \(SmartPlaylist.maxLimit))")
                            Spacer()
                            TextField("50", text: $limit)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 80)
                                .frame(minHeight: 44)
                        }
                    }
                }
                .listRowBackground(Velvet.Color.card)
            }
            .scrollContentBackground(.hidden)
            .velvetBackground(nil)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) { countBar }
            .navigationTitle(isNew ? "New smart playlist" : "Edit rules")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        SmartPlaylistStore.shared.change { $0.save(draft) }
                        dismiss()
                    }
                    .accessibilityIdentifier("smartSave")
                }
            }
            // Waits for typing to pause; a newer edit cancels this run and its answer is dropped.
            .task(id: SmartStamp(draft, index: model.index, listening: listening, downloads: downloads)) {
                try? await Task.sleep(for: .milliseconds(300))
                if Task.isCancelled { return }
                let found = await SmartSongs.find(draft, tracks: model.index.tracks,
                                                  listening: listening, downloads: downloads)
                if !Task.isCancelled { count = found.count }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var describeSection: some View {
        Section {
            TextField("Chill 90s hip hop, under 100 bpm", text: $sentence)
                .focused($describing)
                .submitLabel(.done)
                .onSubmit(fillIn)
                .frame(minHeight: 44)
                .accessibilityIdentifier("smart.describe")
            Button(action: fillIn) {
                Text("Fill in the rules")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .disabled(sentence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("smart.describe.fill")
        } header: {
            Text("Describe it")
        } footer: {
            if let note = sentenceNote {
                Text(note).footerText().accessibilityIdentifier("smart.describe.note")
            }
        }
        .listRowBackground(Velvet.Color.card)
    }

    // Reads the sentence away from the main thread, then fills in the editor.
    private func fillIn() {
        let text = sentence
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }
        describing = false
        let tracks = model.index.tracks
        let year = Calendar.current.component(.year, from: Date())
        Task {
            let read = await Task.detached(priority: .userInitiated) { () -> PlaylistSentence.Understood in
                var artists: Set<String> = []
                var genres: Set<String> = []
                for track in tracks {
                    artists.insert(track.artist)
                    artists.insert(track.trackArtist)
                    genres.insert(track.genre)
                }
                let known = PlaylistSentence.Known(artists: artists.sorted(), genres: genres.sorted(), year: year)
                return PlaylistSentence.read(text, known: known)
            }.value
            apply(read)
        }
    }

    private func apply(_ read: PlaylistSentence.Understood) {
        if read.rules.isEmpty && read.limit == nil {
            sentenceNote = "Nothing in that could be made into a rule. Try a genre, an artist, a decade or a mood."
            return
        }
        sentenceNote = read.unknown.isEmpty ? nil
            : "Not understood: " + read.unknown.prefix(12).map { "\"\($0)\"" }.joined(separator: ", ")
        if name.isEmpty || name == filledName {
            name = read.name
            filledName = read.name
        }
        if !read.rules.isEmpty {
            match = read.match
            rules = read.rules.map { DraftRule(rule: $0) }
        }
        order = read.order
        limited = read.limit != nil
        if let most = read.limit { limit = String(most) }
    }

    private var countBar: some View {
        let text: String
        if rules.isEmpty {
            text = "Add a rule to find songs"
        } else if let count = count {
            text = count == 1 ? "1 song fits" : "\(count) songs fit"
        } else {
            text = "Counting…"
        }
        return Text(text)
            .font(Velvet.Font.serif(24, relativeTo: .title2))
            .monospacedDigit()
            .foregroundColor(Velvet.Color.text)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Velvet.Color.bar)
            .overlay(alignment: .top) { Velvet.Color.rule.frame(height: 1) }
            .accessibilityIdentifier("smartCount")
    }
}
