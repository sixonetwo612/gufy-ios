import Foundation

// A page some other part of iOS asked to open (a tapped Spotlight result).
// An Open intent sets `pending`; the tab view switches tab, pushes the page and sets it back to nil.
@MainActor
final class AppRouter: ObservableObject {
    enum Destination: Equatable {
        case album(String)      // Album.id
        case artist(String)     // Artist.name
        case playlist(String)   // Playlist.key
        case mix(String)        // Mix.id ("onrepeat", "rediscover", "deepcuts", "liked")
        case tracker(TrackerRoute)   // Batch 9a: a leak tracker page (opens on Home)
        case importPage(ImportRoute) // Batch 9b: an import page (opens on Home)
        case moments                 // Batch 9d: the saved song moments (opens on Home)
    }

    @Published var pending: Destination?
    // A quick action or link asked for the Search tab (the tab view switches and sets it back to false).
    @Published var openSearch = false
    // A skin's Home asked for the Library (Albums tab) or for Now Playing (the tab view does it and sets it back to false).
    @Published var openLibrary = false
    @Published var openNowPlaying = false
    // A shared link was opened (gufy://...). The tab view finds the album in the library and shows it.
    @Published var link: GufyLink?
    // A party link was opened (gufy://party/CODE or the party page's https address): the party join sheet shows for it (Batch 5b).
    @Published var partyCode: String?
    // A listen-along link was opened (gufy://listen/CODE): the Listen along sheet shows for it (Batch 9c).
    @Published var listenCode: String?
}
