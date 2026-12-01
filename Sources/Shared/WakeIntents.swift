import AppIntents
import Foundation
#if canImport(AlarmKit)
import AlarmKit
#endif

// The Stop button of the wake-up alarm. Like the playback buttons it is compiled into the app
// AND the widget extension, but it always runs in the APP's process (AudioPlaybackIntent).
// The app plugs its handler in here at launch; inside the extension nothing is plugged in.

@MainActor
enum WakeBridge {
    // Called after Stop with the id of the alarm that rang.
    static var handler: ((UUID) async -> Void)?
}

struct WakeStopIntent: LiveActivityIntent, AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Stop wake-up alarm"
    static let description = IntentDescription("Stops the wake-up alarm and starts your music.")
    // Only the alarm itself uses this; it is not offered in Shortcuts.
    static let isDiscoverable = false

    @Parameter(title: "Alarm") var alarmID: String

    init() {}

    init(alarmID: String) {
        self.alarmID = alarmID
    }

    @MainActor func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: alarmID) else { return .result() }
        #if canImport(AlarmKit)
        if #available(iOS 26, *) {
            try? AlarmManager.shared.stop(id: id)
        }
        #endif
        await WakeBridge.handler?(id)
        return .result()
    }
}
