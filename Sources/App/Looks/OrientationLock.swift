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
        mask = allowed ? [.portrait, .landscapeLeft, .landscapeRight] : .portrait
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            // Ask the top screen and the root screen to read the mask again.
            if let root = scene.keyWindow?.rootViewController {
                var top = root
                while let next = top.presentedViewController { top = next }
                root.setNeedsUpdateOfSupportedInterfaceOrientations()
                top.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
            // Going back: turn the screen upright at once.
            if !allowed {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
            }
        }
    }
}
