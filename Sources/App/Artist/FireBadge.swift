import SwiftUI
import Combine
import UIKit

// Batch 9a (B4): a small flame on a song row when the song is in the server's hot list (FireMatch).
// Shows nothing when Batch9Keys.fireBadge is off or the song is not hot.
struct FireBadge: View {
    let track: Track
    @AppStorage(Batch9Keys.fireBadge) private var on = Batch9Keys.fireBadgeDefault
    @ObservedObject private var store = FireStore.shared

    var body: some View {
        if on {
            // A row on screen is a reason to look whether the list is due (cheap: it mostly says no).
            let _ = store.rowShown()
            // One dictionary lookup per row.
            if let hot = store.matched[track.key] {
                Image(systemName: "flame.fill")
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(.orange)
                    .accessibilityLabel("Hot: number \(hot.rank) on the server")
                    .accessibilityIdentifier("fireBadge")
            }
        }
    }
}

// The server's hot list and which library songs it names. One for the whole app.
@MainActor
final class FireStore: ObservableObject {
    static let shared = FireStore()

    // Track key -> its hot song. Rebuilt off the main thread when the list or the library changes.
    @Published private(set) var matched: [String: HotSong] = [:]

    private var hot: [HotSong] = []
    private var library: [Track] = []
    private var fetchedAt: Double?
    private var loading = false
    private var started = false
    private var generation = 0
    private var libraryWatch: AnyCancellable?

    // Starts watching (once): the library, and the app coming back to the front. No timers.
    private func start() {
        guard !started, let app = AppServices.app else { return }
        started = true
        library = app.index.tracks
        // The library changed (a refresh from Plex): match the hot list against the new songs.
        libraryWatch = app.$index.dropFirst().sink { [weak self] index in
            self?.library = index.tracks
            self?.rebuild()
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.readIfDue() }
        }
    }

    // A song row came on screen.
    func rowShown() {
        start()
        readIfDue()
    }

    private var enabled: Bool {
        UserDefaults.standard.object(forKey: Batch9Keys.fireBadge) as? Bool ?? Batch9Keys.fireBadgeDefault
    }

    // Reads the list from the server when it is due (see FireMatch.isDue).
    func readIfDue() {
        guard started, enabled, let app = AppServices.app else { return }
        let now = Date().timeIntervalSince1970
        guard FireMatch.isDue(fetchedAt: fetchedAt, now: now, loading: loading) else { return }
        if app.isFake {
            // The demo: a made-up list, no network.
            hot = ArtistExtrasFake.hot
            fetchedAt = now
            rebuild()
            return
        }
        guard let account = AppServices.account, account.username != nil else { return }
        // Not on Low Data Mode.
        if app.network.state.isConstrained { return }
        loading = true
        let client = account.client
        Task { [weak self] in
            let list = try? await client.hotSongs(days: 30)
            guard let self else { return }
            self.loading = false
            let done = Date().timeIntervalSince1970
            if let list {
                self.hot = list
                self.fetchedAt = done
                self.rebuild()
            } else {
                // Failed: try again in a minute, not on every row.
                self.fetchedAt = done - FireMatch.freshSeconds + 60
            }
        }
    }

    // Works out which library songs are hot, off the main thread. A newer rebuild wins over an older one.
    private func rebuild() {
        generation += 1
        let mine = generation
        let list = hot
        let songs = library
        Task.detached(priority: .utility) { [weak self] in
            let found = FireMatch.matches(list, library: songs)
            await MainActor.run {
                guard let self, self.generation == mine, self.matched != found else { return }
                self.matched = found
            }
        }
    }
}
