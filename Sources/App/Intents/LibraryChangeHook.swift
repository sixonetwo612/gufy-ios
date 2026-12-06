import Foundation

// AppModel calls this each time `index` is replaced (cache load at launch, or a refresh
// that found a different library). Both callees must return at once and do any real
// work later, off the main thread.
@MainActor
enum LibraryChangeHook {
    static func libraryChanged(_ index: LibraryIndex) {
        SpotlightIndexer.shared.libraryChanged(index)
        GufyShortcutsUpdater.libraryChanged()
        TraitsStore.shared.libraryChanged(tracks: index.tracks)
    }
}
