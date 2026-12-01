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
    }

    @Published var pending: Destination?
}
