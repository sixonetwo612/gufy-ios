import Foundation

// Saves the library off the main thread.
//
// Rules that must always hold (LibrarySaverTests):
// - The newest `save` wins: an older library never replaces a newer one on disk. All writing happens on one queue, in
//   order, and a save that has been overtaken is skipped.
// - After `clear` returns there is no library on disk, and no save asked for before it can put one back.
// - `save` never waits for the disk (the main thread calls it).
final class LibrarySaver: @unchecked Sendable {
    private let cache: LibraryCache
    private let queue = DispatchQueue(label: "xyz.gufy.library-save", qos: .utility)
    private let counter = NSLock()   // guards `newest`; only ever held for a moment
    private var newest = 0
    private let disk = NSLock()      // held while the file is written or removed

    init(cache: LibraryCache) { self.cache = cache }

    func save(_ library: MusicLibrary) {
        let turn = takeTurn()
        queue.async { [self] in
            guard isNewest(turn), let data = try? LibraryCache.encoded(library) else { return }
            disk.lock()
            defer { disk.unlock() }
            // Asked again under the lock: `clear` may have run while this was encoding.
            if isNewest(turn) { try? cache.writeLibrary(data) }
        }
    }

    // Sign-out: forgets waiting saves, then removes the saved library and server.
    func clear() {
        _ = takeTurn()
        disk.lock()
        defer { disk.unlock() }
        cache.clear()
    }

    // Returns when every save asked for so far is done or skipped (for tests).
    func finish() async {
        await withCheckedContinuation { done in queue.async { done.resume() } }
    }

    private func takeTurn() -> Int {
        counter.lock()
        defer { counter.unlock() }
        newest += 1
        return newest
    }

    private func isNewest(_ turn: Int) -> Bool {
        counter.lock()
        defer { counter.unlock() }
        return turn == newest
    }
}
