import Foundation

// The plain numbers behind an AutoMix hand-over to a second player (no AVFoundation here, so the
// rules can be tested without audio). Times are in seconds.
//
// The idea: the blend sits ready on a spare player. About `armLead` seconds before the splice the
// spare is told to start at an exact host time; at that moment the old song fades out in ~30 ms
// and its player pauses. Nothing about the playing song is changed, so nothing can freeze it.
enum BlendHandover {
    // The spare is told its start time this long before the splice.
    // (3 s, not 1.5: a long sleep on a real iPhone can wake up to a second late, so there is room for that.)
    static let armLead = 3.0
    // While waiting for the arming moment the app sleeps in naps and looks at the song's position after each:
    // half of what is left, but never more than `longestNap` and never less than `shortestNap` (unless less is left).
    static let longestNap = 10.0
    static let shortestNap = 0.25
    // Closer than this to the splice there is no time left to arm safely: the blend is dropped.
    static let minArm = 0.35
    // The crossfade at the splice: volume steps, the pause between them, and how long before the splice it starts.
    // Both players play the same music there, so it starts with the spare (0): any earlier and the sound dips.
    static let fadeSteps = 6
    static let fadeStepSeconds = 0.005
    static let fadeLead = 0.0
    // The splice must be at least this far before the song's own end (else the old player would move on by itself).
    static let endMargin = 0.5
    // The old song may be this far off the planned spot at the splice before the hand-over is abandoned.
    static let drift = 0.1

    // Late join. When the app wakes up too late to arm for the planned splice, the blend can still be joined a
    // little way in: the old song crossfades into the blend at (stopAt + x) in its own time, and the spare starts at
    // x seconds into the blend. This works because the first moments of a blend still hold the old song at full
    // level (the server's old-song layers only fade after about two bars) with the new song only just creeping in.
    // The spare needs time to seek to x and get its audio ready, so the join is planned `lateLead` ahead.
    static let lateLead = 0.7
    // Later than this into the blend, the new song's layers are loud enough that joining there would be heard.
    static let maxLate = 1.2
    // A late join needs at least this much of the blend left to play.
    static let minLateRest = 2.0
    // After the spare is ready the join must still be at least this far ahead to be told its start.
    static let minLateRoom = 0.2

    enum Plan: Equatable {
        case tooLate            // not enough time to arm: drop the blend
        case armNow             // arm straight away
        case armIn(Double)      // wait this many seconds, then arm
    }

    // `stopAt` and `position` are in the outgoing item's own time.
    static func plan(stopAt: Double, position: Double) -> Plan {
        let left = stopAt - position
        if !left.isFinite || left < minArm { return .tooLate }
        if left <= armLead { return .armNow }
        return .armIn(left - armLead)
    }

    // How far into the blend to join (seconds) when the splice is too close to arm for; nil when there is no clean way
    // (not too late at all, joining would be too far in, or the old song would be too near its own end).
    static func lateJoin(stopAt: Double, position: Double, itemDuration: Double, blendSeconds: Double) -> Double? {
        let left = stopAt - position
        guard left.isFinite, left < minArm else { return nil }
        let x = lateLead - left
        guard x <= maxLate, blendSeconds - x >= minLateRest else { return nil }
        guard isStopSafe(stopAt: stopAt + x, itemDuration: itemDuration) else { return nil }
        return x
    }

    // True when a join that was prepared is still far enough ahead for the spare to be told its start.
    static func hasRoom(joinAt: Double, position: Double) -> Bool {
        let left = joinAt - position
        return left.isFinite && left >= minLateRoom
    }

    // How long to sleep next (seconds) before looking at the song's position again. 0 = the arming moment has come.
    static func nap(stopAt: Double, position: Double) -> Double {
        let left = stopAt - position - armLead
        if !left.isFinite || left <= 0 { return 0 }
        return min(left, max(shortestNap, min(left / 2, longestNap)))
    }

    // True when the splice is far enough from the end of the outgoing item.
    static func isStopSafe(stopAt: Double, itemDuration: Double) -> Bool {
        guard stopAt.isFinite, stopAt > 0 else { return false }
        guard itemDuration.isFinite, itemDuration > 0 else { return true }   // length unknown: trust the numbers
        return stopAt <= itemDuration - endMargin
    }

    // The volumes of the fade-out steps, from just below full down to silence.
    static func fadeVolumes() -> [Float] {
        return (1...fadeSteps).map { Float(1.0 - Double($0) / Double(fadeSteps)) }
    }

    // The two players' volumes during the crossfade (0 = it begins, 1 = it is over). They always add up to 1, so
    // the same music on both players keeps its loudness.
    static func crossfade(_ fraction: Double) -> (old: Float, new: Float) {
        let new = Float(min(max(fraction, 0), 1))
        return (1 - new, new)
    }

    // How long to wait (seconds) from `now` until the fade should begin for a start planned at `plannedHost`.
    static func fadeWait(plannedHost: Double, now: Double) -> Double {
        return max(0, plannedHost - fadeLead - now)
    }

    // The planned host time for the splice, from the item's clock when it looks right (within 50 ms of
    // "now plus what is left"), else from "now plus what is left". What is left is song time, so it is divided
    // by the playback speed (PlaybackSpeed.wallSeconds): 10 s of song at 0.8x is 12.5 s of wall clock.
    static func plannedHost(converted: Double?, now: Double, stopAt: Double, position: Double,
                            speed: Double = 1.0) -> Double {
        let fallback = now + PlaybackSpeed.wallSeconds(stopAt - position, speed: speed)
        if let c = converted, c.isFinite, abs(c - fallback) < 0.05 { return c }
        return fallback
    }

    // When the spare starts and when the fade begins, both on the host clock. The stem mixer makes a song's sound come
    // out late: `outLate` for the old song at the splice, `inLate` for the blend at its start (seconds of song). The
    // splice is HEARD `outLate` after the old player passes it, so the fade begins then, and the spare starts so much
    // earlier or later that its first sound comes out at that same moment.
    static func times(spliceHost: Double, outLate: Double, inLate: Double, speed: Double) -> (start: Double, fade: Double) {
        let fade = spliceHost + PlaybackSpeed.wallSeconds(outLate, speed: speed)
        return (fade - PlaybackSpeed.wallSeconds(inLate, speed: speed), fade)
    }

    // The mixer was switched with a start already planned: is there time to call it off and plan again?
    static let replanRoom = 0.6

    // How late the spare really started, in ms (negative = early): the time since the plan, minus how far it has played.
    static func startErrorMs(hostNow: Double, plannedHost: Double, spareSeconds: Double) -> Double {
        return ((hostNow - plannedHost) - spareSeconds) * 1000
    }

    // True when the old player is still where the plan expects it at the moment of the fade.
    static func onPlan(stopAt: Double, position: Double) -> Bool {
        return abs(position - (stopAt - fadeLead)) <= drift
    }

    // A late wake-up at the splice (the sleep before it can wake hundreds of ms late) need not call the hand-over off:
    // the spare was started on the host clock without us, and the old song and the blend play the same music for the
    // first moments after the splice (gapless: the 1.0 s tail; AutoMix: the old song still at full level). So the fade
    // may still go ahead up to `lateFadeMax` late, when the spare really is playing in step with the old song.
    static let lateFadeMax = 0.5

    // `late` = how far the old song is past the splice in its own time; `spareSeconds` = how far the spare has played
    // past its own start. True when both are about the same (within `drift`) and the lateness is within the limit.
    static func lateFadeOK(stopAt: Double, position: Double, spareSeconds: Double, sparePlaying: Bool) -> Bool {
        let late = position - (stopAt - fadeLead)
        guard sparePlaying, late.isFinite, spareSeconds.isFinite, late > drift, late <= lateFadeMax else { return false }
        return abs(spareSeconds - late) <= drift
    }

    // True when a song moved about as far as the clock did (a stalled or just-resumed song does not).
    static func keepsTime(moved: Double, passed: Double) -> Bool {
        guard moved.isFinite, passed > 0 else { return false }
        return abs(moved - passed) <= 0.03
    }
}
