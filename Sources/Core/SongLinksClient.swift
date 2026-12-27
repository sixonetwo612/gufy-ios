import Foundation

// Looks one song up for "Samples and credits": a search, up to three recordings, then its work twice. Every
// request goes through MusicBrainzClient, which spaces them and retries when busy. MusicBrainz is sent the
// song's title and artist and its own ids, nothing else. The rules are in SongLinks.swift.
// Answers are kept in Caches/songlinks, one small file per song.

enum SongLinksResult: Equatable, Sendable {
    case found(SongLinks, partial: Bool)   // partial: a later step failed; shown but not kept
    case busy
    case offline
    case failed                            // MusicBrainz answered with something else
    case cancelled
}

actor SongLinksClient {
    static let shared = SongLinksClient()

    typealias Get = @Sendable (String, [(String, String)]) async -> MusicBrainzClient.Answer

    private let get: Get
    private let folder: URL
    private let now: @Sendable () -> Date

    init(get: @escaping Get = { await MusicBrainzClient.shared.get($0, $1) },
         folder: URL = SongLinksClient.defaultFolder(),
         now: @escaping @Sendable () -> Date = { Date() }) {
        self.get = get
        self.folder = folder
        self.now = now
    }

    static func defaultFolder() -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("songlinks", isDirectory: true)
    }

    // The file for a song. The name is a hash, so any title is safe.
    private func file(title: String, artist: String) -> URL {
        let key = LibraryIndex.fold(artist) + "\u{1f}" + LibraryIndex.fold(SongLinkRules.firstLine(title))
        return folder.appendingPathComponent(LibraryIndex.fnv1a64Hex(key) + ".json")
    }

    // What is kept for a song and still good, without asking anything.
    func cached(title: String, artist: String) -> SongLinks? {
        guard let data = try? Data(contentsOf: file(title: title, artist: artist)),
              let kept = try? JSONDecoder().decode(SongLinks.self, from: data),
              kept.isFresh(now: now().timeIntervalSince1970) else { return nil }
        return kept
    }

    private func keep(_ links: SongLinks, title: String, artist: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(links) else { return }
        try? data.write(to: file(title: title, artist: artist), options: .atomic)
    }

    // `progress` gets a plain line for each step. Cancel the task to stop.
    func lookUp(title: String, artist: String,
                progress: @Sendable (String) async -> Void = { _ in }) async -> SongLinksResult {
        if let kept = cached(title: title, artist: artist) { return .found(kept, partial: false) }
        var links = SongLinks(looked: now().timeIntervalSince1970)
        var problem: SongLinksResult?

        await progress("Searching for the song…")
        let ids: [String]
        switch await get("recording", [("query", SongLinkRules.searchQuery(title: title, artist: artist)),
                                       ("limit", "20")]) {
        case .data(let data):
            guard let found = SongLinkRules.candidates(data, title: title, artist: artist) else { return .failed }
            ids = found
        case let answer:
            return Task.isCancelled ? .cancelled : Self.problem(answer)
        }

        var workID: String?
        var isCover = false
        for (number, id) in ids.enumerated() {
            if Task.isCancelled { return .cancelled }
            await progress("Reading what is known about it (\(number + 1) of \(ids.count))…")
            let answer = await get("recording/" + id,
                [("inc", "artist-credits+recording-rels+release-rels+work-rels+artist-rels+work-level-rels")])
            if Task.isCancelled { return .cancelled }
            guard case .data(let data) = answer, let json = SongLinkRules.object(data) else {
                problem = Self.problem(answer)
                if answer == .busy || answer == .offline { break }
                continue
            }
            let read = SongLinkRules.readRecording(json)
            let linked = !read.samples.isEmpty || !read.sampledBy.isEmpty
            SongLinkRules.addNew(read.samples, to: &links.samples)
            SongLinkRules.addNew(read.sampledBy, to: &links.sampledBy)
            links.credits = SongLinkRules.merged(links.credits, read.credits)
            if workID == nil {
                workID = read.workID
                isCover = read.isCover
            }
            if links.recording == nil || linked { links.recording = id }
            if workID != nil && linked { break }
        }

        // No point going on once MusicBrainz is busy or out of reach.
        if let workID, problem != .busy, problem != .offline {
            await progress("Looking for covers…")
            let relations = await get("work/" + workID, [("inc", "recording-rels")])
            if Task.isCancelled { return .cancelled }
            if case .data(let data) = relations, let work = SongLinkRules.object(data) {
                let listed = await get("recording", [("work", workID), ("inc", "artist-credits"), ("limit", "100")])
                if Task.isCancelled { return .cancelled }
                if case .data(let data) = listed, let rows = ReleaseRadar.rows(data, "recordings") {
                    (links.coverOf, links.coveredBy) = SongLinkRules.readWork(relations: work, listed: rows,
                                                                              artist: artist, isCover: isCover)
                } else {
                    problem = Self.problem(listed)
                }
            } else {
                problem = Self.problem(relations)
            }
        }

        if let problem {
            return links.isEmpty ? problem : .found(links, partial: true)
        }
        keep(links, title: title, artist: artist)
        return .found(links, partial: false)
    }

    // What a step that gave no usable answer means.
    private static func problem(_ answer: MusicBrainzClient.Answer) -> SongLinksResult {
        switch answer {
        case .busy: return .busy
        case .offline: return .offline
        case .data, .refused: return .failed
        }
    }
}
