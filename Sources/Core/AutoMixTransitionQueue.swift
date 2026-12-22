import Foundation

// One transition event waiting for the server. `dirty` means the server has not seen the latest
// version; `revision` goes up with every change so a change made during a send is not lost.
struct QueuedTransition: Codable, Equatable {
    var event: AutoMixTransition
    var dirty: Bool
    var revision: Int
}

// The transition events waiting for the server, kept in one JSON file so a closed app loses nothing.
// An event is sent when made (pending) and again when its outcome is known; the server keeps the first
// values of everything except outcome, thumb, skip_after and no_learn.
final class AutoMixTransitionQueue: @unchecked Sendable {
    static let mostKept = 2000
    static let batchSize = 200
    static let oldestSeconds = AutoMixTransition.oldestSeconds - 3_600     // 30 days minus 1 hour
    static let pendingKeptSeconds = 86_400                                 // a clean pending event goes after 1 day

    private let file: URL?
    private let now: () -> Date
    private let lock = NSLock()
    private var items: [QueuedTransition] = []

    // `file` nil keeps everything in memory only (the demo and some tests).
    init(file: URL?, now: @escaping () -> Date = { Date() }) {
        self.file = file
        self.now = now
        if let file = file, let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([QueuedTransition].self, from: data) {
            items = saved
        }
    }

    static func defaultFile() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("gufy-transitions.json")
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return items.count
    }

    // A new id is added (dirty). A known id only takes the fields the server lets a resend change.
    func add(_ event: AutoMixTransition) {
        lock.lock()
        defer { lock.unlock() }
        if let at = items.firstIndex(where: { $0.event.id == event.id }) {
            change(at) { saved in
                saved.thumb = event.thumb
                saved.skipAfter = event.skipAfter
                saved.noLearn = event.noLearn
                if event.outcome != .pending || saved.outcome == .pending { saved.outcome = event.outcome }
                if !saved.outcome.isSkip { saved.skipAfter = nil }
            }
        } else {
            items.append(QueuedTransition(event: event, dirty: true, revision: 0))
            if items.count > Self.mostKept { dropOldest(items.count - Self.mostKept) }
        }
        save()
    }

    // Sets the outcome. False when the id is unknown. A known outcome never goes back to pending.
    @discardableResult
    func resolve(id: String, outcome: TransitionOutcome, skipAfter: Double?) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let at = items.firstIndex(where: { $0.event.id == id }) else { return false }
        change(at) { saved in
            if outcome != .pending || saved.outcome == .pending { saved.outcome = outcome }
            saved.skipAfter = saved.outcome.isSkip ? skipAfter : nil
        }
        save()
        return true
    }

    // Sets the thumb (1 or -1). False when the id is unknown.
    @discardableResult
    func setThumb(id: String, thumb: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let at = items.firstIndex(where: { $0.event.id == id }) else { return false }
        change(at) { $0.thumb = thumb }
        save()
        return true
    }

    // The events to send now: only dirty ones, oldest first, at most one batch. First throws away
    // events that are too old for the server or that it would refuse.
    func nextBatch() -> [(event: AutoMixTransition, revision: Int)] {
        lock.lock()
        defer { lock.unlock() }
        let nowSeconds = Int(now().timeIntervalSince1970)
        let cutoff = nowSeconds - Self.oldestSeconds
        let pendingCutoff = nowSeconds - Self.pendingKeptSeconds
        let kept = items.filter {
            $0.event.at >= cutoff && $0.event.isValid(now: nowSeconds)
                && !(!$0.dirty && $0.event.outcome == .pending && $0.event.at < pendingCutoff)
        }
        if kept.count != items.count {
            items = kept
            save()
        }
        let dirty = items.filter { $0.dirty }.sorted { $0.event.at < $1.event.at }
        return dirty.prefix(Self.batchSize).map { (event: $0.event, revision: $0.revision) }
    }

    // The server took these. Only entries unchanged since they were read become clean;
    // a clean entry with a known outcome is finished and removed.
    func markSent(_ sent: [(id: String, revision: Int)]) {
        lock.lock()
        defer { lock.unlock() }
        var finished = Set<String>()
        for one in sent {
            guard let at = items.firstIndex(where: { $0.event.id == one.id }),
                  items[at].revision == one.revision else { continue }
            items[at].dirty = false
            if items[at].event.outcome != .pending { finished.insert(one.id) }
        }
        items.removeAll { finished.contains($0.event.id) }
        // Housekeeping: a clean pending event that never got an outcome is forgotten after a day.
        let cutoff = Int(now().timeIntervalSince1970) - Self.pendingKeptSeconds
        items.removeAll { !$0.dirty && $0.event.outcome == .pending && $0.event.at < cutoff }
        save()
    }

    // Takes out events the server refused for good.
    func remove(ids: [String]) {
        lock.lock()
        defer { lock.unlock() }
        let gone = Set(ids)
        items.removeAll { gone.contains($0.event.id) }
        save()
    }

    func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        items = []
        save()
    }

    // Called with the lock held.
    private func change(_ at: Int, _ edit: (inout AutoMixTransition) -> Void) {
        edit(&items[at].event)
        items[at].revision += 1
        items[at].dirty = true
    }

    // Called with the lock held. Oldest `at` go first.
    private func dropOldest(_ number: Int) {
        let order = items.enumerated().sorted { $0.element.event.at < $1.element.event.at }
        let gone = Set(order.prefix(number).map { $0.element.event.id })
        items.removeAll { gone.contains($0.event.id) }
    }

    // Called with the lock held.
    private func save() {
        guard let file = file else { return }
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: file, options: .atomic)
        }
    }
}
