import Foundation
import Darwin

// Debug-only diagnostics for the CI "UI query never answers right after Settings opens" stalls
// (TODO.md, CI notes). A background thread checks every 250 ms that the main thread still answers.
// When the main thread stays busy for over 1 s, gufy.log gets lines like
//   main stall: busy 3000 ms, stack has: ax, swiftui
//       0 SwiftUI <symbol> + 120
// at 1, 3, 10 and 30 s into the stall and then every 30 s, plus "main stall: ended after N ms".
// XCUITest's element queries are answered on the app's main thread (Apple's accessibility snapshot),
// so the stack tells whether Gufy/SwiftUI work or Apple's accessibility code was busy.
// No stall lines while a UI query hangs means the app was idle and the wait is outside the app.
final class MainThreadWatchdog {
    static let shared = MainThreadWatchdog()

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

    private func run() {
        var stallStart: UInt64?          // when the current stall's ping was sent
        var nextSampleMs: UInt64 = 1000  // stall age of the next stack sample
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

            if tickGapMs > 2000 { stallStart = nil }

            guard let sentAt = since else {
                // No ping outstanding: the last one was answered. Close a stall and send a new ping.
                if let start = stallStart {
                    let ms = answered > start ? (answered - start) / 1_000_000 : 0
                    Log.shared.write("main stall: ended after \(ms) ms")
                    stallStart = nil
                }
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
            }
            if busyMs >= nextSampleMs {
                sample(busyMs: busyMs)
                switch nextSampleMs {
                case ..<3000: nextSampleMs = 3000
                case ..<10000: nextSampleMs = 10000
                case ..<30000: nextSampleMs = 30000
                default: nextSampleMs += 30000
                }
            }
        }
    }

    private func sample(busyMs: UInt64) {
        guard samplesLeft > 0 else {
            Log.shared.write("main stall: busy \(busyMs) ms (no samples left)")
            return
        }
        samplesLeft -= 1
        let frames = mainStack()
        let lines = frames.enumerated().map { "    \($0.offset) \(Self.describe($0.element))" }
        var tags: [String] = []
        let text = lines.joined(separator: "\n")
        if text.contains("Accessib") || text.contains("AXRuntime") || text.contains("XCTAutomation") { tags.append("ax") }
        if text.contains("SwiftUI") { tags.append("swiftui") }
        if text.contains("GufyPlayer") { tags.append("gufy") }
        let head = "main stall: busy \(busyMs) ms, stack has: \(tags.isEmpty ? "-" : tags.joined(separator: ", "))"
        Log.shared.write(lines.isEmpty ? head : head + "\n" + text)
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
