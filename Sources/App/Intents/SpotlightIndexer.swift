import Foundation
import CoreSpotlight
import AppIntents

// Puts the library's albums, artists and playlists into Spotlight, so they can be found
// from the iPhone's search. Built to cost almost nothing:
// - it only does work when the library really changed (a small fingerprint is compared),
// - never in Low Power Mode (it tries again at the next launch or refresh),
// - all the work runs off the main thread at low priority,
// - one job at a time; a newer library that arrives meanwhile is handled right after.
@MainActor
final class SpotlightIndexer {
    static let shared = SpotlightIndexer()

    // Change this number to force a re-index (for example when entity fields change).
    private nonisolated static let indexVersion = 1
    private nonisolated static let signatureKey = "spotlightSignature"
    private nonisolated static let batchSize = 500

    private var running = false
    private var latest: LibraryIndex?

    // Called whenever the library was replaced. Returns at once.
    func libraryChanged(_ index: LibraryIndex) {
        if index.albums.isEmpty && index.artists.isEmpty && index.playlists.isEmpty { return }
        latest = index
        if running { return }
        running = true
        Task { await drain() }
    }

    // Sign-out: remove everything from Spotlight and forget the fingerprint.
    func clear() {
        latest = nil
        Task.detached(priority: .utility) {
            let index = CSSearchableIndex.default()
            try? await index.deleteAppEntities(ofType: AlbumEntity.self)
            try? await index.deleteAppEntities(ofType: ArtistEntity.self)
            try? await index.deleteAppEntities(ofType: PlaylistEntity.self)
            UserDefaults.standard.removeObject(forKey: SpotlightIndexer.signatureKey)
            Log.shared.write("spotlight: cleared")
        }
    }

    private func drain() async {
        while let next = latest {
            latest = nil
            await Task.detached(priority: .utility) {
                await SpotlightIndexer.sync(next)
            }.value
        }
        running = false
    }

    // MARK: the work (never on the main thread)

    private nonisolated static func sync(_ library: LibraryIndex) async {
        let signature = signature(of: library)
        if UserDefaults.standard.string(forKey: signatureKey) == signature {
            Log.shared.write("spotlight: up to date")
            return
        }
        if ProcessInfo.processInfo.isLowPowerModeEnabled {
            Log.shared.write("spotlight: waiting (Low Power Mode)")
            return
        }
        let index = CSSearchableIndex.default()
        do {
            try await index.deleteAppEntities(ofType: AlbumEntity.self)
            try await index.deleteAppEntities(ofType: ArtistEntity.self)
            try await index.deleteAppEntities(ofType: PlaylistEntity.self)

            let albums = library.albums.map { AlbumEntity($0) }
            for start in stride(from: 0, to: albums.count, by: batchSize) {
                try await index.indexAppEntities(Array(albums[start..<min(start + batchSize, albums.count)]))
            }
            let artists = library.artists.map { ArtistEntity($0) }
            for start in stride(from: 0, to: artists.count, by: batchSize) {
                try await index.indexAppEntities(Array(artists[start..<min(start + batchSize, artists.count)]))
            }
            let playlists = library.playlists.map { PlaylistEntity($0) }
            for start in stride(from: 0, to: playlists.count, by: batchSize) {
                try await index.indexAppEntities(Array(playlists[start..<min(start + batchSize, playlists.count)]))
            }
            UserDefaults.standard.set(signature, forKey: signatureKey)
            Log.shared.write("spotlight: indexed albums=\(albums.count) artists=\(artists.count) playlists=\(playlists.count)")
        } catch {
            // Only the error's domain and number are logged: short, no addresses or tokens.
            let info = error as NSError
            Log.shared.write("spotlight: failed reason=\(String(info.domain.suffix(30)))/\(info.code)")
        }
    }

    // A fingerprint of what would be indexed: album ids, artist names, playlist keys and titles.
    // (FNV-1a, because Swift's own hashing changes from launch to launch.)
    private nonisolated static func signature(of library: LibraryIndex) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        func add(_ text: String) {
            for byte in text.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x100000001b3
            }
            hash ^= 0xff
            hash = hash &* 0x100000001b3
        }
        add("v\(indexVersion)")
        for album in library.albums { add(album.id) }
        add("|")
        for artist in library.artists { add(artist.name) }
        add("|")
        for playlist in library.playlists { add(playlist.key); add(playlist.title) }
        return "\(indexVersion)-\(library.albums.count)-\(library.artists.count)-\(library.playlists.count)-\(String(hash, radix: 16))"
    }
}
