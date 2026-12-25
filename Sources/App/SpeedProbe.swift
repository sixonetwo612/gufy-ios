import Combine
import Darwin
import SwiftUI
import UIKit

// Measures the app's speed. It exists only when the app is launched with -FakePlex -SpeedRun <scenario>
// (UITests/SpeedMeasureUITests.swift); without those arguments nothing here runs.
// Scenarios: prepare, cleanup, launch, scroll-albums, scroll-artists, scroll-home, scroll-look-<look>,
// refresh, search. The result goes to gufy.log ("SPEED {json}"), to a tiny label on screen
// ("speedResult") and a Darwin notification says it is ready. No UI query may happen before that,
// because XCUITest answers queries on the app's main thread.
@MainActor
final class SpeedProbe: NSObject, ObservableObject {
    nonisolated static let scenario: String? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-FakePlex"), let at = arguments.firstIndex(of: "-SpeedRun"),
              at + 1 < arguments.count else { return nil }
        return arguments[at + 1]
    }()
    nonisolated static var isOn: Bool { scenario != nil }
    // Where the big library is saved.
    nonisolated static var folder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("speed", isDirectory: true)
    }
    // The tab the app opens on (nil = the usual one).
    nonisolated static var startTab: MainTab? {
        switch scenario {
        case "scroll-albums": return .albums
        case "scroll-artists": return .artists
        case "search": return .search
        default: return nil
        }
    }
    private(set) static var shared: SpeedProbe?

    static func startIfAsked() {
        guard isOn, shared == nil else { return }
        shared = SpeedProbe()
    }

    @Published private(set) var result = ""
    let typing = PassthroughSubject<String, Never>()   // the search scenario types through this
    weak var model: AppModel?
    var coverReads = 0      // covers read from disk
    var coverMisses = 0     // covers that were not on disk (must stay 0)

    // MARK: clocks

    private static func now() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e6 }   // ms
    private static func threadCPU() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6 }   // ms

    // When iOS started this process, in seconds since 1970.
    private static func processStart() -> Double {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return 0 }
        let time = info.kp_proc.p_un.__p_starttime
        return Double(time.tv_sec) + Double(time.tv_usec) / 1e6
    }

    private var marks: [String: Double] = [:]   // ms since the process started
    private let started = SpeedProbe.processStart()

    func mark(_ name: String) { marks[name] = (Date().timeIntervalSince1970 - started) * 1000 }

    // MARK: main-thread busy stretches

    private var segment: (wall: Double, cpu: Double)?
    private var recent: [(end: Double, ms: Double)] = []   // for "has it been quiet?"
    private var longestWall = 0.0, longestCPU = 0.0
    private var over50 = 0.0, over250 = 0.0
    private var cpuAtStart = 0.0

    private override init() {
        super.init()
        mark("initStart")
        cpuAtStart = SpeedProbe.threadCPU()
        openSegment()   // launch is busy before the run loop ever wakes
        // A busy stretch runs from the run loop waking to it going back to sleep. First and last in
        // line, so Core Animation's screen update is inside it.
        let wake = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, CFIndex.min) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.openSegment() }
        }
        let sleep = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, CFIndex.max) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.closeSegment() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), wake, .commonModes)
        CFRunLoopAddObserver(CFRunLoopGetMain(), sleep, .commonModes)
    }

    private func openSegment() { segment = (SpeedProbe.now(), SpeedProbe.threadCPU()) }

    private func closeSegment() {
        guard let open = segment else { return }
        segment = nil
        let end = SpeedProbe.now()
        let wall = end - open.wall
        longestWall = max(longestWall, wall)
        longestCPU = max(longestCPU, SpeedProbe.threadCPU() - open.cpu)
        if wall > 50 { over50 += 1 }
        if wall > 250 { over250 += 1 }
        recent.append((end, wall))
        if recent.count > 400 { recent.removeFirst(200) }
    }

    // Waits until the main thread has been quiet for 1.5 s (no stretch over 50 ms and under 20 %
    // busy), at most 20 s. Returns how long that took.
    @discardableResult
    private func settle() async -> Double {
        let from = SpeedProbe.now()
        while SpeedProbe.now() - from < 20_000 {
            await pause(100)
            let cutoff = SpeedProbe.now() - 1_500
            guard cutoff >= from else { continue }
            let window = recent.filter { $0.end >= cutoff }
            if !window.contains(where: { $0.ms > 50 }) && window.reduce(0, { $0 + $1.ms }) < 300 { break }
        }
        return SpeedProbe.now() - from
    }

    private func pause(_ ms: Int) async { try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000) }

    // MARK: frames

    private var link: CADisplayLink?
    private var lastFrame: CFTimeInterval?
    private var firstFrameAt: CFTimeInterval = 0
    private var hitch = 0.0, longestFrame = 0.0
    private var onFrame: (() -> Void)?

    private func startLink() {
        link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link?.add(to: .main, forMode: .common)
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
        onFrame = nil
    }

    @objc private func frame(_ link: CADisplayLink) {
        if let last = lastFrame {
            let interval = link.timestamp - last
            hitch += max(0, interval - (link.targetTimestamp - link.timestamp)) * 1000
            longestFrame = max(longestFrame, interval * 1000)
        } else {
            firstFrameAt = link.timestamp
        }
        lastFrame = link.timestamp
        onFrame?()
    }

    // MARK: one measured run

    private func begin() {
        longestWall = 0; longestCPU = 0; over50 = 0; over250 = 0
        hitch = 0; longestFrame = 0; lastFrame = nil
        openSegment()
        cpuAtStart = SpeedProbe.threadCPU()
        startLink()
    }

    private func busyNumbers() -> [String: Double] {
        return ["longestWallMs": longestWall, "longestCpuMs": longestCPU, "over50": over50, "over250": over250,
                "mainCpuMs": SpeedProbe.threadCPU() - cpuAtStart]
    }

    private func end() -> [String: Double] {
        closeSegment()
        var numbers = busyNumbers()
        let seconds = (lastFrame ?? firstFrameAt) - firstFrameAt
        numbers["seconds"] = seconds
        numbers["hitchMsPerS"] = seconds > 0 ? hitch / seconds : 0
        numbers["longestFrameMs"] = longestFrame
        stopLink()
        openSegment()
        return numbers
    }

    // MARK: first frame

    private var appeared = false

    // The root view is on screen: its second display tick counts as the first frame.
    func rootAppeared() {
        guard !appeared else { return }
        appeared = true
        var ticks = 0
        startLink()
        onFrame = { [weak self] in
            ticks += 1
            guard ticks == 2, let self = self else { return }
            self.mark("firstFrame")
            self.stopLink()
            Task { await self.runScenario() }
        }
    }

    // MARK: scenarios

    private func runScenario() async {
        guard let scenario = SpeedProbe.scenario else { return }
        Log.shared.write("SPEED start \(scenario)")
        var runs: [[String: Double]] = []
        var extra: [String: Any] = [:]
        switch scenario {
        case "prepare", "cleanup":
            let speed = SpeedProbe.folder
            let covers = CoverStore.shared.folder
            let from = SpeedProbe.now()
            if scenario == "prepare" {
                extra["wrote"] = await Task.detached { SpeedPrepare.run(speedFolder: speed, coverFolder: covers) }.value
            } else {
                await Task.detached { SpeedPrepare.cleanUp(speedFolder: speed, coverFolder: covers) }.value
            }
            extra["ms"] = SpeedProbe.now() - from
        case "launch":
            extra["settleMs"] = await settle()
            var numbers = busyNumbers()
            numbers["processToInitMs"] = marks["initStart"] ?? 0
            numbers["processToAppModelMs"] = marks["appModel"] ?? 0
            numbers["processToInitEndMs"] = marks["initEnd"] ?? 0
            numbers["processToFirstFrameMs"] = marks["firstFrame"] ?? 0
            numbers["ownMs"] = (marks["firstFrame"] ?? 0) - (marks["initStart"] ?? 0)
            runs = [numbers]
        case "refresh":
            extra["settleMs"] = await settle()
            let library = await Task.detached { SpeedLibrary.make() }.value
            for _ in 0..<3 {
                await settle()
                begin()
                let from = SpeedProbe.now()
                let cpu = SpeedProbe.threadCPU()
                await model?.adopt(library).value     // until the new library is on its way to the screen
                let adopt = SpeedProbe.now() - from
                let adoptCPU = SpeedProbe.threadCPU() - cpu
                await settle()      // the screens redraw after adopt returns
                var numbers = end()
                numbers["adoptMs"] = adopt
                numbers["adoptCpuMs"] = adoptCPU
                runs.append(numbers)
            }
        case "search":
            extra["settleMs"] = await settle()
            for _ in 0..<3 { runs.append(await searchRun()) }
            extra["found"] = found
        default:
            guard scenario.hasPrefix("scroll-") else { break }
            extra["settleMs"] = await settle()
            extra["skin"] = LookStore.shared.skin(forEra: nil).rawValue
            for _ in 0..<3 {
                CoverStore.shared.trimMemory()
                let scroll = SpeedProbe.mainScrollView()
                scroll?.setContentOffset(CGPoint(x: scroll?.contentOffset.x ?? 0,
                                                 y: -(scroll?.adjustedContentInset.top ?? 0)), animated: false)
                await settle()
                runs.append(await scrollRun(scroll))
                if let scroll = scroll {
                    extra["scrollView"] = "\(type(of: scroll))"
                    extra["viewHeight"] = Double(scroll.bounds.height)
                    extra["contentHeight"] = Double(scroll.contentSize.height)
                } else {
                    extra["scrollView"] = "none"
                }
            }
        }
        finish(scenario, runs: runs, extra: extra)
    }

    // The largest vertical scroll view on screen.
    private static func mainScrollView() -> UIScrollView? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
        guard let window = windows.first(where: { $0.isKeyWindow }) else { return nil }
        var best: UIScrollView?
        var bestArea: CGFloat = 0
        func walk(_ view: UIView) {
            if view.isHidden || view.alpha < 0.01 { return }
            if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.height + 1 {
                let seen = scroll.convert(scroll.bounds, to: window).intersection(window.bounds)
                let area = seen.isNull ? 0 : seen.width * seen.height
                if area > bestArea { best = scroll; bestArea = area }
            }
            view.subviews.forEach(walk)
        }
        walk(window)
        return best
    }

    // 600 display ticks of 40 pt each, turning round at the ends (fixed work, not fixed time).
    // Gives up after 20 s, so a slow look still fits one test; "ticks" then shows how far it got.
    private func scrollRun(_ scroll: UIScrollView?) async -> [String: Double] {
        var ticks = 0
        var moved = 0.0
        var direction: CGFloat = 1
        let from = SpeedProbe.now()
        begin()
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            onFrame = { [weak self] in
                if ticks >= 600 || SpeedProbe.now() - from > 20_000 {
                    self?.onFrame = nil
                    done.resume()
                    return
                }
                ticks += 1
                guard let scroll = scroll else { return }
                let top = -scroll.adjustedContentInset.top
                let bottom = max(top, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
                let before = scroll.contentOffset.y
                var y = before + 40 * direction
                if y >= bottom { y = bottom; direction = -1 }
                if y <= top { y = top; direction = 1 }
                scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: y), animated: false)
                moved += Double(abs(scroll.contentOffset.y - before))
            }
        }
        var numbers = end()
        numbers["ticks"] = Double(ticks)
        numbers["movedPt"] = moved
        return numbers
    }

    private var shownFor = ""          // the search text the screen last showed results for
    private var shownAt = 0.0
    private var found: [String: Int] = [:]

    // Called by SearchView when a search's results are on screen.
    func searchShown(_ text: String, songs: Int, albums: Int, artists: Int, lyrics: Int) {
        shownFor = text
        shownAt = SpeedProbe.now()
        found = ["songs": songs, "albums": albums, "artists": artists, "lyrics": lyrics]
    }

    // Types "midnight" one letter every 150 ms and waits for the results.
    private func searchRun() async -> [String: Double] {
        typing.send("")
        await settle()
        shownFor = ""
        let word = "midnight"
        begin()
        for length in 1...word.count {
            typing.send(String(word.prefix(length)))
            if length < word.count { await pause(150) }
        }
        let lastKey = SpeedProbe.now()
        while shownFor != word && SpeedProbe.now() - lastKey < 30_000 { await pause(20) }
        let waited = shownFor == word ? shownAt - lastKey : -1
        await settle()
        var numbers = end()
        numbers["resultsMs"] = waited
        return numbers
    }

    // MARK: result

    private func finish(_ scenario: String, runs: [[String: Double]], extra: [String: Any]) {
        var json = extra
        json["scenario"] = scenario
        json["albums"] = model?.index.albums.count ?? 0
        json["coverReads"] = coverReads
        json["coverMisses"] = coverMisses
        #if DEBUG
        json["config"] = "Debug"
        #else
        json["config"] = "Release"
        #endif
        func rounded(_ value: Double) -> Double { (value * 10).rounded() / 10 }
        var median: [String: Double] = [:]
        for key in (runs.first ?? [:]).keys {
            let values = runs.compactMap { $0[key] }.sorted()
            median[key] = rounded(values[values.count / 2])
        }
        json["median"] = median
        json["runs"] = runs.map { $0.mapValues(rounded) }
        let data = (try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])) ?? Data()
        let text = String(decoding: data, as: UTF8.self)
        Log.shared.write("SPEED \(text)")
        result = text
        // A moment later, so the label holds the text before the test looks for it.
        Task {
            await pause(300)
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                                 CFNotificationName("xyz.gufy.speed.done" as CFString), nil, nil, true)
        }
    }
}

// The tiny on-screen element with the result. Draws nothing without -SpeedRun.
struct SpeedResultLabel: View {
    var body: some View {
        if let probe = SpeedProbe.shared { Content(probe: probe) }
    }

    private struct Content: View {
        @ObservedObject var probe: SpeedProbe
        var body: some View {
            Text("speed")
                .font(.system(size: 2))
                .opacity(0.02)
                .allowsHitTesting(false)
                .accessibilityLabel(probe.result)
                .accessibilityIdentifier("speedResult")
                .onAppear { probe.rootAppeared() }
        }
    }
}

// Lets the search scenario type into the search field. Does nothing without -SpeedRun.
struct SpeedTyping: ViewModifier {
    @Binding var query: String

    func body(content: Content) -> some View {
        if let probe = SpeedProbe.shared {
            content.onReceive(probe.typing) { query = $0 }
        } else {
            content
        }
    }
}
