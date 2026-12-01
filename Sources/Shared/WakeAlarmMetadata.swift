import Foundation
#if canImport(AlarmKit)
import AlarmKit

// What the wake-up alarm carries to its Live Activity (the snooze countdown on the lock
// screen). Compiled into the app and the widget extension.
@available(iOS 26, *)
struct WakeAlarmMetadata: AlarmMetadata {
    var sourceName: String       // what will play, e.g. "On repeat"
}
#endif
