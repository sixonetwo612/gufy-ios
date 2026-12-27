import SwiftUI

// More like this: the songs in the library that sound closest to one song (tempo, key, loudness, brightness).
struct SimilarView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var store = TraitsStore.shared
    @Environment(\.dismiss) private var dismiss

    let seed: Track
    // Called after a Play, so a page underneath (Now Playing > More) can close too.
    var onPlay: (() -> Void)? = nil
    @State private var results: [Track] = []
    @State private var playOrder: [Track] = []
    @State private var lines: [String: String] = [:]
    @State private var loaded = false
    @State private var unavailable = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(seed.title).font(Velvet.Font.semibold(17, relativeTo: .headline)).lineLimit(1)
                        Text(seed.shownArtist)
                            .font(Velvet.Font.medium(13, relativeTo: .subheadline))
                            .foregroundColor(Velvet.Color.muted)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 16)
                    if unavailable {
                        Text(SoundText.needsAnalysis)
                            .foregroundColor(Velvet.Color.muted)
                            .padding(.horizontal, 16)
                            .accessibilityIdentifier("similarUnavailable")
                    } else if !loaded {
                        Text("Looking for songs…")
                            .foregroundColor(Velvet.Color.muted)
                            .padding(.horizontal, 16)
                    } else {
                        HStack(spacing: 10) {
                            Button(action: playAll) {
                                Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(VelvetPillStyle(filled: true))
                            .accessibilityIdentifier("similarPlay")
                            Button(action: shuffle) {
                                Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(VelvetPillStyle(filled: false))
                            .accessibilityIdentifier("similarShuffle")
                        }
                        .padding(.horizontal, 16)
                        LazyVStack(spacing: 4) {
                            ForEach(results, id: \.key) { track in
                                Button(action: { playFrom(track) }) { row(track) }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("similarRow")
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.vertical, 8)
            }
            .navigationTitle("More like this")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
            }
        }
        .task(id: "\(seed.key)|\(store.known)") { await load() }
    }

    private func row(_ track: Track) -> some View {
        HStack(spacing: 12) {
            CoverView(thumb: track.thumb, title: track.album, pixels: 150, corner: 4)
                .frame(width: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).lineLimit(1)
                Text(track.shownArtist)
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.muted)
                    .lineLimit(1)
                if let line = lines[track.key], !line.isEmpty {
                    Text(line)
                        .font(Velvet.Font.medium(11, relativeTo: .caption2))
                        .foregroundColor(Velvet.Color.faint)
                        .lineLimit(1)
                }
            }
            Spacer()
        }
        .contentShape(Rectangle())
    }

    // Ranks the library off the main thread: closest songs, then the order they play in (smooth order after the seed).
    private func load() async {
        guard let seedTraits = store.traits(for: seed) else {
            unavailable = true
            return
        }
        let pool = await SoundPool.shared.data(for: model.index.tracks, store: store)
        let first = SetCandidate(id: seed.key, artist: seed.shownArtist, genre: seed.genre,
                                 seconds: Double(seed.durationMs ?? 0) / 1000, traits: seedTraits)
        let snapshot = store.snapshot
        let held = SuggestLessStore.shared.list
        let found: (ids: [String], order: [Int]) = await Task.detached(priority: .userInitiated) {
            let ids = SimilarSongs.moreLikeThis(seed: first, pool: pool.allowedCandidates(held), spread: pool.spread, limit: 50)
            let traits = ids.map { pool.tracks[$0].flatMap { snapshot.traits(for: $0) } }
            return (ids, MixOrder.smoothOrder(anchor: seedTraits, songs: traits))
        }.value
        guard !Task.isCancelled else { return }
        let ranked = pool.songs(found.ids)
        guard ranked.count == found.ids.count, found.order.count == ranked.count else {
            unavailable = ranked.isEmpty
            return
        }
        results = ranked
        playOrder = [seed] + found.order.map { ranked[$0] }
        var made: [String: String] = [:]
        for track in ranked { made[track.key] = SoundLine.text(snapshot.traits(for: track)) }
        lines = made
        unavailable = ranked.isEmpty
        loaded = true
    }

    private func playAll() {
        player.play(tracks: playOrder, from: 0, shuffle: false)
        finish()
    }

    private func shuffle() {
        player.playShuffled(tracks: [seed] + results)
        finish()
    }

    private func playFrom(_ track: Track) {
        guard let at = results.firstIndex(where: { $0.key == track.key }) else { return }
        player.play(tracks: results, from: at, shuffle: false)
        finish()
    }

    // After any Play: close this page, and whatever page it was opened from.
    private func finish() {
        dismiss()
        onPlay?()
    }
}
