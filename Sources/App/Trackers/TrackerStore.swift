import SwiftUI
import UIKit

// Batch 9a (B3): everything the tracker pages need: the saved trackers, each tab's songs (read from the
// sheet, kept on disk), the news and the "is it in my library" matcher.
// With -FakePlex it never touches the network: it serves TrackerDemo's fixed data.

// Why a read failed (only used inside this file's helpers).
enum TrackerFetchError: Error {
    case badStatus, tooBig, notCSV
}

// One day of news.
struct TrackerNewsDay: Identifiable {
    var day: Date
    var items: [TrackerNewsItem]
    var id: Date { day }
}

// Small pure helpers, kept apart so tests can check them.
enum TrackerHelp {
    // Whether a download is a web page instead of CSV (Google answers a private sheet with its sign-in page).
    static func looksLikeHTML(_ data: Data) -> Bool {
        if data.isEmpty { return true }
        let head = String(decoding: data.prefix(600), as: UTF8.self).lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return head.hasPrefix("<!doctype") || head.hasPrefix("<html") || head.contains("<html")
    }

    // Whether enough time has passed since `last` (unix seconds, 0 = never).
    static func isDue(last: Double, now: Double, every: Double) -> Bool {
        last <= 0 || now - last >= every || now < last
    }

    // The light refresh runs on Wi-Fi only, never in Low Data Mode.
    static func mayRefresh(_ net: NetworkState) -> Bool {
        net.isOnline && net.onWiFi && !net.isConstrained
    }

    // News items grouped by calendar day, newest day first, newest item first inside a day.
    static func newsByDay(_ items: [TrackerNewsItem], calendar: Calendar = .current) -> [TrackerNewsDay] {
        let sorted = items.sorted { $0.at > $1.at }
        var groups: [TrackerNewsDay] = []
        for item in sorted {
            let day = calendar.startOfDay(for: Date(timeIntervalSince1970: item.at))
            if let last = groups.last, last.day == day {
                groups[groups.count - 1].items.append(item)
            } else {
                groups.append(TrackerNewsDay(day: day, items: [item]))
            }
        }
        return groups
    }

    // The key one tab is stored under in memory.
    static func key(_ sheet: String, _ gid: String) -> String { "\(sheet)|\(gid)" }
}

// Files of the store. Caches for what can be fetched again, Application Support for the news.
enum TrackerDisk {
    // Only letters, digits, '-' and '_' stay, so a sheet id can never make a odd file name.
    static func clean(_ text: String) -> String {
        let kept = text.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }
        return String(kept)
    }

    private static func folder(_ dir: FileManager.SearchPathDirectory) -> URL {
        let base = FileManager.default.urls(for: dir, in: .userDomainMask)[0]
            .appendingPathComponent("trackers", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    static func csvFile(_ sheet: String, _ gid: String) -> URL {
        folder(.cachesDirectory).appendingPathComponent("\(clean(sheet))_\(clean(gid)).csv")
    }

    static func imagesFile(_ sheet: String, _ gid: String) -> URL {
        folder(.cachesDirectory).appendingPathComponent("\(clean(sheet))_\(clean(gid))_images.json")
    }

    static func newsFile(_ sheet: String, _ gid: String) -> URL {
        folder(.applicationSupportDirectory).appendingPathComponent("news_\(clean(sheet))_\(clean(gid)).json")
    }

    // The last saved CSV of a tab and when it was saved.
    static func readCSV(_ sheet: String, _ gid: String) -> (data: Data, date: Date)? {
        let file = csvFile(sheet, gid)
        guard let data = try? Data(contentsOf: file) else { return nil }
        let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        return (data, date ?? .distantPast)
    }

    static func writeCSV(_ data: Data, _ sheet: String, _ gid: String) {
        try? data.write(to: csvFile(sheet, gid), options: .atomic)
    }

    static func readImages(_ sheet: String, _ gid: String) -> [String: String]? {
        guard let data = try? Data(contentsOf: imagesFile(sheet, gid)) else { return nil }
        return try? JSONDecoder().decode([String: String].self, from: data)
    }

    static func writeImages(_ images: [String: String], _ sheet: String, _ gid: String) {
        if let data = try? JSONEncoder().encode(images) { try? data.write(to: imagesFile(sheet, gid), options: .atomic) }
    }

    static func readFeed(_ sheet: String, _ gid: String) -> TrackerNewsFeed {
        guard let data = try? Data(contentsOf: newsFile(sheet, gid)),
              let feed = try? JSONDecoder().decode(TrackerNewsFeed.self, from: data) else { return TrackerNewsFeed() }
        return feed
    }

    static func writeFeed(_ feed: TrackerNewsFeed, _ sheet: String, _ gid: String) {
        if let data = try? JSONEncoder().encode(feed) { try? data.write(to: newsFile(sheet, gid), options: .atomic) }
    }
}

// What one read of a tab gives back.
struct TrackerReadResult {
    var eras: [TrackerEra]
    var feed: TrackerNewsFeed?          // only when the read found news
    var images: [String: String]?       // only when pictures were asked for and found
    var readAt: Date
}

@MainActor
final class TrackerStore: ObservableObject {
    static let shared = TrackerStore()

    // The most a downloaded page or sheet may be.
    nonisolated static let maxBytes = 10 * 1024 * 1024

    // One shared session for every tracker request.
    nonisolated static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 25
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    @Published private(set) var sources: [TrackerSource]
    @Published private(set) var tabEras: [String: [TrackerEra]] = [:]        // by TrackerHelp.key(sheet, gid)
    @Published private(set) var images: [String: [String: String]] = [:]    // era name -> picture address
    @Published private(set) var feeds: [String: TrackerNewsFeed] = [:]
    @Published private(set) var tabLists: [String: [SheetTab]] = [:]         // by sheet id
    @Published private(set) var busy: Set<String> = []                       // keys being read now
    @Published private(set) var failed: Set<String> = []                     // keys whose last read failed

    let isFake: Bool
    private var readAt: [String: Date] = [:]
    private var tabsAsked: Set<String> = []
    private var matchers: [String: TrackerMatcher] = [:]
    private var refreshing = false
    private let network = NetworkWatcher()

    private init() {
        let fake = ProcessInfo.processInfo.arguments.contains("-FakePlex")
        isFake = fake
        if fake {
            sources = [TrackerDemo.source]
            let key = TrackerHelp.key(TrackerDemo.source.sheetID, TrackerDemo.source.eraGid)
            tabEras = [key: TrackerDemo.eras]
            images = [key: [:]]
            feeds = [key: TrackerDemo.feed]
            tabLists = [TrackerDemo.source.sheetID: TrackerDemo.tabs]
        } else {
            sources = TrackerStore.savedSources()
            network.start {}
            // The app has no hook for us, so we wait for "active" ourselves. No timers.
            NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                                   object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshIfDue() }
            }
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)   // let the network watcher hear its first report
                self?.refreshIfDue()
            }
        }
    }

    // MARK: saved trackers

    private static func savedSources() -> [TrackerSource] {
        guard let data = UserDefaults.standard.data(forKey: Batch9Keys.trackers),
              let list = try? JSONDecoder().decode([TrackerSource].self, from: data) else { return TrackerSource.defaults }
        return list
    }

    private func saveSources() {
        guard !isFake else { return }
        if let data = try? JSONEncoder().encode(sources) { UserDefaults.standard.set(data, forKey: Batch9Keys.trackers) }
    }

    func source(_ sheetID: String) -> TrackerSource? { sources.first { $0.sheetID == sheetID } }

    // Adds a tracker from a pasted link. Returns a plain-English problem, or nil when it worked.
    func add(link: String, artist: String) async -> String? {
        guard let sheet = TrackerParse.sheetID(fromLink: link) else {
            return "That is not a Google Sheets link. Open the sheet in a browser, copy its address and paste it here."
        }
        let who = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        if who.isEmpty { return "Type the artist's name, spelled as your library spells it." }
        if source(sheet) != nil { return "That tracker is already in your list." }
        let gid = TrackerParse.gid(fromLink: link) ?? "0"
        var name = "\(who) Tracker"
        if !isFake, let info = await TrackerStore.sheetInfo(sheet: sheet), let title = info.title { name = title }
        sources.append(TrackerSource(sheetID: sheet, artist: who, name: name, eraGid: gid))
        saveSources()
        return nil
    }

    func remove(atOffsets offsets: IndexSet) {
        sources.remove(atOffsets: offsets)
        saveSources()
    }

    // MARK: tabs and eras

    // The tabs to show for a tracker: the sheet's own list, else the known Yeat list, else just its era tab.
    func tabs(for source: TrackerSource) -> [SheetTab] {
        if let list = tabLists[source.sheetID], !list.isEmpty { return list }
        if source.sheetID == TrackerSource.defaults[0].sheetID { return SheetTab.yeatDefaults }
        return [SheetTab(name: "Songs", gid: source.eraGid)]
    }

    func loadTabs(for source: TrackerSource) async {
        if isFake || tabsAsked.contains(source.sheetID) { return }
        tabsAsked.insert(source.sheetID)
        if let info = await TrackerStore.sheetInfo(sheet: source.sheetID), !info.tabs.isEmpty {
            tabLists[source.sheetID] = info.tabs
        } else {
            tabsAsked.remove(source.sheetID)
        }
    }

    func eras(sheet: String, gid: String) -> [TrackerEra] { tabEras[TrackerHelp.key(sheet, gid)] ?? [] }

    // Reads one tab: the saved copy first (so the page fills at once), then the sheet unless the copy is fresh.
    func load(sheet: String, gid: String, withImages: Bool = false, force: Bool = false) async {
        if isFake { return }
        let key = TrackerHelp.key(sheet, gid)
        guard !busy.contains(key) else { return }
        busy.insert(key)
        defer { busy.remove(key) }

        if tabEras[key] == nil {
            let saved = await TrackerStore.readSaved(sheet: sheet, gid: gid)
            if let saved = saved {
                tabEras[key] = saved.eras
                readAt[key] = saved.readAt
                if let pictures = saved.images { images[key] = pictures }
            }
        }
        if feeds[key] == nil { feeds[key] = await TrackerStore.savedFeed(sheet: sheet, gid: gid) }

        if !force, tabEras[key] != nil, let last = readAt[key],
           Date().timeIntervalSince(last) < Batch9Keys.trackerFreshSeconds,
           !(withImages && images[key] == nil) {
            return
        }
        do {
            let result = try await TrackerStore.performRead(sheet: sheet, gid: gid, withImages: withImages)
            tabEras[key] = result.eras
            readAt[key] = result.readAt
            if let feed = result.feed {
                // Keep the seen time if the user opened the news while we were reading.
                var merged = feed
                merged.seenAt = max(feed.seenAt, feeds[key]?.seenAt ?? 0)
                feeds[key] = merged
            }
            if let pictures = result.images { images[key] = pictures }
            failed.remove(key)
        } catch {
            failed.insert(key)
        }
    }

    // Fills in every tracker's era tab from the copy saved on the phone; no network. For pages that only want to
    // read what is already there (the Case booklet). Tabs already in memory are left alone.
    func loadSavedEras() async {
        if isFake { return }
        for source in sources {
            let sheet = source.sheetID, gid = source.eraGid
            let key = TrackerHelp.key(sheet, gid)
            guard tabEras[key] == nil, let saved = await TrackerStore.readSaved(sheet: sheet, gid: gid),
                  tabEras[key] == nil else { continue }   // a full read may have finished meanwhile
            tabEras[key] = saved.eras
            readAt[key] = saved.readAt
            if let pictures = saved.images { images[key] = pictures }
        }
    }

    // MARK: news

    func feed(for source: TrackerSource) -> TrackerNewsFeed {
        feeds[TrackerHelp.key(source.sheetID, source.eraGid)] ?? TrackerNewsFeed()
    }

    func unseenCount(_ source: TrackerSource) -> Int { feed(for: source).unseen.count }

    // Reads the saved news of these trackers (cheap; no network).
    func prepare(_ list: [TrackerSource]) async {
        if isFake { return }
        for source in list {
            let key = TrackerHelp.key(source.sheetID, source.eraGid)
            if feeds[key] == nil { feeds[key] = await TrackerStore.savedFeed(sheet: source.sheetID, gid: source.eraGid) }
        }
    }

    // The user opened the news page: everything found so far is seen.
    func markSeen(_ source: TrackerSource) {
        let key = TrackerHelp.key(source.sheetID, source.eraGid)
        var feed = feeds[key] ?? TrackerNewsFeed()
        feed.seenAt = max(Date().timeIntervalSince1970, feed.items.last?.at ?? 0)
        feeds[key] = feed
        guard !isFake else { return }
        let sheet = source.sheetID, gid = source.eraGid
        let saved = feed
        Task.detached(priority: .utility) { TrackerDisk.writeFeed(saved, sheet, gid) }
    }

    // MARK: background refresh

    // Reads every tracker's era tab, at most every Batch9Keys.trackerBackgroundSeconds, on Wi-Fi only.
    func refreshIfDue() {
        guard !isFake, !refreshing else { return }
        let defaults = UserDefaults.standard
        let now = Date().timeIntervalSince1970
        guard TrackerHelp.isDue(last: defaults.double(forKey: Batch9Keys.trackerLastRefresh),
                                now: now, every: Batch9Keys.trackerBackgroundSeconds) else { return }
        guard TrackerHelp.mayRefresh(network.state) else { return }
        defaults.set(now, forKey: Batch9Keys.trackerLastRefresh)
        refreshing = true
        let list = sources
        Task { @MainActor in
            for source in list { await load(sheet: source.sheetID, gid: source.eraGid, force: true) }
            refreshing = false
        }
    }

    // MARK: matching with the library

    // The matcher for one artist, built once off the main thread and kept until the library changes.
    func matcher(artist: String, stamp: Int, tracks: @escaping () -> [Track]) async -> TrackerMatcher {
        let key = "\(TrackerMatch.fold(artist))|\(stamp)"
        if let found = matchers[key] { return found }
        let all = tracks()
        let built = await TrackerStore.buildMatcher(artist: artist, tracks: all)
        matchers[key] = built
        return built
    }

    nonisolated static func buildMatcher(artist: String, tracks: [Track]) async -> TrackerMatcher {
        TrackerMatcher(artist: artist, tracks: tracks)
    }

    // Song row -> the library song it matches, for every song of these eras that has one.
    nonisolated static func playableRows(eras: [TrackerEra], matcher: TrackerMatcher) async -> [Int: Track] {
        var found: [Int: Track] = [:]
        for era in eras {
            for song in era.songs {
                if let track = matcher.track(for: song.title) { found[song.row] = track }
            }
        }
        return found
    }

    // MARK: network and parsing (all off the main thread)

    nonisolated static func download(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw TrackerFetchError.badStatus
        }
        if response.expectedContentLength > Int64(maxBytes) || data.count > maxBytes { throw TrackerFetchError.tooBig }
        return data
    }

    // A tab's CSV: the export address, else the first-tab address; up to 3 tries with a short wait.
    nonisolated static func fetchCSV(sheet: String, gid: String) async throws -> Data {
        var lastError: Error = TrackerFetchError.notCSV
        for attempt in 0..<3 {
            for url in [TrackerParse.csvURL(sheet: sheet, gid: gid), TrackerParse.gvizURL(sheet: sheet)] {
                do {
                    let data = try await download(url)
                    if !TrackerHelp.looksLikeHTML(data) { return data }
                    lastError = TrackerFetchError.notCSV
                } catch {
                    lastError = error
                }
            }
            if attempt < 2 { try await Task.sleep(nanoseconds: UInt64(attempt + 1) * 700_000_000) }
        }
        throw lastError
    }

    // The sheet's tabs and title, from its htmlview page.
    nonisolated static func sheetInfo(sheet: String) async -> (tabs: [SheetTab], title: String?)? {
        guard let data = try? await download(TrackerParse.htmlviewURL(sheet: sheet)) else { return nil }
        let html = String(decoding: data, as: UTF8.self)
        return (TrackerParse.tabs(fromHTML: html), TrackerParse.sheetTitle(fromHTML: html))
    }

    // The copy saved on disk, parsed.
    nonisolated static func readSaved(sheet: String, gid: String)
        async -> (eras: [TrackerEra], readAt: Date, images: [String: String]?)? {
        guard let saved = TrackerDisk.readCSV(sheet, gid) else { return nil }
        let eras = TrackerParse.eras(from: CSVTable.parse(saved.data))
        return (eras, saved.date, TrackerDisk.readImages(sheet, gid))
    }

    nonisolated static func savedFeed(sheet: String, gid: String) async -> TrackerNewsFeed {
        TrackerDisk.readFeed(sheet, gid)
    }

    // Reads the sheet, finds the news against the copy saved last time, and saves the new copy.
    nonisolated static func performRead(sheet: String, gid: String, withImages: Bool) async throws -> TrackerReadResult {
        let data = try await fetchCSV(sheet: sheet, gid: gid)
        let now = Date()
        let eras = TrackerParse.eras(from: CSVTable.parse(data))

        var newFeed: TrackerNewsFeed?
        // The first read is saved without news; later reads compare with the saved copy.
        if let old = TrackerDisk.readCSV(sheet, gid), old.data != data {
            let oldEras = TrackerParse.eras(from: CSVTable.parse(old.data))
            let items = TrackerNews.diff(old: oldEras, new: eras, at: now.timeIntervalSince1970)
            if !items.isEmpty {
                let merged = TrackerNews.merged(TrackerDisk.readFeed(sheet, gid), adding: items)
                TrackerDisk.writeFeed(merged, sheet, gid)
                newFeed = merged
            }
        }
        TrackerDisk.writeCSV(data, sheet, gid)

        var pictures: [String: String]?
        if withImages, let page = try? await download(TrackerParse.tabPageURL(sheet: sheet, gid: gid)) {
            let found = EraImages.imageURLs(fromHTML: String(decoding: page, as: UTF8.self))
            if !found.isEmpty {
                pictures = found
                TrackerDisk.writeImages(found, sheet, gid)
            }
        }
        return TrackerReadResult(eras: eras, feed: newFeed, images: pictures, readAt: now)
    }
}
