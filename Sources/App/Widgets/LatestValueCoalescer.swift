import Foundation

// Keeps only the NEWEST wanted value while one piece of work is running.
// Used for the Live Activity: iOS limits how often it can be updated, so when the person skips
// songs quickly we do not queue every step. We finish the update in flight, then apply only the
// latest wish and drop the ones in between.
//
// Plain value type with no timers: the owner calls submit() when something new is wanted and
// takeNext() when one piece of work is done.
struct LatestValueCoalescer<Value> {
    private var pending: Value?
    private(set) var isBusy = false

    // A new wish. Returns true if the caller must start the worker loop now
    // (false: a worker is already running and will pick this value up).
    mutating func submit(_ value: Value) -> Bool {
        pending = value               // replaces any older wish that was not applied yet
        if isBusy { return false }
        isBusy = true
        return true
    }

    // The worker asks for its next job. nil means nothing is waiting: the worker stops.
    mutating func takeNext() -> Value? {
        guard let next = pending else {
            isBusy = false
            return nil
        }
        pending = nil
        return next
    }
}
