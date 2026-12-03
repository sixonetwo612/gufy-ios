import Foundation

// Phase 12 batch 1: the small decision rules behind the playback quick wins.
// All plain numbers and dates (no audio, no screens), so they are easy to test.

// "Stop after this": the music stops at a chosen point and waits, paused, with the next song ready.
enum StopAfter: Equatable {
    case thisSong      // when the song playing now ends
    case thisAlbum     // when the next song is from another album, or the queue ends
}

enum StopAfterRules {
    // Should playback stop when the song playing now ends?
    // `currentAlbum` / `nextAlbum` are Track.albumKey; `nextAlbum` is nil when nothing follows.
    static func shouldStop(mode: StopAfter?, currentAlbum: String?, nextAlbum: String?) -> Bool {
        guard let mode = mode else { return false }
        switch mode {
        case .thisSong:
            return true
        case .thisAlbum:
            guard let next = nextAlbum else { return true }    // the queue ends here
            return next != currentAlbum
        }
    }
}

// Soft pause and play: the sound eases to silence (or up from it) over a short time.
// The audio thread calls these, so nothing here allocates.
enum SoftFade {
    // Where the volume factor is after `frames` frames of moving from `start` towards `target`,
    // `step` per frame. A straight line that stops at the target.
    static func gain(start: Float, target: Float, step: Float, after frames: Int) -> Float {
        if frames <= 0 { return start }
        let moved = step * Float(frames)
        if target >= start { return min(target, start + moved) }
        return max(target, start - moved)
    }

    // How far the factor moves per frame for a fade of `seconds` (a fade of 0 jumps at once: step 1).
    static func step(seconds: Double, sampleRate: Double) -> Float {
        guard seconds.isFinite, sampleRate.isFinite, seconds > 0, sampleRate > 0 else { return 1 }
        let frames = seconds * sampleRate
        if frames <= 1 { return 1 }
        return Float(1.0 / frames)
    }

    // Applies the fade to `count` samples in place. Sample 0 gets `start`.
    static func apply(samples: UnsafeMutablePointer<Float>, count: Int, start: Float, target: Float, step: Float) {
        var i = 0
        while i < count {
            samples[i] *= gain(start: start, target: target, step: step, after: i)
            i += 1
        }
    }

    // The saved fade length from Settings: missing means the default, never below 0 or above 2 seconds.
    static func seconds(saved: Double?, fallback: Double) -> Double {
        let value = saved ?? fallback
        guard value.isFinite else { return fallback }
        return min(max(value, 0), 2)
    }

    // How long to wait after a fade-out starts before really pausing: the fade itself plus a little
    // margin, because the player renders a moment ahead of what is heard.
    static func pauseDelay(seconds: Double) -> Double {
        return seconds + 0.25
    }
}

// Play when headphones connect.
enum HeadphonesRules {
    // Only music paused this recently is resumed.
    static let window: TimeInterval = 30 * 60

    static func shouldResume(enabled: Bool, lastPause: Date?, now: Date, hasSong: Bool, isPlaying: Bool) -> Bool {
        guard enabled, hasSong, !isPlaying, let paused = lastPause else { return false }
        let ago = now.timeIntervalSince(paused)
        return ago >= 0 && ago <= window
    }
}

// Shake to shuffle.
enum ShakeRules {
    // At most one shake counts in this many seconds.
    static let cooldown: TimeInterval = 3

    static func shouldShuffle(enabled: Bool, appActive: Bool, lastShake: Date?, now: Date) -> Bool {
        guard enabled, appActive else { return false }
        if let last = lastShake, now.timeIntervalSince(last) < cooldown { return false }
        return true
    }
}
