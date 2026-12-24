import SwiftUI

/// Which skin album pages are on screen. While there is one, the app's own tab bar, mini player
/// and liquid edge step aside (the look brings its own slim mini player).
@MainActor
final class SkinChrome: ObservableObject {
    static let shared = SkinChrome()

    @Published private(set) var albumOwners: Set<UUID> = []

    var albumOwnsChrome: Bool { !albumOwners.isEmpty }

    // Both only publish when the set really changes.
    func claim(_ id: UUID) {
        if !albumOwners.contains(id) { albumOwners.insert(id) }
    }

    func release(_ id: UUID) {
        if albumOwners.contains(id) { albumOwners.remove(id) }
    }
}
