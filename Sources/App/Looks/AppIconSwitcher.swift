import UIKit

// Changes the home screen icon to one of the alternate icons built into the app.
enum AppIconSwitcher {
    // The icon in use now.
    @MainActor static var current: AppIconChoice {
        AppIconChoice.from(iconName: UIApplication.shared.alternateIconName)
    }

    // Asks iOS to change the icon (iOS shows its own "You have changed the icon" alert).
    // Returns true when the icon changed, false when iOS refused or alternate icons are unsupported.
    @MainActor static func set(_ choice: AppIconChoice) async -> Bool {
        guard UIApplication.shared.supportsAlternateIcons else { return false }
        // Already showing this icon: nothing to do.
        if current == choice { return true }
        do {
            try await UIApplication.shared.setAlternateIconName(choice.iconName)
            return true
        } catch {
            return false
        }
    }
}
