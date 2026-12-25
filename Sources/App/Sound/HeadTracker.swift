import Foundation
import CoreMotion

// Head tracking with AirPods (CMHeadphoneMotionManager). Two users: Stage (the band around your head) and the
// nod / shake gestures. Both use a HeadTracker; behind them ONE shared manager (HeadMotionHub below) runs
// device motion while at least one tracker is started and stops it when the last one stops.
// Runs only between start() and stop(): no timers, no polling, CoreMotion calls us.
// Stage: `onYaw` gives the head's yaw in degrees with OUR sign (positive = head turned right), relative to the
// recenter spot, smoothed (StageMath.smoothYaw) and at most 30 times a second.
// Gestures: `onSample` gives RAW pitch and yaw at the sensor rate (about 25 a second), see HeadSample.
// No AirPods or no motion available: yaw stays 0, so the stage is fixed, and no samples come.
// `-FakeHead`: no CoreMotion at all, a fixed yaw (0) so tests are stable. With `-FakeHeadGesture nod` (or
// `shake`) as well, start() plays that gesture once, 1.5 s later, through onSample.

// One raw reading from the sensor, already in our signs.
private struct RawHeadReading {
    var time: Double    // seconds, from the sensor
    var pitch: Double   // degrees, positive = chin up
    var yaw: Double     // degrees, positive = turned right
}

// The one CMHeadphoneMotionManager of the app.
private final class HeadMotionHub: NSObject, CMHeadphoneMotionManagerDelegate, @unchecked Sendable {
    static let shared = HeadMotionHub()

    // CoreMotion's pitch sign on real AirPods is UNVERIFIED. We assume pitch grows when the chin goes up.
    // If a nod turns out to be seen as "up then down", flip this to -1 (PLAN-head-gestures.md).
    static let pitchSign: Double = 1

    private struct Listener {
        var onReading: (RawHeadReading) -> Void
        var onDisconnect: () -> Void
    }

    private let lock = NSLock()
    private var listeners: [ObjectIdentifier: Listener] = [:]
    private var manager: CMHeadphoneMotionManager?
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.name = "gufy.headtracker"
        q.maxConcurrentOperationCount = 1
        return q
    }()

    // A tracker starts listening. The first one starts device motion.
    func add(_ owner: AnyObject, onReading: @escaping (RawHeadReading) -> Void, onDisconnect: @escaping () -> Void) {
        lock.lock()
        let wasEmpty = listeners.isEmpty
        listeners[ObjectIdentifier(owner)] = Listener(onReading: onReading, onDisconnect: onDisconnect)
        lock.unlock()
        guard wasEmpty else { return }
        let m = CMHeadphoneMotionManager()
        m.delegate = self
        guard m.isDeviceMotionAvailable else { return }
        lock.lock()
        manager = m
        lock.unlock()
        m.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
            guard let self = self, let motion = motion else { return }
            let reading = RawHeadReading(
                time: motion.timestamp,
                pitch: Self.pitchSign * motion.attitude.pitch * 180 / .pi,
                // CoreMotion's yaw grows when the head turns left; ours grows when it turns right.
                yaw: -motion.attitude.yaw * 180 / .pi)
            self.lock.lock()
            let all = Array(self.listeners.values)
            self.lock.unlock()
            for l in all { l.onReading(reading) }
        }
    }

    // A tracker stopped. The last one stops device motion.
    func remove(_ owner: AnyObject) {
        lock.lock()
        listeners[ObjectIdentifier(owner)] = nil
        var toStop: CMHeadphoneMotionManager?
        if listeners.isEmpty {
            toStop = manager
            manager = nil
        }
        lock.unlock()
        toStop?.stopDeviceMotionUpdates()
    }

    // AirPods taken out or switched away: every listener hears it.
    func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        lock.lock()
        let all = Array(listeners.values)
        lock.unlock()
        for l in all { l.onDisconnect() }
    }
}

final class HeadTracker: @unchecked Sendable {
    static let maxPerSecond: Double = 30

    // Called with each new smoothed yaw (on the tracker's own queue, or on the caller's thread for the fixed ones).
    var onYaw: (Float) -> Void = { _ in }
    // Called with each raw reading at the sensor rate (same threads as onYaw).
    var onSample: (HeadSample) -> Void = { _ in }
    // Called when the AirPods go away (the gesture side forgets its history).
    var onDisconnect: () -> Void = {}

    private let fake: Bool
    private let fakeYaw: Float
    private let fakeGesture: String?       // "nod" or "shake" with -FakeHeadGesture
    private static var fakeClock: Double = 0   // fake sample times keep increasing across starts (main thread only)
    private let fakeQueue = DispatchQueue(label: "gufy.headtracker.fake")

    // Everything below is only used under `lock` (the handler runs on the hub's queue, recenter() on the main thread).
    private let lock = NSLock()
    private var running = false
    private var runID = 0                  // changes with every start(), so a late fake sample from an old run is dropped
    private var reference: Float?          // raw yaw that counts as 0 (nil = the next sample becomes it)
    private var lastRaw: Float = 0
    private var smoothed: Float = 0
    private var lastSampleTime: Double?
    private var lastPushTime: Double = -1

    init(fake: Bool = ProcessInfo.processInfo.arguments.contains("-FakeHead"), fakeYaw: Float = 0) {
        self.fake = fake
        self.fakeYaw = fakeYaw
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-FakeHeadGesture"), i + 1 < args.count {
            self.fakeGesture = args[i + 1]
        } else {
            self.fakeGesture = nil
        }
    }

    // Stage (or the gestures) went on: start listening.
    func start() {
        lock.lock()
        if running { lock.unlock(); return }
        running = true
        runID += 1
        let thisRun = runID
        reference = nil
        smoothed = 0
        lastSampleTime = nil
        lastPushTime = -1
        lock.unlock()
        if fake {
            onYaw(fakeYaw)
            playFakeGesture(run: thisRun)
            return
        }
        onYaw(0)
        HeadMotionHub.shared.add(self, onReading: { [weak self] r in
            self?.reading(r)
        }, onDisconnect: { [weak self] in
            self?.disconnected()
        })
    }

    // Went off: stop listening, the stage is fixed again.
    func stop() {
        lock.lock()
        let wasRunning = running
        running = false
        runID += 1
        lock.unlock()
        if !wasRunning { return }
        if !fake { HeadMotionHub.shared.remove(self) }
        onYaw(0)
    }

    // The way the head faces now becomes 0.
    func recenter() {
        lock.lock()
        reference = lastRaw
        smoothed = 0
        let isRunning = running
        lock.unlock()
        if isRunning { onYaw(0) }
    }

    // Fake mode with -FakeHeadGesture: the made-up head motion arrives 1.5 s after start, in real time.
    private func playFakeGesture(run: Int) {
        guard let kind = fakeGesture else { return }
        let start = Self.fakeClock
        let samples: [HeadSample]
        switch kind {
        case "nod": samples = HeadGestureScript.nod(start: start)
        case "shake": samples = HeadGestureScript.shake(start: start)
        default: return
        }
        // The next run starts after this one, so times keep increasing.
        Self.fakeClock = (samples.last?.time ?? start) + 10
        for s in samples {
            fakeQueue.asyncAfter(deadline: .now() + 1.5 + (s.time - start)) { [weak self] in
                guard let self = self else { return }
                self.lock.lock()
                let current = self.running && self.runID == run
                self.lock.unlock()
                if current { self.onSample(s) }
            }
        }
    }

    // One reading from the shared manager.
    private func reading(_ r: RawHeadReading) {
        lock.lock()
        guard running else { lock.unlock(); return }
        lock.unlock()
        onSample(HeadSample(time: r.time, pitch: r.pitch, yaw: r.yaw))
        sample(rawYaw: Float(r.yaw), time: r.time)
    }

    // The smoothed yaw for Stage.
    private func sample(rawYaw: Float, time: Double) {
        lock.lock()
        guard running else { lock.unlock(); return }
        lastRaw = rawYaw
        if reference == nil { reference = rawYaw }
        let target = StageMath.wrap(rawYaw - (reference ?? rawYaw))
        let dt = lastSampleTime.map { Float(max(0, time - $0)) } ?? 1
        lastSampleTime = time
        smoothed = StageMath.smoothYaw(current: smoothed, target: target, dt: dt)
        let value = smoothed
        // At most 30 pushes a second.
        let push = lastPushTime < 0 || time - lastPushTime >= 1 / Self.maxPerSecond
        if push { lastPushTime = time }
        lock.unlock()
        if push { onYaw(value) }
    }

    // AirPods taken out or switched away: the stage goes back to fixed, the gestures forget their history.
    private func disconnected() {
        lock.lock()
        reference = nil
        smoothed = 0
        lastSampleTime = nil
        lock.unlock()
        onYaw(0)
        onDisconnect()
    }
}
