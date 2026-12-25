import Foundation

// How the queue repeats.
enum RepeatMode: String, CaseIterable {
    case off, all, one

    // The button cycles off -> all -> one -> off.
    var cycled: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

// One place in the queue. The same song can sit in the queue twice, so every place has
// its own number (`id`); lists in the screens use it.
struct QueueItem: Identifiable, Equatable {
    let id: Int
    let track: Track
}

// The play queue as plain data (no audio in here, so it is easy to test).
// `items` is the play order, `index` the song playing now. The songs before `index`
// are the history, the songs after it are "next up".
struct PlayQueue {
    private(set) var items: [QueueItem] = []
    private(set) var index = 0
    private(set) var isShuffled = false
    var repeatMode: RepeatMode = .off
    // The order before shuffling, so turning shuffle off puts the songs back.
    private var plainOrder: [QueueItem] = []
    private var nextID = 0

    init() {}

    // A queue of `tracks` that starts at `start`. With `shuffle` the current song stays
    // first and the rest are shuffled.
    // With `smart` the shuffle follows the smart rules (see SmartShuffle) instead of pure chance.
    static func start<R: RandomNumberGenerator>(tracks: [Track], from start: Int, shuffle: Bool,
                                                smart: SmartShuffleContext? = nil,
                                                using generator: inout R) -> PlayQueue {
        var queue = PlayQueue()
        guard tracks.indices.contains(start) else { return queue }
        for track in tracks {
            queue.items.append(QueueItem(id: queue.nextID, track: track))
            queue.nextID += 1
        }
        queue.index = start
        if shuffle { queue.shuffle(smart: smart, using: &generator) }
        return queue
    }

    static func start(tracks: [Track], from start: Int, shuffle: Bool,
                      smart: SmartShuffleContext? = nil) -> PlayQueue {
        var generator = SystemRandomNumberGenerator()
        return PlayQueue.start(tracks: tracks, from: start, shuffle: shuffle, smart: smart, using: &generator)
    }

    // A shuffled queue that plays `tracks` in the order given: `order` holds indices into `tracks`. Places
    // missing from `order` (or repeated) are dropped from it, and tracks it leaves out follow at the end, so
    // every song plays. Turning shuffle off later goes back to the order of `tracks`.
    static func start(tracks: [Track], order: [Int]) -> PlayQueue {
        var queue = PlayQueue()
        guard !tracks.isEmpty else { return queue }
        var plain: [QueueItem] = []
        for track in tracks {
            plain.append(QueueItem(id: queue.nextID, track: track))
            queue.nextID += 1
        }
        var used = Set<Int>()
        var played: [QueueItem] = []
        for place in order where plain.indices.contains(place) && !used.contains(place) {
            used.insert(place)
            played.append(plain[place])
        }
        for place in plain.indices where !used.contains(place) { played.append(plain[place]) }
        queue.plainOrder = plain
        queue.items = played
        queue.index = 0
        queue.isShuffled = true
        return queue
    }

    // A queue brought back from a saved copy (after the app was closed). Shuffled queues keep
    // their order; turning shuffle off later puts the songs back in the order they have now.
    static func restored(tracks: [Track], index: Int, shuffled: Bool, repeatMode: RepeatMode) -> PlayQueue {
        var queue = PlayQueue()
        guard tracks.indices.contains(index) else { return queue }
        for track in tracks {
            queue.items.append(QueueItem(id: queue.nextID, track: track))
            queue.nextID += 1
        }
        queue.index = index
        queue.isShuffled = shuffled
        queue.repeatMode = repeatMode
        if shuffled { queue.plainOrder = queue.items }
        return queue
    }

    // MARK: reading

    var isEmpty: Bool { items.isEmpty }
    var current: QueueItem? { items.indices.contains(index) ? items[index] : nil }
    // Songs already played (oldest first).
    var history: [QueueItem] { items.isEmpty ? [] : Array(items[..<index]) }
    // Songs still to come, in order.
    var upcoming: [QueueItem] { items.isEmpty ? [] : Array(items[(index + 1)...]) }

    // What plays after the current song ends by itself (nil at the end with repeat off).
    func itemAfterEnd() -> QueueItem? {
        guard let current = current else { return nil }
        if repeatMode == .one { return current }
        if index + 1 < items.count { return items[index + 1] }
        if repeatMode == .all { return items[0] }
        return nil
    }

    // Whether the "next" button has somewhere to go.
    var canGoNext: Bool {
        guard current != nil else { return false }
        return index + 1 < items.count || repeatMode == .all
    }

    // The next few songs after the current one, for fetching ahead (follows repeat).
    func songsToFetch(count: Int) -> [Track] {
        guard current != nil, count > 0 else { return [] }
        var result: [Track] = []
        var at = index
        while result.count < count {
            if repeatMode == .one { break }
            at += 1
            if at >= items.count {
                if repeatMode == .all { at = 0 } else { break }
            }
            if at == index { break }
            result.append(items[at].track)
        }
        return result
    }

    // MARK: moving along

    // The song ended by itself. Repeat one stays put; otherwise the same as `next`.
    // False when the queue is finished.
    @discardableResult
    mutating func advanceAfterEnd() -> Bool {
        if repeatMode == .one, current != nil { return true }
        return next()
    }

    // The next button. False when there is no next song.
    @discardableResult
    mutating func next() -> Bool {
        guard current != nil else { return false }
        if index + 1 < items.count {
            index += 1
            return true
        }
        if repeatMode == .all {
            index = 0
            return true
        }
        return false
    }

    // The previous button (the player restarts the song instead when it is well in).
    // At the very start it stays put, or wraps round with repeat all.
    @discardableResult
    mutating func previous() -> Bool {
        guard current != nil else { return false }
        if index > 0 {
            index -= 1
            return true
        }
        if repeatMode == .all, items.count > 1 {
            index = items.count - 1
            return true
        }
        return false
    }

    // Jump to a place in the queue (history or next up).
    @discardableResult
    mutating func jump(toID id: Int) -> Bool {
        guard let found = items.firstIndex(where: { $0.id == id }) else { return false }
        index = found
        return true
    }

    // MARK: shuffle

    // Turn shuffle on or off. The current song keeps playing either way.
    mutating func setShuffle(_ on: Bool, smart: SmartShuffleContext? = nil) {
        var generator = SystemRandomNumberGenerator()
        setShuffle(on, smart: smart, using: &generator)
    }

    mutating func setShuffle<R: RandomNumberGenerator>(_ on: Bool, smart: SmartShuffleContext? = nil,
                                                       using generator: inout R) {
        guard on != isShuffled else { return }
        if on {
            shuffle(smart: smart, using: &generator)
        } else {
            unshuffle()
        }
    }

    // The current song goes first, everything else after it in random order.
    private mutating func shuffle<R: RandomNumberGenerator>(smart: SmartShuffleContext?, using generator: inout R) {
        guard let current = current else {
            isShuffled = true
            return
        }
        plainOrder = items
        if let smart = smart {
            let entries = items.map { ShuffleEntry(key: $0.track.key, artist: $0.track.artist, album: $0.track.albumKey) }
            items = SmartShuffle.order(entries, first: index, context: smart).map { items[$0] }
        } else {
            var rest = items
            rest.remove(at: index)
            rest.shuffle(using: &generator)
            items = [current] + rest
        }
        index = 0
        isShuffled = true
    }

    // Back to the old order. Songs removed since are gone; the current song stays current.
    private mutating func unshuffle() {
        let currentID = current?.id
        let present = Set(items.map { $0.id })
        let restored = plainOrder.filter { present.contains($0.id) }
        items = restored
        plainOrder = []
        isShuffled = false
        index = restored.firstIndex(where: { $0.id == currentID }) ?? 0
    }

    // MARK: editing "next up"

    // Drag songs inside "next up". Offsets count from the first next-up song, and
    // follow SwiftUI's onMove: `destination` is a place in the list before the move.
    mutating func moveUpcoming(fromOffsets source: IndexSet, toOffset destination: Int) {
        var list = upcoming
        let moving = source.sorted().filter { list.indices.contains($0) }.map { list[$0] }
        guard !moving.isEmpty else { return }
        let before = source.filter { $0 < destination }.count
        for place in source.sorted().reversed() where list.indices.contains(place) {
            list.remove(at: place)
        }
        let target = max(0, min(list.count, destination - before))
        list.insert(contentsOf: moving, at: target)
        items.replaceSubrange((index + 1)..., with: list)
    }

    // Puts "next up" in a new order. `order[i]` is the place (counting from the first next-up song) of the
    // song that goes to position i, so [2, 0, 1] puts the third song first. It must use every place exactly
    // once; anything else is ignored. Only the play order changes: the current song, the played songs, the
    // shuffle state and the order shuffle would go back to stay as they were. True when the order changed.
    @discardableResult
    mutating func reorderUpcoming(_ order: [Int]) -> Bool {
        let list = upcoming
        guard order.count == list.count, Set(order) == Set(0..<list.count) else { return false }
        guard order != Array(0..<list.count) else { return false }
        items.replaceSubrange((index + 1)..., with: order.map { list[$0] })
        return true
    }

    // Take songs out of "next up". The current song cannot be removed this way.
    mutating func removeUpcoming(atOffsets offsets: IndexSet) {
        let list = upcoming
        let gone = Set(offsets.filter { list.indices.contains($0) }.map { list[$0].id })
        guard !gone.isEmpty else { return }
        items.removeAll { gone.contains($0.id) }
        plainOrder.removeAll { gone.contains($0.id) }
    }

    // MARK: adding and taking out ("Play next", "Play last")

    // Puts songs straight after the current one, in the order given. This is the play order,
    // so it also works while shuffled (and turning shuffle off keeps them). Each gets a new id.
    // With an empty queue they simply become the queue. Returns the new ids.
    @discardableResult
    mutating func insertNext(_ tracks: [Track]) -> [Int] {
        let added = makeItems(tracks)
        guard !added.isEmpty else { return [] }
        if items.isEmpty {
            items = added
            index = 0
            return added.map { $0.id }
        }
        items.insert(contentsOf: added, at: index + 1)
        if isShuffled {
            // The old order gets them after the current song too.
            let at = plainOrder.firstIndex(where: { $0.id == current?.id }).map { $0 + 1 } ?? plainOrder.count
            plainOrder.insert(contentsOf: added, at: at)
        }
        return added.map { $0.id }
    }

    // Puts songs at the end of the queue, in the order given. Returns the new ids.
    @discardableResult
    mutating func append(_ tracks: [Track]) -> [Int] {
        let added = makeItems(tracks)
        guard !added.isEmpty else { return [] }
        items.append(contentsOf: added)
        if isShuffled { plainOrder.append(contentsOf: added) }
        return added.map { $0.id }
    }

    // Takes these places out of the queue (history or next up). The current song is never removed.
    // Returns how many were taken out.
    @discardableResult
    mutating func remove(ids: [Int]) -> Int {
        var gone = Set(ids)
        if let currentID = current?.id { gone.remove(currentID) }
        guard !gone.isEmpty else { return 0 }
        let before = items.count
        // Removing songs before the current one moves its place up.
        let removedBefore = items[..<min(index, items.count)].filter { gone.contains($0.id) }.count
        items.removeAll { gone.contains($0.id) }
        plainOrder.removeAll { gone.contains($0.id) }
        index = max(0, index - removedBefore)
        return before - items.count
    }

    private mutating func makeItems(_ tracks: [Track]) -> [QueueItem] {
        var made: [QueueItem] = []
        for track in tracks {
            made.append(QueueItem(id: nextID, track: track))
            nextID += 1
        }
        return made
    }
}
