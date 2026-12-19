import Foundation

// Keeps what the listener does with songs (skips and replays, see Core/SongHabits.swift).
// Saved as JSON in Application Support/song-habits.json. Writing happens off the main thread and at most
// every few seconds. With -FakePlex nothing is written (memory only).
@MainActor
final class SongHabitsStore {
    private(set) var habits = SongHabits()
    private let file: URL?
    private var saveTask: Task<Void, Never>?
    private var dirty = false

    // Seconds between two writes.
    static let saveGap: UInt64 = 5

    init(fake: Bool, file: URL? = nil) {
        if fake {
            self.file = nil
        } else {
            self.file = file ?? SongHabitsStore.defaultURL()
        }
        if let file = self.file, let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode(SongHabits.self, from: data) {
            habits = saved
        }
    }

    static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("song-habits.json")
    }

    func noteSkip(_ key: String) {
        habits.noteSkip(key)
        changed()
    }

    func noteReplay(_ key: String) {
        habits.noteReplay(key)
        changed()
    }

    // The first change starts a short wait; the write then covers every change made during it.
    private func changed() {
        dirty = true
        guard file != nil, saveTask == nil else { return }
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: SongHabitsStore.saveGap * 1_000_000_000)
            self?.writeNow()
        }
    }

    private func writeNow() {
        saveTask = nil
        guard dirty, let file = file else { return }
        dirty = false
        let copy = habits
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(copy) else { return }
            try? data.write(to: file, options: .atomic)
        }
    }
}
