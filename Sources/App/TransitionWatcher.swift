import Foundation

// A song as far as naming it to the server goes: where its file is (if on disk) and the name the
// hash book remembers it by.
struct TransitionSong {
    let identity: String
    let file: URL?
    let isOriginal: Bool
}

// Makes one AutoMix transition event at each natural song change, follows the song it led into,
// and sends the event again when the listener's behaviour tells how it went (outcome, thumb).
// Only one transition is followed at a time; a new one replaces it. Hashing runs off the main thread.
@MainActor
final class TransitionWatcher {
    // What was learnt before the event itself was ready to send (the hashes take a moment).
    private struct Early {
        var outcome: TransitionOutcome = .pending
        var skipAfter: Double?
        var thumb = false
    }

    private struct Tracked {
        let id: String
        let nextKey: String        // Plex key of the song the transition led into
        let end: Double            // seconds into that song when the transition finished
        var recorded = false       // the event is queued (and being sent)
    }

    var hashes: HashBook?
    private var tracked: Tracked?
    private var early: [String: Early] = [:]

    // A transition just happened. `make` gets the two hashes and the event id, and builds the event
    // (nil when it cannot be valid). Nothing happens when signed out or the hashes are unknown.
    func began(nextKey: String, end: Double, songs: @escaping () -> (out: TransitionSong, into: TransitionSong),
               make: @escaping (_ from: String, _ to: String, _ id: String) -> AutoMixTransition?) {
        guard let account = AppServices.account, account.canRecordTransitions, let book = hashes else {
            tracked = nil
            return
        }
        let id = UUID().uuidString.lowercased()
        tracked = Tracked(id: id, nextKey: nextKey, end: end)
        early[id] = Early()
        Task { [weak self] in
            // Looking up the files is done a moment later, off the busy song-change moment.
            let pair = songs()
            let from = await Self.hash(of: pair.out, in: book)
            let to = await Self.hash(of: pair.into, in: book)
            self?.finish(id: id, from: from, to: to, make: make)
        }
    }

    // The next song change is not logged: forget the one that was followed.
    func stopFollowing() {
        tracked = nil
    }

    private static func hash(of song: TransitionSong, in book: HashBook) async -> String? {
        guard let file = song.file else { return book.known(for: song.identity) }
        return await book.hash(identity: song.identity, file: file, isOriginal: song.isOriginal)
    }

    private func finish(id: String, from: String?, to: String?,
                        make: (String, String, String) -> AutoMixTransition?) {
        let learnt = early.removeValue(forKey: id) ?? Early()
        guard let from = from, let to = to, var event = make(from, to, id) else {
            if tracked?.id == id { tracked = nil }
            return
        }
        if learnt.outcome != .pending {
            event.outcome = learnt.outcome
            event.skipAfter = learnt.skipAfter
        }
        if learnt.thumb { event.thumb = 1 }
        if tracked?.id == id { tracked?.recorded = true }
        AppServices.account?.recordTransition(event)
    }

    // The song that was playing is being left. `playingKey` is that song's key; it only counts when
    // it is the song the followed transition led into.
    func left(_ leave: NextSongLeave, playingKey: String?) {
        guard let current = tracked, current.nextKey == playingKey else { return }
        guard let (outcome, skipAfter) = AutoMixTransition.outcome(for: leave, transitionEndsAt: current.end) else {
            // Left too early to say anything: it stays pending, and is not followed any more.
            tracked = nil
            return
        }
        if current.recorded {
            AppServices.account?.resolveTransition(id: current.id, outcome: outcome, skipAfter: skipAfter)
        } else {
            early[current.id, default: Early()].outcome = outcome
            early[current.id, default: Early()].skipAfter = skipAfter
        }
        tracked = nil
    }

    // The listener liked a song; if it is the followed one, the transition into it gets a thumbs up.
    func liked(key: String) {
        guard let current = tracked, current.nextKey == key else { return }
        if current.recorded {
            AppServices.account?.thumbTransition(id: current.id, thumb: 1)
        } else {
            early[current.id, default: Early()].thumb = true
        }
    }
}
