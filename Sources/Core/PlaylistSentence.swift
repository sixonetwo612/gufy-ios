import Foundation

// A smart playlist from a sentence: "chill 90s hip hop by Nas and Mobb Deep, nothing over 100 bpm". Ported from the
// desktop app's sentence.rs. The words are read here, on the phone; nothing is sent anywhere.
// Rules that must always hold:
// - Pure: the same sentence and the same Known always give the same answer. Any text is safe.
// - A word is used by at most one rule.
// - What the phone cannot ask about (lyrics, producers, writers, star counts) is said back, never turned into a rule.
enum PlaylistSentence {
    // What the library knows, for reading names, and the year it is.
    struct Known {
        var artists: [String]
        var genres: [String]
        var year: Int
    }

    struct Understood: Equatable {
        var name: String
        var match: SmartPlaylist.Match = .all
        var rules: [SmartRule]
        var order: SmartPlaylist.Order
        var limit: Int?
        var unknown: [String]   // words that were not understood, as written
    }

    static func read(_ sentence: String, known: Known) -> Understood {
        var reader = Reader(words: words(of: sentence), year: known.year)
        reader.readUnsupported()
        reader.readCounts()
        reader.readNames(known)
        reader.readHistory()
        reader.readNumbers()
        reader.readYears()
        reader.readMoods()
        // "my most played" alone must still find songs: every song that has been played.
        if reader.rules.isEmpty && reader.order == .mostPlayed { reader.add(.number(.plays, .atLeast(1))) }
        let unknown = reader.words.filter { word in
            if filler.contains(word.text) { return false }
            if word.report { return true }
            return !word.used && !leads.contains(word.text) && word.text.contains { $0.isLetter || $0.isNumber }
        }.map { $0.raw }
        return Understood(name: name(of: sentence), rules: reader.rules, order: reader.order ?? .shuffleDaily,
                          limit: reader.limit, unknown: unknown)
    }

    // MARK: words

    fileprivate struct Word {
        var text: String            // lower case, no accents
        var raw: String             // as written
        var used = false
        var report = false          // understood as something the phone cannot do: said back
        var capital = false         // written with a capital past the first word: a name, most likely
        var dot = false             // a full stop, which a name may reach across: "Dr. Dre"
    }

    // Letters, digits, apostrophes, hyphens, & and + stay in a word; a comma or full stop is a word of its own,
    // which no phrase reaches across. "120bpm" and "120-140" are split. "N.W.A", "will.i.am" and "1.5" stay whole.
    fileprivate static func words(of sentence: String) -> [Word] {
        var words: [Word] = []
        var current = ""

        func pushOne(_ text: Substring, capital: Bool) {
            if text.isEmpty { return }
            let digits = text.prefix { $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",") }
            let rest = text.dropFirst(digits.count)
            let units = ["bpm", "min", "mins", "minutes", "songs", "tracks", "h", "hr", "hrs", "hour", "hours"]
            if !digits.isEmpty && units.contains(rest.lowercased()) {
                words.append(Word(text: digits.replacingOccurrences(of: ",", with: "."), raw: String(digits)))
                words.append(Word(text: rest.lowercased(), raw: String(rest)))
            } else {
                var folded = LibraryIndex.fold(String(text))
                // A name is the same with or without its dots; in a number "1,5" is "1.5".
                if folded.contains(where: { $0.isLetter }) {
                    folded = folded.replacingOccurrences(of: ".", with: "")
                } else {
                    folded = folded.replacingOccurrences(of: ",", with: ".")
                }
                words.append(Word(text: folded, raw: String(text), capital: capital))
            }
        }

        func push() {
            if current.isEmpty { return }
            let trimmed = Substring(current.trimmingCharacters(in: CharacterSet(charactersIn: "'-")))
            let capital = (current.first?.isUppercase ?? false) && !words.isEmpty
            current = ""
            if let dash = trimmed.firstIndex(of: "-") {
                let low = trimmed[..<dash]
                let high = trimmed[trimmed.index(after: dash)...]
                if !low.isEmpty, low.allSatisfy({ $0.isASCII && $0.isNumber }), let first = high.first, first.isASCII, first.isNumber {
                    pushOne(low, capital: false)
                    words.append(Word(text: "-", raw: "-"))
                    pushOne(high, capital: false)
                    return
                }
            }
            pushOne(trimmed, capital: capital)
        }

        let letters = Array(sentence)

        // Whether the dot or comma at `at` is inside a word: a decimal number, or a dotted name like "N.W.A".
        func inside(_ at: Int) -> Bool {
            let mark = letters[at]
            guard mark == "." || mark == ",", at > 0, at + 1 < letters.count else { return false }
            let (before, after) = (letters[at - 1], letters[at + 1])
            if before.isNumber && after.isNumber {
                if mark == "." { return true }
                // "1,5" is a decimal; "1994,1996" and "80,90" are two numbers.
                return current.count <= 2 && current.allSatisfy { $0.isNumber } && !(at + 2 < letters.count && letters[at + 2].isNumber)
            }
            guard mark == ".", before.isLetter, after.isLetter else { return false }
            // One of the two sides is a single letter, so "rock.jazz" is still two words.
            let left = current.reversed().prefix { $0.isLetter || $0.isNumber }.count
            let right = letters[(at + 1)...].prefix { $0.isLetter || $0.isNumber }.count
            return left == 1 || right == 1
        }

        for (at, letter) in letters.enumerated() {
            let character: Character = letter == "\u{2019}" ? "'" : letter
            if character.isLetter || character.isNumber || "'-&+".contains(character) || inside(at) {
                current.append(character)
            } else {
                push()
                if ",.;!?()\n".contains(character) { words.append(Word(text: ",", raw: ",", used: true, dot: character == ".")) }
            }
        }
        push()
        return words
    }

    // The sentence tidied: first letter a capital, no punctuation at the end, at most 40 characters, cut at a word.
    static func name(of sentence: String) -> String {
        var name = ""
        for word in sentence.split(whereSeparator: { $0.isWhitespace }) {
            if name.isEmpty {
                name = String(word.prefix(40))
            } else if name.count + 1 + word.count <= 40 {
                name += " " + word
            } else {
                break
            }
        }
        while let last = name.last, ",.;:!?- ".contains(last) { name.removeLast() }
        guard let first = name.first else { return "" }
        return String(first).uppercased() + name.dropFirst()
    }

    // MARK: word lists

    // Words that carry nothing for the rules.
    fileprivate static let filler: Set<String> = [
        "a", "an", "the", "some", "songs", "song", "tracks", "track", "music", "tunes", "for", "to", "of", "my", "me", "i", "i'm", "im", "and", "or",
        "with", "that", "this", "these", "playlist", "mix", "give", "make", "want", "play", "please", "stuff", "vibes", "vibe", "vibey", "only",
        "just", "in", "on", "at", "it", "is", "are", "be", "something", "anything", "all", "from", "by", "ones", "kind", "kinds", "type", "sort",
        "good", "great", "best", "bit", "little", "lot", "lots", "more", "really", "very", "like", "listen", "listening", "while", "when", "time",
        "get", "us",
    ]

    // A lead word left over ("no" before something that isn't a name) is not reported; what followed it is.
    fileprivate static let leads: Set<String> = ["no", "not", "nothing", "none", "without", "except", "excluding", "minus", "skip"]

    // One-word artist names that are everyday words too: they only count after "by", "like" and the like, or with a capital.
    fileprivate static let common: Set<String> = [
        "yes", "no", "love", "rain", "future", "home", "live", "beach", "ocean", "sun", "moon", "day", "winter", "girl", "boy", "money", "nothing",
        "everything", "someone", "america", "heart", "fire", "water", "air", "earth", "light", "dark", "gold", "silver", "blue", "red", "black",
        "white", "green", "yellow", "purple", "pink", "power", "dream", "dreams", "new", "old", "now", "here", "free", "wild", "real", "good",
        "liked", "offline", "downloaded", "top", "recent", "latest", "fresh", "slow", "favourites", "favorites",
    ]

    private static func table(_ groups: [(String, String)]) -> [String: String] {
        var table: [String: String] = [:]
        for (words, value) in groups {
            for word in words.split(separator: " ") { table[String(word)] = value }
        }
        return table
    }

    // Words for a mood, and the moods (Mood raw values) they stand for.
    fileprivate static let moods: [String: String] = table([
        ("chill chilled chillout calm relaxing relaxed relax mellow soft quiet gentle peaceful lazy cozy cosy rainy rain ambient soothing dreamy", "chill calm"),
        ("sleep sleeping sleepy bedtime lullaby wind-down winddown", "calm"),
        ("study studying focus focused focusing work working reading homework concentrate", "chill calm"),
        ("sad melancholy melancholic heartbreak heartbroken crying lonely moody", "melancholy dark"),
        ("hype hyped energetic upbeat intense loud hard heavy aggressive party partying pregame banger bangers turnt lit dance dancing club rage raging pumped pump", "energetic intense"),
        ("workout gym running run lifting cardio fast faster sprint training", "energetic intense"),
        ("happy summer sunny feel-good feelgood", "happy energetic"),
        ("dark", "dark"),
    ])

    fileprivate static let quick: Set<String> = ["workout", "gym", "running", "run", "lifting", "cardio", "fast", "faster", "sprint", "training"]

    // Places and times of day: they say nothing the phone can use, and are not reported either.
    fileprivate static let silent: Set<String> = ["drive", "driving", "roadtrip", "road", "trip", "commute", "cooking", "cruise", "morning", "night", "late", "evening"]

    // Phrases written as lines of text, as lists of words.
    fileprivate static func phrases(_ list: String...) -> [[String]] {
        list.map { $0.split(separator: " ").map(String.init) }
    }

    fileprivate static let halfHour = phrases("half an hour")
    fileprivate static let topicLeads = phrases("that mention", "lyrics about", "songs about", "about", "mentioning", "mention")
    fileprivate static let makerLeads = phrases("produced by", "prod by", "written by")
    fileprivate static let ratedLeads = phrases("top rated", "highest rated", "best rated")
    fileprivate static let andUp = phrases("or more", "and up", "or better", "or higher")
    fileprivate static let noneBy = phrases("no songs by", "nothing by", "none by")
    fileprivate static let likeLeads = phrases("sounds like", "similar to", "like")
    fileprivate static let forgotten = phrases("forgotten", "rediscover", "old favourites", "old favorites")
    fileprivate static let lately = phrases("not lately")
    fileprivate static let playedLately = phrases("recently played", "played recently", "played lately")
    fileprivate static let mostPlayed = phrases("most played", "played the most", "played most", "on repeat", "top songs", "my top", "top played")
    fileprivate static let justAdded = phrases("recently added", "added recently", "added lately", "newly added", "just added", "new additions")
    fileprivate static let over = phrases("over", "above", "more than", "faster than", "at least", "newer than", "longer than")
    fileprivate static let under = phrases("under", "below", "less than", "slower than", "at most", "older than", "shorter than")
    fileprivate static let trailingOver = phrases("or more", "or faster", "or longer", "and up", "or higher")
    fileprivate static let trailingUnder = phrases("or less", "or slower", "or shorter", "or under", "or lower")
}

// MARK: - reading

private struct Reader {
    typealias P = PlaylistSentence

    var words: [PlaylistSentence.Word]
    let year: Int
    var rules: [SmartRule] = []
    var order: SmartPlaylist.Order?
    var limit: Int?

    func text(_ at: Int) -> String { words.indices.contains(at) ? words[at].text : "" }
    func free(_ at: Int) -> Bool { words.indices.contains(at) && !words[at].used }

    // How many words the first of these phrases found at `at` has (all still free), or nil.
    func found(_ at: Int, _ phrases: [[String]]) -> Int? {
        phrases.first { phrase in
            phrase.indices.allSatisfy { free(at + $0) && text(at + $0) == phrase[$0] }
        }?.count
    }

    func negated(_ at: Int) -> Bool { free(at - 1) && ["no", "not", "without"].contains(text(at - 1)) }

    mutating func take(_ at: Int, _ count: Int, report: Bool = false) {
        for index in max(at, 0)..<max(at + count, 0) where words.indices.contains(index) {
            words[index].used = true
            if report { words[index].report = true }
        }
    }

    mutating func add(_ rule: SmartRule) {
        if !rules.contains(rule) { rules.append(rule) }
    }

    // A free whole number, in digits or a few words. Silly sizes are not numbers.
    func number(_ at: Int) -> Int? {
        guard free(at) else { return nil }
        let names = ["a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6,
                     "ten": 10, "twenty": 20, "thirty": 30, "fifty": 50, "hundred": 100]
        if let named = names[text(at)] { return named }
        guard let value = Int(text(at)), value >= 0, value <= 1_000_000 else { return nil }
        return value
    }

    // A free number with a fraction: "1.5".
    func fraction(_ at: Int) -> Double? {
        guard free(at), text(at).contains("."), let value = Double(text(at)), value >= 0, value <= 1_000_000 else { return nil }
        return value
    }

    static let hourWords = ["hour", "hours", "hr", "hrs", "h"]

    static func isYear(_ value: Int) -> Bool { value >= 1900 && value < 2100 }

    // MARK: what the phone cannot ask about

    // Stars, what songs are about, producers and writers. Their words are set aside so that nothing else reads them.
    mutating func readUnsupported() {
        for at in words.indices where free(at) {
            readStars(at)
            if let lead = found(at, P.topicLeads) {
                let stops: Set<String> = [",", "by", "from", "with", "without", "no", "nothing", "not", "under", "over", "in", "on", "for", "like", "that", "songs"]
                var end = at + lead
                while free(end) && !stops.contains(text(end)) && (number(end) ?? 1) == 1 && fraction(end) == nil && Self.decade(text(end)) == nil { end += 1 }
                if end > at + lead { take(at, end - at, report: true) }
            }
            if let lead = found(at, P.makerLeads) {
                var end = at + lead
                while free(end) && ![",", "and", "with", "from", "in"].contains(text(end)) { end += 1 }
                take(at, end - at, report: true)
            }
        }
    }

    // "4 stars or more" is what liked means; any other number of stars is said back.
    private mutating func readStars(_ at: Int) {
        guard free(at) else { return }
        if let count = found(at, P.ratedLeads) { return take(at, count, report: true) }
        var start = at
        var used = 1
        var value = text(at)
        if value == "rated" {
            used = 2
            value = text(at + 1)
            if !free(at + 1) { return }
        }
        let plus = value.hasSuffix("+")
        if plus { value.removeLast() }
        var stars: Int?
        for ending in ["-star", "-stars"] where value.hasSuffix(ending) {
            value.removeLast(ending.count)
            stars = Int(value) ?? ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5][value]
        }
        if stars == nil {
            let digit = Int(value) ?? ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5][value]
            if text(at) == "rated" {
                stars = digit
            } else if digit != nil && free(at + 1) && ["star", "stars"].contains(text(at + 1)) {
                stars = digit
                used = 2
            }
        }
        guard let count = stars, count >= 0, count <= 5 else { return }
        var orMore = plus
        if let extra = found(at + used, P.andUp) {
            used += extra
            orMore = true
        }
        if found(at - 2, P.phrases("at least")) != nil {
            start -= 2
            used += 2
            orMore = true
        }
        let liked = orMore && count == 4
        take(start, used, report: !liked)
        if liked { add(.liked(true)) }
    }

    // MARK: how many songs

    mutating func readCounts() {
        for at in words.indices where free(at) {
            if let count = found(at, P.halfHour) {
                limit = 8
                take(at, count)
            } else if text(at) == "top", let value = number(at + 1), value > 0, !["a", "an"].contains(text(at + 1)) {
                limit = min(value, SmartPlaylist.maxLimit)
                order = .mostPlayed
                take(at, ["songs", "tracks", "tunes"].contains(text(at + 2)) ? 3 : 2)
            } else if let value = number(at), value > 0, free(at + 1) {
                if ["songs", "tracks", "tunes"].contains(text(at + 1)) {
                    limit = min(value, SmartPlaylist.maxLimit)
                    take(at, 2)
                } else if Self.hourWords.contains(text(at + 1)) {
                    // About 15 songs an hour.
                    limit = min(value * 15, SmartPlaylist.maxLimit)
                    take(at, 2)
                }
            } else if let hours = fraction(at), free(at + 1), Self.hourWords.contains(text(at + 1)) {
                limit = min(max(Int((hours * 15).rounded()), 1), SmartPlaylist.maxLimit)
                take(at, 2)
            }
        }
    }

    // MARK: the library's names

    private struct Name {
        let words: [String]
        let name: String
    }

    // The names by their first word, longest first, so "lil uzi vert" wins over "lil".
    // With `hyphens`, "Hip-Hop" is also found as "hip hop", and "Hip Hop" as "hip-hop".
    private static func table(_ names: [String], hyphens: Bool) -> [String: [Name]] {
        var table: [String: [Name]] = [:]
        for name in names {
            let words = P.words(of: name).filter { $0.text != "," }.map { $0.text }
            if words.isEmpty { continue }
            var spellings = [words]
            // "Dr. Dre" is also found as "drdre".
            if name.contains(".") { spellings.append([words.joined()]) }
            if hyphens {
                let apart = words.flatMap { $0.split(separator: "-").map(String.init) }
                if !apart.isEmpty { spellings += [apart, [apart.joined(separator: "-")]] }
            }
            for spelling in Set(spellings) {
                table[spelling[0], default: []].append(Name(words: spelling, name: name))
            }
        }
        return table.mapValues { list in
            list.sorted { a, b in
                if a.words.count != b.words.count { return a.words.count > b.words.count }
                let (left, right) = (a.words.joined().count, b.words.joined().count)
                return left != right ? left > right : a.name < b.name
            }
        }
    }

    // The longest name found at `at`, and how many words it took. A full stop inside it is stepped over.
    private func name(_ at: Int, _ table: [String: [Name]]) -> (name: Name, used: Int)? {
        guard free(at) else { return nil }
        for candidate in table[text(at)] ?? [] {
            var next = at
            let fits = candidate.words.allSatisfy { word in
                if next > at && words.indices.contains(next) && words[next].dot { next += 1 }
                guard free(next), text(next) == word else { return false }
                next += 1
                return true
            }
            if fits { return (candidate, next - at) }
        }
        return nil
    }

    mutating func readNames(_ known: PlaylistSentence.Known) {
        let artists = Self.table(known.artists, hyphens: false)
        let genres = Self.table(known.genres, hyphens: true)
        var wantedArtists: [String] = []
        var unwantedArtists: [String] = []
        var wantedGenres: [String] = []
        var unwantedGenres: [String] = []
        var at = 0
        while at < words.count {
            if !free(at) {
                at += 1
                continue
            }
            // What leads a name: "no" and "without" leave it out.
            var lead = 0
            var leaving = false
            if let count = found(at, P.noneBy) {
                (lead, leaving) = (count, true)
            } else if ["no", "without", "except", "excluding", "minus", "skip", "not"].contains(text(at)) {
                (lead, leaving) = (1, true)
            } else if let count = found(at, P.likeLeads) {
                lead = count
            }
            var cursor = at + lead
            var foundAny = false
            // A list of names after one lead: "by Nas, Jay-Z and Mobb Deep".
            while true {
                if let match = name(cursor, artists) {
                    let (artist, used) = (match.name, match.used)
                    // A short or everyday one-word name needs a lead or a capital to count.
                    let single = artist.words[0]
                    let everyday = P.filler.contains(single) || P.common.contains(single) || P.silent.contains(single) || P.moods[single] != nil
                    let plain = artist.words.count == 1 && (single.count < 3 || everyday)
                    let led = lead > 0 || words[cursor].capital || ["by", "from", "feat", "featuring", "ft", "with", "and", "&", ","].contains(text(cursor - 1))
                    if plain && !led { break }
                    take(cursor, used)
                    if leaving { unwantedArtists.append(artist.name) } else { wantedArtists.append(artist.name) }
                    cursor += used
                } else if let match = name(cursor, genres) {
                    let (genre, used) = (match.name, match.used)
                    take(cursor, used)
                    if leaving { unwantedGenres.append(genre.name) } else { wantedGenres.append(genre.name) }
                    cursor += used
                } else {
                    break
                }
                foundAny = true
                // "and", "&", "or" and commas carry the list on.
                let joined = text(cursor) == "," || (["and", "&", "or"].contains(text(cursor)) && free(cursor))
                if joined && (name(cursor + 1, artists) != nil || name(cursor + 1, genres) != nil) {
                    take(cursor, 1)
                    cursor += 1
                    continue
                }
                break
            }
            if foundAny && lead > 0 { take(at, lead) }
            at = foundAny ? cursor : at + 1
        }
        // The artist is compared whole, so "Nas" never finds "Nasty C".
        if !wantedArtists.isEmpty { add(.text(.artist, .exactly, Self.joined(wantedArtists))) }
        for artist in unwantedArtists { add(.text(.artist, .exactlyNot, artist)) }
        if !wantedGenres.isEmpty { add(.text(.genre, .contains, Self.joined(wantedGenres))) }
        for genre in unwantedGenres { add(.text(.genre, .containsNot, genre)) }
    }

    private static func joined(_ names: [String]) -> String {
        var seen: Set<String> = []
        return names.filter { seen.insert($0).inserted }.joined(separator: " | ")
    }

    // MARK: listening, liking, adding

    // "a while", "3 weeks", "the last month": how many days, and how many words said it.
    private func span(_ at: Int) -> (days: Int, used: Int)? {
        var next = at
        if text(next) == "the" && free(next) { next += 1 }
        let pointed = ["this", "last", "past"].contains(text(next)) && free(next)
        if pointed { next += 1 }
        let units = ["day": 1, "days": 1, "week": 7, "weeks": 7, "month": 30, "months": 30, "year": 365, "years": 365]
        if found(next, P.phrases("a long time")) != nil { return (90, next + 3 - at) }
        if found(next, P.phrases("a while")) != nil { return (90, next + 2 - at) }
        if free(next) && ["ages", "forever"].contains(text(next)) { return (90, next + 1 - at) }
        if let count = number(next), free(next + 1), let unit = units[text(next + 1)] {
            return (min(count, 10_000) * unit, next + 2 - at)
        }
        guard free(next), let unit = units[text(next)] else { return nil }
        if pointed { return (unit, next + 1 - at) }
        if text(next) == "months" { return (90, next + 1 - at) }
        if text(next) == "years" { return (730, next + 1 - at) }
        return nil
    }

    mutating func readHistory() {
        for at in words.indices where free(at) {
            readNotHeard(at)
            if let count = found(at, P.lately) {
                take(at, count)
                add(.notPlayedWithin(days: 90))
            }
            if let count = found(at, P.forgotten) {
                take(at, count)
                add(.number(.plays, .atLeast(1)))
                add(.notPlayedWithin(days: 90))
            }
            for phrase in P.mostPlayed {
                if let count = found(at, [phrase]) {
                    take(at, count)
                    order = .mostPlayed
                }
            }
            if let count = found(at, P.playedLately) {
                take(at, count)
                add(.playedWithin(days: 30))
            }
            if free(at) && text(at) == "played" {
                let next = text(at + 1) == "in" && free(at + 1) ? at + 2 : at + 1
                if let time = span(next) {
                    take(at, next + time.used - at)
                    add(.playedWithin(days: time.days))
                }
            }
            if let count = found(at, P.justAdded) {
                take(at, count)
                add(.addedWithin(days: 30))
                order = .newest
            } else if free(at) && text(at) == "added", let time = span(text(at + 1) == "in" ? at + 2 : at + 1) {
                take(at, (text(at + 1) == "in" ? 2 : 1) + time.used)
                add(.addedWithin(days: time.days))
                order = .newest
            }
            readWord(at)
        }
    }

    // "haven't heard", "not played in 6 months", "never played".
    private mutating func readNotHeard(_ at: Int) {
        guard free(at), ["haven't", "havent", "not", "never"].contains(text(at)), free(at + 1),
              ["heard", "played", "listened"].contains(text(at + 1)) else { return }
        var used = 2
        if text(at + 1) == "listened" && text(at + 2) == "to" { used += 1 }
        let next = text(at + used)
        var days: Int?
        if free(at + used) && ["lately", "recently"].contains(next) {
            days = 90
            used += 1
        } else if free(at + used) && next == "yet" {
            used += 1
        } else if free(at + used) && ["in", "for"].contains(next) {
            used += 1
            let time = span(at + used)
            days = time?.days ?? 90
            used += time?.used ?? 0
        } else if let time = span(at + used) {
            days = time.days
            used += time.used
        }
        take(at, used)
        if let days = days {
            add(.notPlayedWithin(days: days))
        } else {
            add(.number(.plays, .atMost(0)))
        }
    }

    // Single words and short phrases about one song: liked, downloaded, length, order.
    private mutating func readWord(_ at: Int) {
        guard free(at) else { return }
        let word = text(at)
        if ["unheard", "unplayed"].contains(word) {
            take(at, 1)
            add(.number(.plays, .atMost(0)))
        } else if let count = found(at, P.phrases("new to me")) {
            take(at, count)
            add(.number(.plays, .atMost(0)))
        } else if word == "unliked" {
            take(at, 1)
            add(.liked(false))
        } else if let count = found(at, P.phrases("haven't liked", "havent liked")) {
            take(at, count)
            add(.liked(false))
        } else if ["liked", "likes", "favourites", "favorites", "favourite", "favorite", "loved", "hearted"].contains(word) {
            let not = negated(at)
            take(not ? at - 1 : at, not ? 2 : 1)
            add(.liked(!not))
        } else if ["downloaded", "offline"].contains(word) {
            let not = negated(at)
            take(not ? at - 1 : at, not ? 2 : 1)
            add(.downloaded(!not))
        } else if found(at, P.phrases("short songs", "short ones")) != nil {
            take(at, 1)
            add(.number(.minutes, .atMost(3)))
        } else if found(at, P.phrases("quick songs")) != nil {
            take(at, 1)
            add(.number(.minutes, .atMost(2)))
        } else if found(at, P.phrases("long songs", "long ones")) != nil {
            take(at, 1)
            add(.number(.minutes, .atLeast(6)))
        } else if word == "epic" {
            take(at, 1)
            add(.number(.minutes, .atLeast(7)))
        } else if ["shuffled", "random"].contains(word) {
            take(at, 1)
            order = .shuffleDaily
        } else if let count = found(at, P.phrases("by tempo", "slowest first")) {
            take(at, count)
            order = .tempo
        } else if ["a-z", "alphabetical"].contains(word) {
            take(at, 1)
            order = .title
        }
    }

    // MARK: tempo, length and ranges

    private func unit(_ at: Int) -> SmartRule.NumberField? {
        guard free(at) else { return nil }
        switch text(at) {
        case "bpm": return .tempo
        case "min", "mins", "minute", "minutes": return .minutes
        default: return nil
        }
    }

    mutating func readNumbers() {
        readFractions()
        var at = 0
        while at < words.count {
            let used = readLimit(at) ?? readRange(at) ?? readAbout(at)
            at += used ?? 1
        }
    }

    // Rules hold whole numbers only, so "under 3.5 minutes" is said back, with what belongs to it.
    private mutating func readFractions() {
        let links = ["and", "to", "-"]
        func amount(_ at: Int) -> Bool { number(at) != nil || fraction(at) != nil }
        for at in words.indices where fraction(at) != nil {
            var start = at
            var end = at + 1
            // The other end of a range.
            if free(end) && links.contains(text(end)) && amount(end + 1) { end += 2 }
            if free(start - 1) && links.contains(text(start - 1)) && amount(start - 2) { start -= 2 }
            if unit(end) != nil { end += 1 }
            end += found(end, P.trailingOver) ?? found(end, P.trailingUnder) ?? 0
            // What led it.
            if free(start - 1) && ["between", "around", "about", "roughly", "near", "circa"].contains(text(start - 1)) {
                start -= 1
            } else if let count = [2, 1].first(where: { found(start - $0, P.over + P.under) == $0 }) {
                start -= count
            }
            take(start, end - start, report: true)
        }
    }

    // "over 120 bpm", "nothing over 100", "under 3 minutes": the words used.
    private mutating func readLimit(_ at: Int) -> Int? {
        let not = free(at) && ["nothing", "no", "not"].contains(text(at))
        let from = not ? at + 1 : at
        let isOver: Bool
        let count: Int
        if let length = found(from, P.over) {
            (isOver, count) = (true, length)
        } else if let length = found(from, P.under) {
            (isOver, count) = (false, length)
        } else {
            return nil
        }
        guard let value = number(from + count) else { return nil }
        let phrase = words[from..<(from + count)].map { $0.text }.joined(separator: " ")
        let unitAt = from + count + 1
        let named = unit(unitAt)
        var field = named
        // Without a unit: a year, or a tempo. "over 100 plays" is neither.
        if field == nil && !["plays", "times", "seconds", "years", "days"].contains(text(unitAt)) {
            if Self.isYear(value) && !phrase.hasPrefix("longer") && !phrase.hasPrefix("shorter") {
                field = .year
            } else if value >= 40 && value <= 250 && !["newer than", "older than", "longer than", "shorter than"].contains(phrase) {
                field = .tempo
            }
        }
        guard let rule = field else { return nil }
        let atLeast = isOver != not
        var bound = value
        // "newer than 2000" starts at 2001; "at least 2000" and "nothing before" keep 2000.
        if rule == .year && !not && !phrase.hasPrefix("at ") { bound += atLeast ? 1 : -1 }
        let used = unitAt - at + (named == nil ? 0 : 1)
        take(at, used)
        add(.number(rule, atLeast ? .atLeast(bound) : .atMost(bound)))
        return used
    }

    // "between 90 and 110 bpm", "90-110 bpm", "90 to 110 bpm", "2015 to 2018".
    private mutating func readRange(_ at: Int) -> Int? {
        let between = free(at) && text(at) == "between"
        let first = between ? at + 1 : at
        guard let low = number(first), free(first + 1), ["and", "to", "-"].contains(text(first + 1)),
              let high = number(first + 2) else { return nil }
        let named = unit(first + 3)
        var field = named
        if field == nil && Self.isYear(low) && Self.isYear(high) { field = .year }
        if field == nil && between && (40...250).contains(low) && (40...250).contains(high) { field = .tempo }
        guard let rule = field else { return nil }
        let used = first + 3 - at + (named == nil ? 0 : 1)
        take(at, used)
        add(.number(rule, .between(min(low, high), max(low, high))))
        return used
    }

    // "around 120 bpm", "120 bpm", "120+ bpm", "100 bpm or less".
    private mutating func readAbout(_ at: Int) -> Int? {
        let around = free(at) && ["around", "about", "roughly", "near", "circa"].contains(text(at))
        let first = around ? at + 1 : at
        guard free(first), !["a", "an"].contains(text(first)) else { return nil }
        let plus = text(first).hasSuffix("+")
        let value = plus ? Int(text(first).dropLast()) : number(first)
        guard let n = value, (0...1_000_000).contains(n), let field = unit(first + 1) else { return nil }
        var used = first + 2 - at
        let test: SmartRule.NumberTest
        if plus {
            test = .atLeast(n)
        } else if let extra = found(at + used, P.trailingOver) {
            test = .atLeast(n)
            used += extra
        } else if let extra = found(at + used, P.trailingUnder) {
            test = .atMost(n)
            used += extra
        } else {
            test = .between(max(n - 5, 0), n + 5)
        }
        take(at, used)
        add(.number(field, test))
        return used
    }

    // MARK: years and how new

    // Years named in the sentence: the words that said them.
    private struct Years {
        var range: ClosedRange<Int>
        var words: [Int]
    }

    // "70s to 90s", "between the 70s and the 90s": the two ends of one stretch. The words that link them, or nil.
    private func links(_ before: Years, _ from: Int) -> [Int]? {
        func skipThe(_ at: Int) -> Int { text(at) == "the" ? at - 1 : at }
        let link = skipThe(from - 1)
        if ["to", "-", "until", "till", "through", "thru"].contains(text(link)) { return [link] }
        let between = skipThe((before.words.first ?? 0) - 1)
        return text(link) == "and" && text(between) == "between" ? [between, link] : nil
    }

    mutating func readYears() {
        var named: [Years] = []
        func mention(_ low: Int, _ high: Int, _ from: Int, _ count: Int) {
            let here = Array(from..<(from + count))
            if let last = named.last, let linked = links(last, from) {
                for at in linked { take(at, 1) }
                named[named.count - 1] = Years(range: min(low, last.range.lowerBound)...max(high, last.range.upperBound),
                                               words: last.words + here)
            } else {
                named.append(Years(range: low...high, words: here))
            }
        }
        for at in words.indices where free(at) {
            let word = text(at)
            if let start = Self.decade(word) {
                if negated(at) { continue }
                var low = start
                var high = start + 9
                var from = at
                if free(at - 1) && ["early", "mid", "late"].contains(text(at - 1)) {
                    from = at - 1
                    if text(from) == "early" { high = start + 3 }
                    if text(from) == "mid" { (low, high) = (start + 3, start + 6) }
                    if text(from) == "late" { low = start + 6 }
                }
                take(from, at - from + 1)
                mention(low, high, from, at - from + 1)
            } else if word.count == 4, let value = Int(word), Self.isYear(value) {
                let before = free(at - 1) ? text(at - 1) : ""
                let not = free(at - 2) && ["nothing", "no", "not"].contains(text(at - 2))
                if ["before", "pre", "after", "post", "since"].contains(before) {
                    let test: SmartRule.NumberTest
                    switch before {
                    case "before", "pre": test = not ? .atLeast(value) : .atMost(value - 1)
                    case "since": test = not ? .atMost(value - 1) : .atLeast(value)
                    default: test = not ? .atMost(value) : .atLeast(value + 1)
                    }
                    take(not ? at - 2 : at - 1, not ? 3 : 2)
                    add(.number(.year, test))
                } else if !negated(at) {
                    if ["from", "in", "of"].contains(before) { take(at - 1, 1) }
                    take(at, 1)
                    mention(value, value, at, 1)
                }
            } else if let count = found(at, P.phrases("this year")) {
                take(at, count)
                mention(year, year, at, count)
            } else if let count = found(at, P.phrases("last year")) {
                take(at, count)
                mention(year - 1, year - 1, at, count)
            } else if negated(at) {
                continue
            } else if ["new", "newer", "newest", "recent", "latest", "fresh"].contains(word) {
                take(at, 1)
                add(.addedWithin(days: 30))
                order = .newest
            } else if ["old", "older", "classic", "classics", "throwback", "throwbacks", "oldies", "retro", "vintage"].contains(word) {
                take(at, 1)
                if free(at + 1) && text(at + 1) == "school" { take(at + 1, 1) }
                add(.number(.year, .atMost(year - 15)))
            }
        }
        addYears(named)
    }

    // A playlist can ask for one stretch of years only (two rules would leave nothing). Years that touch the
    // first ones ("80s and 90s") join them; any others ("70s and 90s") are said back.
    private mutating func addYears(_ named: [Years]) {
        guard var stretch = named.first?.range else { return }
        var left = Array(named.dropFirst())
        while let index = left.firstIndex(where: {
            $0.range.lowerBound <= stretch.upperBound + 1 && $0.range.upperBound >= stretch.lowerBound - 1
        }) {
            let next = left.remove(at: index).range
            stretch = min(stretch.lowerBound, next.lowerBound)...max(stretch.upperBound, next.upperBound)
        }
        for years in left {
            for at in years.words { take(at, 1, report: true) }
        }
        add(.number(.year, .between(stretch.lowerBound, stretch.upperBound)))
    }

    // The first year of a decade written as "90s", "90's", "1990s" or "nineties".
    private static func decade(_ text: String) -> Int? {
        let names = ["sixties": 1960, "seventies": 1970, "eighties": 1980, "nineties": 1990, "noughties": 2000]
        if let year = names[text] { return year }
        guard text.hasSuffix("s") else { return nil }
        var digits = text.dropLast()
        if digits.hasSuffix("'") { digits = digits.dropLast() }
        guard let value = Int(digits), value >= 0, value % 10 == 0 else { return nil }
        if digits.count == 2 { return value >= 30 ? 1900 + value : 2000 + value }
        return digits.count == 4 && isYear(value) ? value : nil
    }

    // MARK: moods

    mutating func readMoods() {
        var moods: [String] = []
        var slow = false
        var quick = false
        for at in words.indices where free(at) {
            var word = text(at)
            var count = 1
            if let length = found(at, P.phrases("work out", "working out")) {
                (word, count) = ("workout", length)
            } else if let length = found(at, P.phrases("wind down")) {
                (word, count) = ("winddown", length)
            }
            if P.silent.contains(word) {
                take(at, count)
            } else if negated(at) {
                continue   // "not sad" is said back, not turned round
            } else if word == "slow" || word == "slower" {
                take(at, count)
                slow = true
            } else if let values = P.moods[word] {
                take(at, count)
                for mood in values.split(separator: " ").map(String.init) where !moods.contains(mood) { moods.append(mood) }
                if P.quick.contains(word) { quick = true }
            }
        }
        if !moods.isEmpty { add(.mood(moods.joined(separator: " | "))) }
        // A tempo the sentence asked for beats one that comes from a word; "slow" and "workout" cancel out.
        let asked = rules.contains { if case .number(.tempo, _) = $0 { return true } else { return false } }
        if !asked && slow != quick { add(.number(.tempo, slow ? .atMost(100) : .atLeast(115))) }
    }
}
