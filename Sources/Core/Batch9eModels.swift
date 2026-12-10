import Foundation

// Phase 12 batch 9e (play and make): the shared types. Written once in the contract commit;
// workers fill the stub files next to this one and never change these types.
// Hum to find was picked too but needs a melody index on the Gufy server (none exists), so it waits like 9c.

// MARK: Sing and record

// One recorded take: only the singer's voice (the mic) is saved, as Application Support/Gufy/takes/<id>.m4a.
// Listening back and sharing mix it with the song again (TakeMath.mix), from `songStart`, minus `offset`.
struct Take: Codable, Equatable, Identifiable {
    var id: String           // UUID string, also the file name
    var trackKey: String     // Track.key
    var title: String
    var artist: String
    var songStart: Double    // seconds into the song where the recording began
    var length: Double       // seconds recorded
    var offset: Double       // seconds the mic runs late against the song (TakeMath.latencySeconds); the mix moves the voice earlier by this
    var created: Double      // seconds since 1970
}

// The saved takes, newest first, at most `maxCount` (takes.json). Written in full in the contract.
struct TakeList: Codable, Equatable {
    static let maxCount = 50
    var items: [Take] = []

    // Puts `take` first and returns the ids pushed out past maxCount (their files must be deleted).
    @discardableResult
    mutating func add(_ take: Take) -> [String] {
        items.removeAll { $0.id == take.id }
        items.insert(take, at: 0)
        guard items.count > TakeList.maxCount else { return [] }
        let dropped = items[TakeList.maxCount...].map(\.id)
        items.removeLast(items.count - TakeList.maxCount)
        return dropped
    }

    mutating func remove(id: String) {
        items.removeAll { $0.id == id }
    }
}

// MARK: Album story mode

// The card shown over Now Playing as a song of a story album starts (AlbumStory.cards makes one per song).
struct StoryCard: Equatable, Identifiable {
    var id: String           // Track.key of the song it belongs to
    var heading: String      // "Song 3 of 12"
    var title: String        // the song's title
    var facts: [String]      // 1 to 3 short lines, best first (never empty strings)
    var pictureURL: String?  // the era's picture when the album is a tracker era that has one
}

// MARK: Step tempo

// What the Step tempo card shows.
enum StepState: Equatable {
    case off                      // not started
    case needsPermission          // Motion and Fitness was refused: the card says where to turn it on
    case unavailable              // no step counter (simulator, iPad)
    case waiting                  // started, no steady step rate yet
    case running(spm: Int)        // steps per minute the songs are fitted to
}
