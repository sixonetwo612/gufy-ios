import Foundation

// How the host's phone keeps its queue in step with the party (votes decide). Pure; PartyModel (App) runs it after each look at the
// party and applies the result to PlayerModel's queue.
//
// The host keeps `placed`: party item id -> the queue place id (QueueItem.id) it was put in as. One look goes:
//   1. `changes`: the open party songs not yet placed that this phone has go in (`add`, in party order, put straight after the playing
//      song with PlayQueue.insertNext); placed songs no longer open (taken back, removed by the host, a kicked guest's) come out (`drop`).
//   2. `upcomingOrder`: puts the party's places first, in party order, then the host's own upcoming songs as they were.
//   3. `playing`: when the playing place is a placed party song, the host tells the server it is played and forgets it.
//
// Rules that must always hold (pinned by PartyPlanTests):
// - The playing place is never dropped, even when its party song is no longer open (it was just marked played).
// - Nothing changes when nothing changed: same open list, same queue -> no add, no drop, and `upcomingOrder` returns nil.
// - Only the order of "next up" changes: `upcomingOrder` is a permutation of 0..<upcoming.count (PlayQueue.reorderUpcoming's form), or nil.
// - The host's own songs keep their order among themselves; party songs keep the party's order among themselves.
// - A party song the phone does not have (`has` false) is never added and never blocks the others.
// - A party item is placed at most once: an id in `placed` is never added again.
enum PartyPlan {
    struct Changes: Equatable {
        var add: [PartyItem] = []     // to put in, in party order
        var drop: [Int] = []          // party item ids whose places to take out (sorted ascending)

        var isEmpty: Bool { add.isEmpty && drop.isEmpty }
    }

    // `open`: the party's open items in the server's order. `placed`: party id -> queue place id. `playingPlace`: the queue place
    // playing now (nil when the queue is empty). `has`: whether this phone's library has a Track with that key.
    static func changes(open: [PartyItem], placed: [Int: Int], playingPlace: Int?, has: (String) -> Bool) -> Changes {
        let openIDs = Set(open.map(\.id))
        let add = open.filter { placed[$0.id] == nil && has($0.key) }
        let drop = placed.filter { partyID, place in !openIDs.contains(partyID) && place != playingPlace }.map(\.key).sorted()
        return Changes(add: add, drop: drop)
    }

    // `upcoming`: the queue place ids of "next up", in play order. `partyPlaces`: the queue place ids of the open party songs, in party
    // order (places not in `upcoming` are ignored). Returns the order for PlayQueue.reorderUpcoming (order[i] = the current position of
    // the song that goes to position i), or nil when the order is already right.
    // Example: upcoming [10, 11, 12, 13], party places [13, 11] -> [3, 1, 0, 2] (13, 11, then 10, 12).
    static func upcomingOrder(upcoming: [Int], partyPlaces: [Int]) -> [Int]? {
        let position = Dictionary(upcoming.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<Int>()
        let party = partyPlaces.compactMap { place -> Int? in
            guard let at = position[place], seen.insert(place).inserted else { return nil }
            return at
        }
        let partySet = Set(party)
        let rest = upcoming.indices.filter { !partySet.contains($0) }
        let order = party + rest
        return order == Array(upcoming.indices) ? nil : order
    }

    // The party item id playing now, if the playing place is a placed party song.
    static func playing(playingPlace: Int?, placed: [Int: Int]) -> Int? {
        guard let playingPlace else { return nil }
        return placed.first(where: { $0.value == playingPlace })?.key
    }

    // Every placed party song that has started: the playing one, and the ones already behind it (skipped in under a look's time).
    // Sorted by party id so the reports go out in a steady order.
    static func started(playingPlace: Int?, historyPlaces: Set<Int>, placed: [Int: Int]) -> [Int] {
        placed.filter { _, place in place == playingPlace || historyPlaces.contains(place) }.map(\.key).sorted()
    }

    // Placed party songs whose place is no longer in the queue at all (the host swiped or cleared them): the server must close them.
    static func goneFromQueue(queuePlaces: Set<Int>, placed: [Int: Int]) -> [Int] {
        placed.filter { _, place in !queuePlaces.contains(place) }.map(\.key).sorted()
    }
}
