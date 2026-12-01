import Foundation

// TODO(builder-intents): add the AppShortcutsProvider here (see the brief).
@MainActor
enum GufyShortcutsUpdater {
    // Called when the library changed: refresh the values Siri phrases can name.
    static func libraryChanged() {}
}
