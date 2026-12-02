import Foundation
import SwiftUI

// Runs downloads for the app (Phase 10). One background URLSession ("gufy.downloads"), so downloads go on while the
// app is closed. Each task's taskDescription is the trackKey. Fetches one song at a time, in DownloadStore.missing()
// order, using DownloadQuality.saved().variant and PlaybackSource.make. Reuses a SongCache file when one exists for
// the same track and variant. In fake mode (-FakePlex) it "downloads" by copying FakeTone files, ignoring the network.
// Also saves each group's cover (about 600 px, through the same Plex photo transcoder CoverView uses).
// Logs only counts, bytes and error codes.
@MainActor
final class DownloadsModel: ObservableObject {
    nonisolated static let backgroundIdentifier = "gufy.downloads"

    // Bumped whenever groups, songs or progress change, so views redraw.
    @Published private(set) var revision = 0
    // Why downloading waits (DownloadPlan.pause), or nil.
    @Published private(set) var pause: DownloadPause?
    // Settings → Downloads → "Offline mode" (DownloadSettings.offlineKey).
    @Published private(set) var offline = false
    // True while the phone has no network.
    @Published private(set) var noNetwork = false

    let store: DownloadStore

    init(app: AppModel, store: DownloadStore = .shared) {
        self.store = store
        // TODO(dl-engine)
    }

    // Only downloaded or cached songs can play right now.
    var playsOnlyLocal: Bool { offline || noNetwork }

    var groups: [DownloadGroup] { store.groups }

    // Nil when this album/playlist was never asked for.
    func state(kind: DownloadKind, key: String) -> DownloadProgress? {
        return nil  // TODO(dl-engine)
    }

    // A downloaded file exists for this track.
    func isDownloaded(trackKey: String) -> Bool {
        return false  // TODO(dl-engine)
    }

    // The track can play now: always when !playsOnlyLocal; otherwise only if downloaded or in SongCache.
    func canPlay(_ track: Track) -> Bool {
        return true  // TODO(dl-engine)
    }

    // True while a song is being fetched.
    var isDownloading: Bool { false }  // TODO(dl-engine)

    func downloadAlbum(_ album: Album) {
        // TODO(dl-engine)
    }

    func downloadPlaylist(_ playlist: Playlist) {
        // TODO(dl-engine)
    }

    // Stops and removes one album or playlist (and its files no other group needs).
    func remove(kind: DownloadKind, key: String) {
        // TODO(dl-engine)
    }

    func removeAll() {
        // TODO(dl-engine)
    }

    var totalBytes: Int64 { store.totalBytes }

    // Call after Settings changes quality, mobile data or offline mode (re-reads UserDefaults, pauses or resumes).
    func settingsChanged() {
        // TODO(dl-engine)
    }

    // From GufyApp's .backgroundTask(.urlSession(DownloadsModel.backgroundIdentifier)): reconnects the session and
    // returns once the system has delivered the finished downloads.
    func handleBackgroundEvents() async {
        // TODO(dl-engine)
    }
}
