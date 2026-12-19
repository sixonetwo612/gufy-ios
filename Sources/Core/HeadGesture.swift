import Foundation

// Nod to like, shake to skip (PLAN-head-gestures.md). Pure gesture detection on AirPods head motion,
// kept free of CoreMotion so it can be unit tested. HeadTracker feeds it raw (unsmoothed) samples.
//
// Signs: pitch in degrees, positive = chin up; yaw in degrees, positive = turned right. Both relative to
// any fixed reference (the detector only looks at changes). Yaw may wrap at +-180; the detector unwraps it.
//
// How it works:
// 1. Each axis is cut into "moves": a run in one direction that ends when the head turns back by more than
//    `noise` degrees, or stays still (no new extreme) for `settle` seconds.
// 2. A move is "big" when it covers at least minNodSwing (pitch) or minShakeSwing (yaw) degrees.
// 3. Big moves on one axis that follow each other within `maxGap` seconds form a burst.
// 4. Once nothing big has moved for `quietAfter` seconds, the burst is judged.
//
// Rules that must always hold:
// - a nod is 2...4 alternating big pitch moves and the first one goes DOWN; a shake is 3...6 alternating big
//   yaw moves (either way first);
// - each move takes at most maxMoveTime and the whole burst at most maxBurstTime (slow looks are not gestures);
// - there was no big move on either axis for quietBefore seconds before the burst (so bobbing to the beat,
//   which never stops, never fires, and neither does a long run of swings);
// - the other axis moved less than crossAxisRatio x the smallest swing during the burst (diagonal = nothing);
//   a big move on the other axis during the burst cancels it;
// - after a gesture fires, nothing fires for `cooldown` seconds;
// - a single look away and back (down then up after a pause, or left then right) never fires;
// - samples whose time does not increase are ignored; feed() never fires more than one gesture per sample.

enum HeadGesture: String, Equatable, CaseIterable {
    case nod    // like the playing song (never unlikes)
    case shake  // skip to the next song

    /// Short text for the banner and the VoiceOver announcement.
    var bannerText: String {
        switch self {
        case .nod: return "Liked with a nod"
        case .shake: return "Skipped with a shake"
        }
    }
}

struct HeadSample: Equatable {
    var time: Double   // seconds, increasing
    var pitch: Double  // degrees, positive = chin up
    var yaw: Double    // degrees, positive = turned right
}

struct HeadGestureSpec: Equatable {
    var noise: Double = 2
    var settle: Double = 0.2
    var minNodSwing: Double = 10
    var minShakeSwing: Double = 12
    var maxMoveTime: Double = 0.6
    var maxGap: Double = 0.25
    var quietBefore: Double = 0.6
    var quietAfter: Double = 0.3
    var nodSwings: ClosedRange<Int> = 2...4
    var shakeSwings: ClosedRange<Int> = 3...6
    var maxBurstTime: Double = 1.6
    var crossAxisRatio: Double = 0.5
    var cooldown: Double = 1.5
}

enum HeadGestureRules {
    /// UserDefaults key of the Settings switch "Nod to like, shake to skip". Off by default.
    static let settingKey = "head.gestures.on"
    static let defaultOn = false
    /// Samples per second the fake script uses (AirPods deliver about 25).
    static let fakeRate: Double = 25
}

/// One run of an axis in one direction.
struct HeadMove: Equatable {
    var direction: Int     // +1 = value grew (up / right), -1 = value fell (down / left)
    var startValue: Double
    var endValue: Double
    var startTime: Double
    var endTime: Double
    var amplitude: Double { abs(endValue - startValue) }
    var duration: Double { endTime - startTime }
}

/// Cuts one axis into moves (step 1 above).
struct HeadMoveTracker {
    let noise: Double
    let settle: Double
    private var start: (v: Double, t: Double)?
    private var ext: (v: Double, t: Double) = (0, 0)
    private var dir = 0

    init(noise: Double, settle: Double) {
        self.noise = noise
        self.settle = settle
    }

    /// Size of the move still going on (0 when at rest).
    var inProgressAmplitude: Double {
        guard let s = start, dir != 0 else { return 0 }
        return abs(ext.v - s.v)
    }

    mutating func reset() {
        start = nil
        dir = 0
    }

    /// Feed one value; returns a move when one has just ended.
    mutating func feed(_ v: Double, at t: Double) -> HeadMove? {
        guard let s = start else {
            start = (v, t)
            ext = (v, t)
            dir = 0
            return nil
        }
        if dir == 0 {
            if abs(v - s.v) > noise {
                dir = v > s.v ? 1 : -1
                ext = (v, t)
            } else {
                // Still at rest: the move will start from the last resting moment.
                start = (s.v, t)
            }
            return nil
        }
        let further = dir > 0 ? v > ext.v : v < ext.v
        if further {
            ext = (v, t)
            return nil
        }
        let back = dir > 0 ? ext.v - v : v - ext.v
        if back > noise {
            let move = HeadMove(direction: dir, startValue: s.v, endValue: ext.v, startTime: s.t, endTime: ext.t)
            start = ext
            dir = -dir
            ext = (v, t)
            return move
        }
        if t - ext.t >= settle {
            let move = HeadMove(direction: dir, startValue: s.v, endValue: ext.v, startTime: s.t, endTime: ext.t)
            start = (v, t)
            ext = (v, t)
            dir = 0
            return move
        }
        return nil
    }
}

/// Turns head samples into nods and shakes (steps 2-4 above).
struct HeadGestureDetector {
    let spec: HeadGestureSpec

    private enum Axis { case pitch, yaw }
    private struct Burst {
        var axis: Axis
        var moves: [HeadMove]
        var quietBefore: Bool
        var cancelled = false
    }

    private var pitchMoves: HeadMoveTracker
    private var yawMoves: HeadMoveTracker
    private var burst: Burst?
    private var lastBigEnd = -Double.infinity
    private var cooldownUntil = -Double.infinity
    private var lastTime: Double?
    private var lastRawYaw: Double?
    private var yaw: Double = 0
    private var recent: [HeadSample] = []   // unwrapped, last few seconds

    init(spec: HeadGestureSpec = HeadGestureSpec()) {
        self.spec = spec
        pitchMoves = HeadMoveTracker(noise: spec.noise, settle: spec.settle)
        yawMoves = HeadMoveTracker(noise: spec.noise, settle: spec.settle)
    }

    /// Forget everything (tracking stopped, AirPods disconnected). The cooldown is kept.
    mutating func reset() {
        pitchMoves.reset()
        yawMoves.reset()
        burst = nil
        lastBigEnd = -Double.infinity
        lastTime = nil
        lastRawYaw = nil
        yaw = 0
        recent.removeAll()
    }

    /// Feed one sample; returns a gesture when one has just been recognised.
    mutating func feed(_ s: HeadSample) -> HeadGesture? {
        if let last = lastTime, s.time <= last { return nil }
        lastTime = s.time

        // Unwrap yaw so a shake across +-180 stays continuous.
        if let raw = lastRawYaw {
            var d = s.yaw - raw
            while d > 180 { d -= 360 }
            while d < -180 { d += 360 }
            yaw += d
        } else {
            yaw = s.yaw
        }
        lastRawYaw = s.yaw

        recent.append(HeadSample(time: s.time, pitch: s.pitch, yaw: yaw))
        let keep = s.time - (spec.maxBurstTime + spec.quietBefore + spec.quietAfter + 1)
        if let firstKept = recent.firstIndex(where: { $0.time >= keep }), firstKept > 0 {
            recent.removeFirst(firstKept)
        }

        if let m = pitchMoves.feed(s.pitch, at: s.time), m.amplitude >= spec.minNodSwing { take(m, on: .pitch) }
        if let m = yawMoves.feed(yaw, at: s.time), m.amplitude >= spec.minShakeSwing { take(m, on: .yaw) }

        guard let b = burst, let lastMove = b.moves.last else { return nil }
        if s.time - lastMove.endTime < spec.quietAfter { return nil }
        if pitchMoves.inProgressAmplitude >= spec.minNodSwing || yawMoves.inProgressAmplitude >= spec.minShakeSwing {
            return nil
        }
        burst = nil
        guard let g = judge(b), s.time >= cooldownUntil else { return nil }
        cooldownUntil = s.time + spec.cooldown
        return g
    }

    private mutating func take(_ m: HeadMove, on axis: Axis) {
        defer { lastBigEnd = max(lastBigEnd, m.endTime) }
        guard var b = burst, let prev = b.moves.last else {
            burst = Burst(axis: axis, moves: [m], quietBefore: m.startTime - lastBigEnd >= spec.quietBefore)
            return
        }
        if axis != b.axis {
            b.cancelled = true
        } else if m.startTime - prev.endTime <= spec.maxGap {
            b.moves.append(m)
        } else {
            // The burst ended without the quiet it needs: drop it, this move starts a new (not quiet) one.
            burst = Burst(axis: axis, moves: [m], quietBefore: false)
            return
        }
        burst = b
    }

    private func judge(_ b: Burst) -> HeadGesture? {
        guard b.quietBefore, !b.cancelled, let first = b.moves.first, let last = b.moves.last else { return nil }
        let gesture: HeadGesture = b.axis == .pitch ? .nod : .shake
        let range = gesture == .nod ? spec.nodSwings : spec.shakeSwings
        guard range.contains(b.moves.count) else { return nil }
        if gesture == .nod && first.direction != -1 { return nil }
        for i in 1..<b.moves.count where b.moves[i].direction == b.moves[i - 1].direction { return nil }
        guard b.moves.allSatisfy({ $0.duration <= spec.maxMoveTime }) else { return nil }
        guard last.endTime - first.startTime <= spec.maxBurstTime else { return nil }
        let window = recent.filter { $0.time >= first.startTime && $0.time <= last.endTime }
        let other = window.map { gesture == .nod ? $0.yaw : $0.pitch }
        let otherRange = (other.max() ?? 0) - (other.min() ?? 0)
        let smallest = b.moves.map(\.amplitude).min() ?? 0
        guard otherRange <= spec.crossAxisRatio * smallest else { return nil }
        return gesture
    }
}

/// Ready-made head motion for `-FakeHead` runs and tests.
enum HeadGestureScript {
    struct Key {
        var time: Double
        var pitch: Double
        var yaw: Double
    }

    /// Straight lines between keys, `rate` samples a second, from the first key time to the last (both included).
    /// Example: keys (0, 0, 0) and (0.1, -10, 0) at rate 20 give times 0, 0.05, 0.1 and pitch 0, -5, -10.
    static func samples(_ keys: [Key], rate: Double = HeadGestureRules.fakeRate) -> [HeadSample] {
        guard let first = keys.first, let lastKey = keys.last, rate > 0 else { return [] }
        var out: [HeadSample] = []
        var i = 0
        var k = 0
        while true {
            let t = first.time + Double(i) / rate
            if t > lastKey.time + 1e-9 { break }
            while k + 1 < keys.count - 1 && keys[k + 1].time <= t { k += 1 }
            let a = keys[k]
            let b = keys[min(k + 1, keys.count - 1)]
            let span = b.time - a.time
            let f = span > 0 ? min(1, max(0, (t - a.time) / span)) : 1
            out.append(HeadSample(time: t, pitch: a.pitch + (b.pitch - a.pitch) * f, yaw: a.yaw + (b.yaw - a.yaw) * f))
            i += 1
        }
        return out
    }

    /// Still 0.8 s, chin down 18 degrees in 0.3 s, back up in 0.3 s, still 1 s. Starts at `start`.
    static func nod(start: Double = 0, depth: Double = 18) -> [HeadSample] {
        samples([Key(time: 0, pitch: 0, yaw: 0), Key(time: 0.8, pitch: 0, yaw: 0),
                 Key(time: 1.1, pitch: -depth, yaw: 0), Key(time: 1.4, pitch: 0, yaw: 0),
                 Key(time: 2.4, pitch: 0, yaw: 0)].map { Key(time: $0.time + start, pitch: $0.pitch, yaw: $0.yaw) })
    }

    /// Still 0.8 s, right 18, left 18, right 18, back to 0 (0.2/0.35/0.35/0.2 s), still 1 s. Starts at `start`.
    static func shake(start: Double = 0, width: Double = 18) -> [HeadSample] {
        samples([Key(time: 0, pitch: 0, yaw: 0), Key(time: 0.8, pitch: 0, yaw: 0),
                 Key(time: 1.0, pitch: 0, yaw: width), Key(time: 1.35, pitch: 0, yaw: -width),
                 Key(time: 1.7, pitch: 0, yaw: width), Key(time: 1.9, pitch: 0, yaw: 0),
                 Key(time: 2.9, pitch: 0, yaw: 0)].map { Key(time: $0.time + start, pitch: $0.pitch, yaw: $0.yaw) })
    }
}
