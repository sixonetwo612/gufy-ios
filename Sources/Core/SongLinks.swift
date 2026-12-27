import Foundation

// "Samples and credits" (after the desktop's samples.rs): what a song samples, who sampled it, the song it
// covers, who covered it, and who made it, from MusicBrainz. Pure rules only: no network and no screen here
// (Tests/SongLinksTests.swift). The fetching is in SongLinksClient.swift.
//
// MusicBrainz files these links on one recording of a song, often not the one its search names first, so the
// likeliest few recordings (not live, not a remix) are each looked up and what they say is put together.
// Covers come from the song's work, which every recording of it shares. Any field may be missing or null.

// A recording or a release MusicBrainz links the song to.
struct LinkedSong: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    let artist: String
    var year: Int? = nil
    var release = false     // a whole release rather than one recording (a song can sample an album)

    // Its page on musicbrainz.org; nil when the id is not one.
    var page: URL? {
        guard ReleaseRadar.isID(id) else { return nil }
        return URL(string: "https://musicbrainz.org/\(release ? "release" : "recording")/\(id)")
    }
}

// One role with the names in it, each name once.
struct CreditGroup: Codable, Equatable, Sendable {
    let role: String
    var names: [String]
}

// Everything found about one song. This is what is kept on disk.
struct SongLinks: Codable, Equatable, Sendable {
    var samples: [LinkedSong] = []
    var sampledBy: [LinkedSong] = []
    var coverOf: [LinkedSong] = []
    var coveredBy: [LinkedSong] = []
    var credits: [CreditGroup] = []
    var recording: String? = nil     // the recording it was matched to; nil: MusicBrainz does not know the song
    var looked: Double = 0           // seconds since 1970

    var isEmpty: Bool {
        samples.isEmpty && sampledBy.isEmpty && coverOf.isEmpty && coveredBy.isEmpty && credits.isEmpty
    }

    // Samples and covers found are kept; without any (credits alone too) it is asked again after 30 days.
    func isFresh(now: Double) -> Bool {
        !linked.isEmpty || now - looked < SongLinkRules.lookAgain
    }

    var linked: [LinkedSong] { samples + sampledBy + coverOf + coveredBy }
}

// What one recording's lookup says.
struct RecordingRead: Equatable, Sendable {
    var samples: [LinkedSong] = []
    var sampledBy: [LinkedSong] = []
    var workID: String? = nil
    var isCover = false
    var credits: [CreditGroup] = []
}

enum SongLinkRules {
    static let lookAgain: Double = 30 * 86_400
    static let mostLooked = 3            // recordings of the song looked up, at most
    static let shownPerGroup = 10        // more are behind "Show all"
    static let roles = ["Producers", "Writers", "Lyricists", "Mixing", "Engineers", "Featured"]
    private static let roleKinds: [String: String] = [
        "producer": "Producers",
        "composer": "Writers", "writer": "Writers", "librettist": "Writers",
        "lyricist": "Lyricists",
        "mix": "Mixing", "mix-DJ": "Mixing",
        "engineer": "Engineers", "recording": "Engineers", "sound": "Engineers", "audio": "Engineers",
        "programming": "Engineers",
    ]

    // MARK: names

    // Whether two titles are the same once case, accents, brackets and punctuation are gone.
    static func sameName(_ ours: String, _ theirs: String) -> Bool {
        let a = ReleaseRadar.plainName(ours)
        return !a.isEmpty && a == ReleaseRadar.plainName(theirs)
    }

    // Whether MusicBrainz's artist is the song's: our first artist is part of its credit, or the other way round.
    static func sameArtist(_ ours: String, _ theirs: String) -> Bool {
        var lead = String(ours.prefix(while: { !",&;".contains($0) }))
        for marker in [" feat", " x "] {
            if let found = lead.range(of: marker, options: .caseInsensitive) {
                lead = String(lead[..<found.lowerBound])
            }
        }
        let a = ReleaseRadar.plainName(lead)
        let b = ReleaseRadar.plainName(theirs)
        return !a.isEmpty && !b.isEmpty && (a.contains(b) || b.contains(a))
    }

    // The search MusicBrainz is sent: the title and the first artist, and nothing else.
    static func searchQuery(title: String, artist: String) -> String {
        func phrase(_ text: String) -> String {
            let kept = String(text.map { "\"\\".contains($0) ? " " : $0 })
            return "\"" + kept.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") + "\""
        }
        var query = "recording:" + phrase(firstLine(title))
        let lead = artist.split(whereSeparator: { $0 == ";" || $0 == "," }).first.map(String.init) ?? ""
        if !lead.trimmingCharacters(in: .whitespaces).isEmpty { query += " AND artist:" + phrase(lead) }
        return query
    }

    static func firstLine(_ text: String) -> String {
        String(text.prefix(while: { !$0.isNewline })).trimmingCharacters(in: .whitespaces)
    }

    // MARK: reading answers

    static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func list(_ value: Any?) -> [[String: Any]] {
        ((value as? [Any]) ?? []).compactMap { $0 as? [String: Any] }
    }

    private static func strings(_ value: Any?) -> [String] {
        ((value as? [Any]) ?? []).compactMap { $0 as? String }
    }

    // The artist credit as written: each name with what joins it to the next.
    static func credit(_ value: Any?) -> String {
        list(value).map { ($0["name"] as? String ?? "") + ($0["joinphrase"] as? String ?? "") }
            .joined().trimmingCharacters(in: .whitespaces)
    }

    static func year(_ date: Any?) -> Int? {
        guard let text = date as? String, let year = Int(text.prefix(4)), (1000...2999).contains(year) else { return nil }
        return year
    }

    private static func linked(_ value: Any?, release: Bool) -> LinkedSong? {
        guard let row = value as? [String: Any],
              let id = row["id"] as? String, ReleaseRadar.isID(id),
              let title = row["title"] as? String else { return nil }
        return LinkedSong(id: id, title: title, artist: credit(row["artist-credit"]),
                          year: year(row["first-release-date"]) ?? year(row["date"]), release: release)
    }

    // The recording ids worth looking up, from the search's answer: the song itself by that artist,
    // other versions (live, remix...) last, then the oldest. Nil: the answer is not a search answer.
    static func candidates(_ data: Data, title: String, artist: String) -> [String]? {
        guard let rows = ReleaseRadar.rows(data, "recordings") else { return nil }
        var found: [(id: String, other: Bool, year: Int, order: Int)] = []
        for (order, row) in rows.enumerated() {
            guard let id = row["id"] as? String, ReleaseRadar.isID(id),
                  sameName(firstLine(title), row["title"] as? String ?? ""),
                  sameArtist(artist, credit(row["artist-credit"])) else { continue }
            let dates = list(row["releases"]).compactMap { year($0["date"]) }
            found.append((id, otherVersion(row["disambiguation"] as? String ?? ""),
                          year(row["first-release-date"]) ?? dates.min() ?? Int.max, order))
        }
        found.sort { ($0.other ? 1 : 0, $0.year, $0.order) < ($1.other ? 1 : 0, $1.year, $1.order) }
        return found.prefix(mostLooked).map { $0.id }
    }

    // Whether MusicBrainz's few words about a recording say it is another version.
    static func otherVersion(_ note: String) -> Bool {
        let text = note.lowercased()
        return ["live", "remix", "mix", "instrumental", "acapella", "a cappella", "demo", "karaoke", "sped up",
                "slowed", "cover", "medley"].contains { text.contains($0) }
    }

    // What one recording samples, what samples it, its work (and whether it covers it) and its credits.
    static func readRecording(_ json: [String: Any]) -> RecordingRead {
        var read = RecordingRead()
        var credits: [CreditGroup] = []
        gather(json["relations"], into: &credits)
        for relation in list(json["relations"]) {
            let kind = relation["type"] as? String ?? ""
            let target = relation["target-type"] as? String ?? ""
            if (kind == "samples material" || kind == "mashes up") && (target == "recording" || target == "release") {
                guard let song = linked(relation[target], release: target == "release") else { continue }
                if relation["direction"] as? String == "forward" {
                    read.samples.append(song)
                } else {
                    read.sampledBy.append(song)
                }
            } else if target == "work", let work = relation["work"] as? [String: Any] {
                gather(work["relations"], into: &credits)     // the work's writers
                if kind == "performance", read.workID == nil, let id = work["id"] as? String, ReleaseRadar.isID(id) {
                    read.workID = id
                    read.isCover = strings(relation["attributes"]).contains("cover")
                }
            }
        }
        // Artists the credit names after "feat.".
        var featured = false
        for part in list(json["artist-credit"]) {
            if featured, let name = part["name"] as? String { add(name, to: "Featured", in: &credits) }
            let join = (part["joinphrase"] as? String ?? "").lowercased()
            if ["feat", "ft.", "featuring"].contains(where: { join.contains($0) }) { featured = true }
        }
        read.credits = merged(credits, [])
        return read
    }

    // Puts the artists of a list of relations into their roles.
    private static func gather(_ relations: Any?, into credits: inout [CreditGroup]) {
        for relation in list(relations) {
            guard let kind = relation["type"] as? String,
                  let name = (relation["artist"] as? [String: Any])?["name"] as? String else { continue }
            if let role = roleKinds[kind] {
                add(name, to: role, in: &credits)
            } else if ["vocal", "instrument", "performer"].contains(kind),
                      strings(relation["attributes"]).contains("guest") {
                add(name, to: "Featured", in: &credits)
            }
        }
    }

    private static func add(_ name: String, to role: String, in credits: inout [CreditGroup]) {
        guard !name.isEmpty else { return }
        if let at = credits.firstIndex(where: { $0.role == role }) {
            if !credits[at].names.contains(name) { credits[at].names.append(name) }
        } else {
            credits.append(CreditGroup(role: role, names: [name]))
        }
    }

    // Two sets of credits as one, roles in their set order.
    static func merged(_ first: [CreditGroup], _ second: [CreditGroup]) -> [CreditGroup] {
        var out = first
        for group in second {
            for name in group.names { add(name, to: group.role, in: &out) }
        }
        return out.sorted { (roles.firstIndex(of: $0.role) ?? roles.count) < (roles.firstIndex(of: $1.role) ?? roles.count) }
    }

    // Songs not already in the list, added to it.
    static func addNew(_ found: [LinkedSong], to list: inout [LinkedSong]) {
        for song in found where !list.contains(where: { $0.id == song.id }) {
            list.append(song)
        }
    }

    // From a work's relationships (which of its recordings are covers or live) and the list of its recordings:
    // the original, when the song is a cover, and the covers, each artist once, oldest first, leaving out the
    // song's own artist.
    static func readWork(relations: [String: Any], listed: [[String: Any]], artist: String,
                         isCover: Bool) -> (original: [LinkedSong], covers: [LinkedSong]) {
        var attributes: [String: [String]] = [:]
        for relation in list(relations["relations"]) where relation["type"] as? String == "performance" {
            guard let id = (relation["recording"] as? [String: Any])?["id"] as? String else { continue }
            attributes[id] = strings(relation["attributes"])
        }
        let recordings = listed.compactMap { linked($0, release: false) }.enumerated()
            .sorted { ($0.element.year ?? Int.max, $0.offset) < ($1.element.year ?? Int.max, $1.offset) }
            .map { $0.element }

        func oncePerArtist(_ keep: (LinkedSong) -> Bool) -> [LinkedSong] {
            var seen: Set<String> = []
            return recordings.filter { song in
                !song.artist.isEmpty && !sameArtist(artist, song.artist) && keep(song)
                    && seen.insert(ReleaseRadar.plainName(song.artist)).inserted
            }
        }
        let covers = oncePerArtist { attributes[$0.id]?.contains("cover") == true }
        var original: [LinkedSong] = []
        if isCover {
            original = Array(oncePerArtist { song in
                guard let marks = attributes[song.id] else { return false }
                return !marks.contains("cover") && !marks.contains("live")
            }.prefix(2))
        }
        return (original, covers)
    }

    // MARK: the library

    // The library song each linked recording is, by the linked id: the same title by the same first artist.
    static func inLibrary(_ linked: [LinkedSong], tracks: [Track]) -> [String: Track] {
        func artistKey(_ credit: String) -> String { ReleaseRadar.plainName(ReleaseRadar.leadName(credit)) }
        var wanted: [String: [LinkedSong]] = [:]
        for song in linked where !song.release {
            wanted[ReleaseRadar.titleKey(song.title), default: []].append(song)
        }
        var placed: [String: Track] = [:]
        if wanted.isEmpty { return placed }
        for track in tracks {
            guard let songs = wanted[ReleaseRadar.titleKey(track.title)] else { continue }
            let ours = artistKey(track.shownArtist)
            for song in songs where placed[song.id] == nil && !ours.isEmpty && artistKey(song.artist) == ours {
                placed[song.id] = track
            }
        }
        return placed
    }
}

// Made-up links for the demo (-FakePlex -FakeSamples). No real songs.
enum SongLinksFake {
    static func links() -> SongLinks {
        func song(_ n: Int, _ title: String, _ artist: String, _ year: Int) -> LinkedSong {
            LinkedSong(id: "fake-\(n)", title: title, artist: artist, year: year)
        }
        return SongLinks(
            samples: [song(1, "Paper Lantern", "The Make Believes", 1974)],
            sampledBy: [song(2, "Borrowed Light", "DJ Nobody", 2012)],
            coverOf: [song(3, "First Lantern", "Ada Invented", 1968)],
            coveredBy: (1...12).map { song(10 + $0, "Lantern Again \($0)", "Cover Band \($0)", 1990 + $0) },
            credits: [CreditGroup(role: "Producers", names: ["Pat Pretend"]),
                      CreditGroup(role: "Writers", names: ["Ada Invented", "Sam Sample"])],
            recording: "fake-0")
    }
}
