import Foundation

// Small rules for the lock screen, Control Center and the AirPods, kept apart from the player so
// they can be tested.

enum InterruptionRules {
    // iOS reports "routeDisconnected" (an AirPod pulled out, a cable removed) as an interruption that
    // never ends. It is not a call: the audio is not taken by someone else, so it must not block
    // resuming when the headphones come back or play is pressed.
    static let routeDisconnectedReason: UInt = 4

    static func isRealInterruption(reasonRaw: UInt?) -> Bool {
        return reasonRaw != routeDisconnectedReason
    }
}

enum BackgroundRelease {
    // A paused song stays loaded (iOS keeps it on the lock screen), but what can be rebuilt is given up:
    // the lined-up blend, queued next songs, prefetch and cover images in memory. Never while playing,
    // while the pause is still fading out, or while the app is on screen.
    static func shouldFreeExtras(isPlaying: Bool, isFadingOut: Bool, hasItem: Bool, hasSong: Bool,
                                 appActive: Bool) -> Bool {
        return hasSong && hasItem && !isPlaying && !isFadingOut && !appActive
    }
}

// What the lock screen is told about the queue and the buttons.
struct LockScreenState: Equatable {
    var queueIndex: Int          // 0-based place of the song
    var queueCount: Int
    var canGoNext: Bool
    var canGoPrevious: Bool
    var shuffle: Bool
    var repeatMode: RepeatMode

    static func make(queue: PlayQueue) -> LockScreenState {
        return LockScreenState(queueIndex: queue.index, queueCount: queue.items.count,
                               canGoNext: queue.canGoNext, canGoPrevious: queue.current != nil,
                               shuffle: queue.isShuffled, repeatMode: queue.repeatMode)
    }
}

enum ExitReport {
    // One log line from the counts iOS gives (name -> how many). Zeros are left out.
    static func line(prefix: String, counts: [(String, Int)]) -> String {
        let shown = counts.filter { $0.1 > 0 }.map { "\($0.0)=\($0.1)" }
        return shown.isEmpty ? "\(prefix) none" : "\(prefix) " + shown.joined(separator: " ")
    }
}
