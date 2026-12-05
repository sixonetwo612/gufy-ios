import UIKit

// Which ways the app may turn. Portrait everywhere; Now Playing allows sideways while it is on
// screen and "Turn Now Playing sideways" is on. GufyAppDelegate returns `mask` to iOS.
//
// Rules that must always hold:
// - `mask` is .portrait unless Now Playing is on screen with the setting on.
// - Closing Now Playing (or turning the setting off) sets .portrait and turns the screen back upright.
enum OrientationLock {
    static var mask: UIInterfaceOrientationMask = .portrait

    // Now Playing calls this when it appears (true if the setting is on) and when it goes away (false).
    @MainActor static func allowSideways(_ allowed: Bool) {
        // TODO(sideways): set mask, tell the window scene to update its orientations,
        // and request portrait when going back.
    }
}
