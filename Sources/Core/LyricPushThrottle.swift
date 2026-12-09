import Foundation

// Batch 8: how often a changed lyric line may be sent to the Live Activity.
// Rules: the same text is never sent again; a new text goes out at once if the last send was at
// least 3 s ago, otherwise it waits until 3 s after the last send (the caller then looks at the
// newest line again, so only the latest line is sent: no queue).
enum LyricPushThrottle {
    static let window: TimeInterval = 3

    enum Decision: Equatable {
        case pushNow
        case pushAt(Date)
        case skip
    }

    // `lastText` is the line last sent (nil = none sent); `newText` is the line to show now (nil = no line).
    static func decide(now: Date, lastPushAt: Date?, lastText: String?, newText: String?) -> Decision {
        if newText == lastText { return .skip }
        guard let last = lastPushAt else { return .pushNow }
        let allowedAt = last.addingTimeInterval(window)
        return now >= allowedAt ? .pushNow : .pushAt(allowedAt)
    }
}
