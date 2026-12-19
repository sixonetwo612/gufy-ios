import Foundation
import CoreMotion

// Head tracking for Stage (the band around your head). Wraps CMHeadphoneMotionManager (AirPods).
// Runs only between start() and stop(): no timers, no polling, CoreMotion calls us. It reports the head's yaw
// in degrees with OUR sign (positive = head turned right), relative to the recenter spot, smoothed
// (StageMath.smoothYaw) and at most 30 times a second.
// No AirPods or no motion available: yaw stays 0, so the stage is fixed.
// `-FakeHead`: no CoreMotion at all, a fixed yaw (0) so tests are stable.
final class HeadTracker: NSObject, CMHeadphoneMotionManagerDelegate, @unchecked Sendable {
    static let maxPerSecond: Double = 30

    // Called with each new smoothed yaw (on the tracker's own queue, or on the caller's thread for the fixed ones).
    var onYaw: (Float) -> Void = { _ in }

    private let fake: Bool
    private let fakeYaw: Float
    private let manager: CMHeadphoneMotionManager?
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.name = "gufy.headtracker"
        q.maxConcurrentOperationCount = 1
        return q
    }()

    // Everything below is only used under `lock` (the handler runs on `queue`, recenter() on the main thread).
    private let lock = NSLock()
    private var running = false
    private var reference: Float?          // raw yaw that counts as 0 (nil = the next sample becomes it)
    private var lastRaw: Float = 0
    private var smoothed: Float = 0
    private var lastSampleTime: Double?
    private var lastPushTime: Double = -1

    init(fake: Bool = ProcessInfo.processInfo.arguments.contains("-FakeHead"), fakeYaw: Float = 0) {
        self.fake = fake
        self.fakeYaw = fakeYaw
        self.manager = fake ? nil : CMHeadphoneMotionManager()
        super.init()
        manager?.delegate = self
    }

    // Stage went on: start listening.
    func start() {
        lock.lock()
        if running { lock.unlock(); return }
        running = true
        reference = nil
        smoothed = 0
        lastSampleTime = nil
        lastPushTime = -1
        lock.unlock()
        if fake {
            onYaw(fakeYaw)
            return
        }
        onYaw(0)
        guard let manager = manager, manager.isDeviceMotionAvailable else { return }
        manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
            guard let self = self, let motion = motion else { return }
            // CoreMotion's yaw grows when the head turns left; ours grows when it turns right.
            self.sample(rawYaw: Float(-motion.attitude.yaw * 180 / .pi), time: motion.timestamp)
        }
    }

    // Stage went off: stop listening, the stage is fixed again.
    func stop() {
        lock.lock()
        let wasRunning = running
        running = false
        lock.unlock()
        if !wasRunning { return }
        manager?.stopDeviceMotionUpdates()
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

    // One reading from CoreMotion.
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

    // AirPods taken out or switched away: the stage goes back to fixed.
    func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        lock.lock()
        reference = nil
        smoothed = 0
        lastSampleTime = nil
        lock.unlock()
        onYaw(0)
    }
}
