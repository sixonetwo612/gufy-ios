import Foundation
import Darwin
import UIKit
import Synchronization
import Combine

// Debug-only diagnostics for the CI "UI query never answers right after Settings opens" stalls
// (TODO.md, CI notes). A background thread checks every 250 ms that the main thread still answers.
// When the main thread stays busy for over 1 s, gufy.log gets lines like
//   main stall: busy 3000 ms, stack has: ax, swiftui
//       0 SwiftUI <symbol> + 120
// at 1, 3, 10 and 30 s into the stall and then every 30 s, plus "main stall: ended after N ms".
// XCUITest's element queries are answered on the app's main thread (Apple's accessibility snapshot),
// so the stack tells whether Gufy/SwiftUI work or Apple's accessibility code was busy.
// No stall lines while a UI query hangs means the app was idle and the wait is outside the app.
//
// Each stall line also says what the main thread did during the stall, to tell a layout loop from a
// CPU-starved simulator (TODO.md, CI notes):
//   layouts N (R/s, hosting H)  view layout passes (UIView.layoutSublayers(of:), counted by a Debug-only
//                               swizzle); "hosting" = SwiftUI _UIHostingView passes. Many = a layout loop.
//   main CPU P%                 CPU time the main thread got / wall time. ~100% = really working;
//                               low = waiting or starved.
//   watchdog late max M ms      how late this thread's 250 ms tick woke. Large = the whole process
//                               got no CPU (starved simulator).
// CADisplayLink frames are not counted: a stall over 1 s means the main run loop never turned, so no
// frame callback can run in it; the layout count is the per-pass signal instead.
// "ended after" lines add "per second" lists (layouts, main CPU %) for the whole stall.
final class MainThreadWatchdog {
    static let shared = MainThreadWatchdog()

    // Layout passes since launch. Written on main by the swizzle, read by the watchdog thread.
    fileprivate let layoutCount = Atomic<UInt64>(0)
    fileprivate let hostingLayoutCount = Atomic<UInt64>(0)
    private var hostingTypes: [ObjectIdentifier: Bool] = [:]  // main thread only

    // Layout passes per view class while a stall is open, to name the looping view (TODO.md, CI notes).
    // The watchdog thread clears the table and opens it when a stall starts and closes it when the stall
    // ends; the main thread adds to it in countLayout. Stall lines list the top 5 classes.
    private struct ClassStat {
        let name: String
        var count: UInt64 = 0
        var views = Set<ObjectIdentifier>()  // distinct instances, capped at 1000
        var lastFrame = CGRect.zero
        var hint = ""                        // owning view controller and nearest accessibility id
        var shapes = [LayoutShape: UInt64]()  // size, safe area, scroll inset/offset seen; at most 6 kept

        // Returns true when the hint should be refreshed (first pass, then every 512th).
        mutating func record(view: ObjectIdentifier, frame: CGRect, shape: LayoutShape) -> Bool {
            count += 1
            if views.count < 1000 { views.insert(view) }
            lastFrame = frame
            if shapes[shape] != nil || shapes.count < 6 { shapes[shape, default: 0] += 1 }
            return count % 512 == 1
        }
    }
    // What a layout pass saw: a value that flips between passes is what keeps the loop going.
    private struct LayoutShape: Hashable {
        var w = 0, h = 0, y = 0, safeTop = 0, safeBottom = 0, insetTop = 0, insetBottom = 0, offsetY = 0
        init(_ view: UIView) {
            let f = view.frame, sa = view.safeAreaInsets
            w = Int(f.width); h = Int(f.height); y = Int(f.minY)
            safeTop = Int(sa.top); safeBottom = Int(sa.bottom)
            if let scroll = view as? UIScrollView {
                insetTop = Int(scroll.adjustedContentInset.top); insetBottom = Int(scroll.adjustedContentInset.bottom)
                offsetY = Int(scroll.contentOffset.y)
            }
        }
        var text: String {
            var t = "\(w)x\(h) y\(y) sa\(safeTop)/\(safeBottom)"
            if insetTop != 0 || insetBottom != 0 || offsetY != 0 { t += " in\(insetTop)/\(insetBottom) off\(offsetY)" }
            return t
        }
    }
    fileprivate let stallOpen = Atomic<Bool>(false)
    // Named events while a stall is open: a shared model's objectWillChange, UserDefaults changes, chosen
    // view bodies. Says WHO keeps invalidating the views the layout table names.
    private let eventCounts = Mutex<[String: UInt64]>([:])
    private var watchers: [AnyCancellable] = []  // main thread only
    private let classStats = Mutex<[ObjectIdentifier: ClassStat]>([:])
    private var typeNames: [ObjectIdentifier: String] = [:]  // main thread only

    // A snapshot of the counters, the main thread's CPU time and the time it was taken.
    private struct Counters {
        var layouts: UInt64 = 0
        var hosting: UInt64 = 0
        var cpuUs: UInt64 = 0
        var at: UInt64 = 0
    }

    // Watchdog thread only.
    private struct StallStats {
        var start: Counters       // taken when the unanswered ping was sent
        var lastSample: Counters  // at the previous stack sample
        var lastBucket: Counters  // start of the current ~1 s bucket
        var perSecondLayouts: [UInt64] = []
        var perSecondCPU: [UInt64] = []
        var maxLateMs: UInt64 = 0
    }

    private let lock = NSLock()
    private var pendingSince: UInt64?   // when the unanswered ping was sent (ns), guarded by lock
    private var answeredAt: UInt64 = 0  // when main last answered a ping (ns), guarded by lock
    private var mainPort: mach_port_t = 0
    private var mainPthread: pthread_t?   // pthread_main_thread_np is not available on iOS
    private var started = false
    private var samplesLeft = 40        // stack samples per launch, keeps gufy.log small

    // Call once, on the main thread, at launch.
    func start() {
        #if DEBUG
        dispatchPrecondition(condition: .onQueue(.main))
        guard !started else { return }
        started = true
        mainPort = mach_thread_self()
        mainPthread = pthread_self()
        let thread = Thread { [unowned self] in self.run() }
        thread.name = "gufy.watchdog"
        thread.qualityOfService = .userInitiated
        thread.start()
        installLayoutCounter()
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: nil
        ) { [unowned self] _ in self.countEvent("UserDefaults changed") }
        #if arch(arm64)
        Log.shared.write("watchdog: started (stack samples on)")
        #else
        Log.shared.write("watchdog: started (no stack samples on this CPU)")
        #endif
        #endif
    }

    private static func now() -> UInt64 {
        return clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    }

    // Debug only: counts every view layout pass by swapping UIView.layoutSublayers(of:) with a counting
    // version that calls the original. Views that override it without calling super are not counted.
    private func installLayoutCounter() {
        guard let original = class_getInstanceMethod(UIView.self, #selector(UIView.layoutSublayers(of:))),
              let counting = class_getInstanceMethod(
                UIView.self, #selector(UIView.gufyWatchdog_layoutSublayers(of:)))
        else {
            Log.shared.write("watchdog: layout counter not installed")
            return
        }
        method_exchangeImplementations(original, counting)
    }

    fileprivate func countLayout(_ view: UIView) {
        _ = layoutCount.wrappingAdd(1, ordering: .relaxed)
        guard pthread_main_np() != 0 else { return }  // hostingTypes is main-thread only
        let type: AnyClass = Swift.type(of: view)
        let key = ObjectIdentifier(type)
        let isHosting: Bool
        if let known = hostingTypes[key] {
            isHosting = known
        } else {
            isHosting = NSStringFromClass(type).contains("HostingView")
            hostingTypes[key] = isHosting
        }
        if isHosting { _ = hostingLayoutCount.wrappingAdd(1, ordering: .relaxed) }

        guard stallOpen.load(ordering: .relaxed) else { return }
        let name: String
        if let known = typeNames[key] {
            name = known
        } else {
            name = String(String(describing: type).prefix(300))  // readable generic name, e.g. _UIHostingView<...>
            typeNames[key] = name
        }
        let viewID = ObjectIdentifier(view)
        let frame = view.frame
        let shape = LayoutShape(view)
        let refreshHint = classStats.withLock {
            $0[key, default: ClassStat(name: name)].record(view: viewID, frame: frame, shape: shape)
        }
        guard refreshHint else { return }
        let hint = Self.hint(for: view)
        classStats.withLock { $0[key]?.hint = hint }
    }

    // " in <view controller type>, id <identifier>" for the nearest owning view controller and the
    // nearest accessibilityIdentifier up the superview chain (either part left out when not found).
    private static func hint(for view: UIView) -> String {
        var parts = ""
        var responder: UIResponder? = view
        while let r = responder {
            if r is UIViewController {
                parts += " in " + String(String(describing: Swift.type(of: r)).prefix(200))
                break
            }
            responder = r.next
        }
        var current: UIView? = view
        var depth = 0
        while let v = current, depth < 40 {
            if let id = v.accessibilityIdentifier, !id.isEmpty {
                parts += ", id " + id
                break
            }
            current = v.superview
            depth += 1
        }
        return parts
    }

    // Debug only: counts an event while a stall is open (cheap no-op otherwise). Any thread.
    func countEvent(_ name: String) {
        #if DEBUG
        guard stallOpen.load(ordering: .relaxed) else { return }
        eventCounts.withLock { $0[name, default: 0] += 1 }
        #endif
    }

    // Debug only, main thread: counts this model's objectWillChange as "<name> changed" during stalls.
    func watch<O: ObservableObject>(_ object: O, as name: String) {
        #if DEBUG
        watchers.append(object.objectWillChange.sink { [unowned self] _ in self.countEvent(name + " changed") })
        #endif
    }

    // Watchdog thread: opens the per-class table for a new stall.
    private func openClassStats() {
        classStats.withLock { $0.removeAll(keepingCapacity: true) }
        eventCounts.withLock { $0.removeAll(keepingCapacity: true) }
        stallOpen.store(true, ordering: .relaxed)
    }

    private func closeClassStats() {
        stallOpen.store(false, ordering: .relaxed)
    }

    // "\n    top layouts: 1234 in 2 views, last 390x44 at y 120: _UIHostingView<...> in ..., id ..." (top 8),
    // each followed by "\n      shapes: 390x44 y120 sa0/0 x1200; ..." (the sizes and insets those passes saw).
    private func topClasses() -> String {
        let top = classStats.withLock { stats in
            stats.values.sorted { $0.count > $1.count }.prefix(8)
                .map { stat in
                    let shapes = stat.shapes.sorted { $0.value > $1.value }.map { "\($0.key.text) x\($0.value)" }
                    return (stat.name, stat.count, stat.views.count, stat.lastFrame,
                            stat.hint + "\n      shapes: " + shapes.joined(separator: "; "))
                }
        }
        let events = eventCounts.withLock { counts in
            counts.sorted { $0.value > $1.value }.prefix(8).map { "\($0.key) \($0.value)" }
        }
        let eventLine = events.isEmpty ? "" : "\n    top changes: " + events.joined(separator: ", ")
        guard !top.isEmpty else { return eventLine }
        return eventLine + top.map { name, count, views, frame, hint in
            let n = views >= 1000 ? "1000+" : String(views)
            let size = "\(Int(frame.width))x\(Int(frame.height)) at y \(Int(frame.minY))"
            return "\n    top layouts: \(count) in \(n) view\(views == 1 ? "" : "s"), last \(size): \(name)\(hint)"
        }.joined()
    }

    // The main thread's user + system CPU time in µs, 0 if it cannot be read.
    private func mainCPUMicros() -> UInt64 {
        var info = thread_basic_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                thread_info(mainPort, thread_flavor_t(THREAD_BASIC_INFO), $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        let user = UInt64(info.user_time.seconds) * 1_000_000 + UInt64(info.user_time.microseconds)
        let system = UInt64(info.system_time.seconds) * 1_000_000 + UInt64(info.system_time.microseconds)
        return user + system
    }

    private func counters(at time: UInt64) -> Counters {
        return Counters(layouts: layoutCount.load(ordering: .relaxed),
                        hosting: hostingLayoutCount.load(ordering: .relaxed),
                        cpuUs: mainCPUMicros(), at: time)
    }

    // "layouts 12 (3.4/s, hosting 5), main CPU 97%" for the time between a and b.
    private static func activity(from a: Counters, to b: Counters) -> String {
        let wallMs = max(b.at > a.at ? (b.at - a.at) / 1_000_000 : 0, 1)
        let layouts = b.layouts &- a.layouts
        let hosting = b.hosting &- a.hosting
        let rate = String(format: "%.1f", Double(layouts) * 1000 / Double(wallMs))
        return "layouts \(layouts) (\(rate)/s, hosting \(hosting)), main CPU \(cpuPercent(from: a, to: b))%"
    }

    private static func cpuPercent(from a: Counters, to b: Counters) -> UInt64 {
        let wallMs = max(b.at > a.at ? (b.at - a.at) / 1_000_000 : 0, 1)
        let cpuUs = b.cpuUs >= a.cpuUs ? b.cpuUs - a.cpuUs : 0  // 0 when a CPU read failed
        return cpuUs / (wallMs * 10)
    }

    private static func list(_ values: [UInt64]) -> String {
        let shown = values.prefix(120).map(String.init).joined(separator: " ")
        return values.count > 120 ? shown + " ..." : shown
    }

    private func run() {
        var stallStart: UInt64?          // when the current stall's ping was sent
        var nextSampleMs: UInt64 = 1000  // stall age of the next stack sample
        var pingCounters = Counters()    // taken when the outstanding ping was sent
        var stall: StallStats?
        var lastTick = Self.now()
        while true {
            usleep(250_000)
            let now = Self.now()
            let tickGapMs = (now - lastTick) / 1_000_000
            lastTick = now

            lock.lock()
            if tickGapMs > 2000, pendingSince != nil {
                // The whole app was paused (in the background or stopped), not just the main thread.
                pendingSince = now
            }
            let since = pendingSince
            let answered = answeredAt
            if since == nil { pendingSince = now }
            lock.unlock()

            if tickGapMs > 2000 {
                stallStart = nil
                stall = nil
                closeClassStats()
                pingCounters = counters(at: now)
            }

            guard let sentAt = since else {
                // No ping outstanding: the last one was answered. Close a stall and send a new ping.
                if let start = stallStart {
                    let ms = answered > start ? (answered - start) / 1_000_000 : 0
                    var line = "main stall: ended after \(ms) ms"
                    if let s = stall {
                        let end = counters(at: answered > start ? answered : now)
                        line += ", \(Self.activity(from: s.start, to: end)), watchdog late max \(s.maxLateMs) ms"
                        line += "\n    per second layouts: \(Self.list(s.perSecondLayouts))"
                        line += "\n    per second main CPU %: \(Self.list(s.perSecondCPU))"
                    }
                    line += topClasses()
                    closeClassStats()
                    Log.shared.write(line)
                    stallStart = nil
                    stall = nil
                }
                pingCounters = counters(at: now)
                DispatchQueue.main.async { [unowned self] in
                    let t = Self.now()
                    self.lock.lock()
                    self.pendingSince = nil
                    self.answeredAt = t
                    self.lock.unlock()
                }
                continue
            }

            let busyMs = (now - sentAt) / 1_000_000
            guard busyMs >= 1000 else { continue }
            if stallStart == nil {
                stallStart = sentAt
                nextSampleMs = 1000
                stall = StallStats(start: pingCounters, lastSample: pingCounters, lastBucket: pingCounters)
                openClassStats()
            }
            guard var s = stall else { continue }
            if tickGapMs > 250 { s.maxLateMs = max(s.maxLateMs, tickGapMs - 250) }
            if now - s.lastBucket.at >= 1_000_000_000, s.perSecondLayouts.count < 1000 {
                let c = counters(at: now)
                s.perSecondLayouts.append(c.layouts &- s.lastBucket.layouts)
                s.perSecondCPU.append(Self.cpuPercent(from: s.lastBucket, to: c))
                s.lastBucket = c
            }
            if busyMs >= nextSampleMs {
                let c = counters(at: now)
                let stats = "last \(Self.activity(from: s.lastSample, to: c)), watchdog late max \(s.maxLateMs) ms"
                s.lastSample = c
                sample(busyMs: busyMs, stats: stats, top: topClasses())
                switch nextSampleMs {
                case ..<3000: nextSampleMs = 3000
                case ..<10000: nextSampleMs = 10000
                case ..<30000: nextSampleMs = 30000
                default: nextSampleMs += 30000
                }
            }
            stall = s
        }
    }

    private func sample(busyMs: UInt64, stats: String, top: String) {
        guard samplesLeft > 0 else {
            Log.shared.write("main stall: busy \(busyMs) ms, \(stats) (no samples left)\(top)")
            return
        }
        samplesLeft -= 1
        let names = mainStack().map(Self.describe)
        let lines = names.enumerated().map { "    \($0.offset) \($0.element)" }
        var tags: [String] = []
        let text = lines.joined(separator: "\n")
        if text.contains("Accessib") || text.contains("AXRuntime") || text.contains("XCTAutomation") { tags.append("ax") }
        if text.contains("SwiftUI") { tags.append("swiftui") }
        if names.contains(where: { $0.contains("GufyPlayer") && !Self.isEntryFrame($0) }) { tags.append("gufy") }
        let head = "main stall: busy \(busyMs) ms, \(stats), stack has: \(tags.isEmpty ? "-" : tags.joined(separator: ", "))"
        Log.shared.write((lines.isEmpty ? head : head + "\n" + text) + top)
    }

    // Frames that are not Gufy work: the app's entry frames at the bottom of every main-thread stack
    // (C main, the @main type's static main, the Debug dylib stub's entry point) and the watchdog's own
    // layout counter, which sits under every view layout.
    private static func isEntryFrame(_ frame: String) -> Bool {
        return frame.contains(" main + ") || frame.contains("$main")
            || frame.contains("main_executable_dylib_entry_point")
            || frame.contains("gufyWatchdog_")  // the layout counter itself
    }

    // The main thread's return addresses, newest first. Empty when not on arm64 or on error.
    // While main is suspended nothing here may allocate or take a lock (main could hold the malloc lock).
    private func mainStack() -> [UInt] {
        #if arch(arm64)
        let port = mainPort
        guard let mainThread = mainPthread else { return [] }
        let stackTop = UInt(bitPattern: pthread_get_stackaddr_np(mainThread))
        let stackBottom = stackTop - UInt(pthread_get_stacksize_np(mainThread))
        let mask: UInt = 0x0000_7FFF_FFFF_FFFF  // drops pointer-auth bits
        var frames = [UInt](repeating: 0, count: 48)  // allocated before the suspend
        var count = 0
        var state = arm_thread_state64_t()
        var stateCount = mach_msg_type_number_t(
            MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)

        guard thread_suspend(port) == KERN_SUCCESS else { return [] }
        let kr = withUnsafeMutablePointer(to: &state) { ptr in
            ptr.withMemoryRebound(to: natural_t.self, capacity: Int(stateCount)) {
                thread_get_state(port, thread_state_flavor_t(ARM_THREAD_STATE64), $0, &stateCount)
            }
        }
        if kr == KERN_SUCCESS {
            frames.withUnsafeMutableBufferPointer { buf in
                buf[0] = UInt(state.__pc) & mask
                buf[1] = UInt(state.__lr) & mask
                count = 2
                var fp = UInt(state.__fp)
                while count < buf.count, fp >= stackBottom, fp + 16 <= stackTop, fp % 8 == 0 {
                    guard let p = UnsafePointer<UInt>(bitPattern: fp) else { break }
                    let next = p[0]
                    let ret = p[1] & mask
                    if ret == 0 { break }
                    buf[count] = ret
                    count += 1
                    if next <= fp { break }
                    fp = next
                }
            }
        }
        thread_resume(port)
        return Array(frames.prefix(count))
        #else
        return []
        #endif
    }

    private static func describe(_ address: UInt) -> String {
        var info = Dl_info()
        guard let p = UnsafeRawPointer(bitPattern: address), dladdr(p, &info) != 0 else {
            return String(format: "0x%lx", address)
        }
        let image = info.dli_fname.map { (String(cString: $0) as NSString).lastPathComponent } ?? "?"
        let symbol = info.dli_sname.map { String(String(cString: $0).prefix(140)) } ?? "?"
        let offset = info.dli_saddr.map { address &- UInt(bitPattern: $0) } ?? 0
        return "\(image) \(symbol) + \(offset)"
    }
}

// Debug-only: how long Settings takes to open, measured from the tap on the gear button.
// gufy.log lines: "settings: <step> N ms after the tap".
enum SettingsOpenTiming {
    private static var tappedAt: UInt64 = 0  // main thread only

    static func tapped() {
        #if DEBUG
        tappedAt = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        Log.shared.write("settings: gear tapped")
        #endif
    }

    // Logs the step, then logs again when the main thread is next free (roughly the first frame).
    static func mark(_ step: String) {
        #if DEBUG
        guard tappedAt != 0 else { return }
        let start = tappedAt
        let ms = (clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1_000_000
        Log.shared.write("settings: \(step) \(ms) ms after the tap")
        DispatchQueue.main.async {
            let free = (clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1_000_000
            Log.shared.write("settings: main free after \(step), \(free) ms after the tap")
        }
        #endif
    }
}

// Debug-only experiment for the UI test stalls (TODO.md, CI notes). Run 49045554222 caught the main thread
// stuck for 20-39 s inside XCTest's accessibility snapshot code, at the top in os_log mirroring to stderr
// (writev). If stderr is a pipe nobody drains fast, each write blocks. In UI test runs (-FakePlex) this
// points stderr at Documents/stderr.log (CI copies it as app-stderr.log) and logs what stderr was before.
enum StderrToFile {
    static func startForUITests() {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-FakePlex") else { return }
        var before = stat()
        let kind: String
        if fstat(STDERR_FILENO, &before) != 0 {
            kind = "closed"
        } else {
            switch before.st_mode & S_IFMT {
            case S_IFIFO: kind = "pipe"
            case S_IFCHR: kind = "character device"
            case S_IFREG: kind = "file"
            case S_IFSOCK: kind = "socket"
            default: kind = "other"
            }
        }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let path = docs.appendingPathComponent("stderr.log").path
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
        let flags = O_WRONLY | O_CREAT | O_APPEND | (size > 20_000_000 ? O_TRUNC : 0)
        let fd = open(path, flags, 0o644)
        guard fd >= 0 else {
            Log.shared.write("stderr: could not open stderr.log, left as \(kind)")
            return
        }
        dup2(fd, STDERR_FILENO)
        close(fd)
        let env = ProcessInfo.processInfo.environment["OS_ACTIVITY_DT_MODE"] ?? "unset"
        fputs("---- app launch, stderr was a \(kind), OS_ACTIVITY_DT_MODE=\(env)\n", stderr)
        Log.shared.write("stderr: was a \(kind), now goes to stderr.log (OS_ACTIVITY_DT_MODE=\(env))")
        #endif
    }
}

// Debug-only layout counter for the watchdog (installed by MainThreadWatchdog.start via a method swap).
extension UIView {
    @objc fileprivate func gufyWatchdog_layoutSublayers(of layer: CALayer) {
        MainThreadWatchdog.shared.countLayout(self)
        gufyWatchdog_layoutSublayers(of: layer)  // after the swap this name runs UIKit's original
    }
}
