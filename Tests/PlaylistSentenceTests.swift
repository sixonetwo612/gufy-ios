import XCTest
@testable import GufyPlayer

// Pins reading a smart playlist from a sentence (Sources/Core/PlaylistSentence.swift).
final class PlaylistSentenceTests: XCTestCase {
    private let known = PlaylistSentence.Known(
        artists: ["Nas", "Mobb Deep", "Drake", "Future", "Lil Uzi Vert", "Lil", "Yes", "Kendrick Lamar", "Jay-Z", "Nasty C"],
        genres: ["Hip-Hop", "Rock", "Lo-Fi", "R&B", "Jazz", "Trap"], year: 2026)

    private func read(_ sentence: String) -> PlaylistSentence.Understood {
        PlaylistSentence.read(sentence, known: known)
    }

    // The sentence gives exactly these rules (in any order), and nothing is left over.
    private func check(_ sentence: String, _ rules: [SmartRule], unknown: [String] = [],
                       file: StaticString = #filePath, line: UInt = #line) {
        let made = read(sentence)
        XCTAssertEqual(made.rules.map { "\($0)" }.sorted(), rules.map { "\($0)" }.sorted(), sentence, file: file, line: line)
        XCTAssertEqual(made.unknown, unknown, sentence, file: file, line: line)
    }

    func testTheHeadlineSentence() {
        check("chill 90s hip hop by Nas and Mobb Deep, nothing over 100 bpm", [
            .mood("chill | calm"), .number(.year, .between(1990, 1999)), .text(.genre, .contains, "Hip-Hop"),
            .text(.artist, .exactly, "Nas | Mobb Deep"), .number(.tempo, .atMost(100)),
        ])
        let made = read("chill 90s hip-hop")
        XCTAssertEqual(made.match, .all)
        XCTAssertEqual(made.order, .shuffleDaily)
        XCTAssertNil(made.limit)
    }

    func testMoods() {
        for word in ["chill", "relaxed", "rainy"] { check(word, [.mood("chill | calm")]) }
        check("sleep", [.mood("calm")])
        check("study music", [.mood("chill | calm")])
        check("focus", [.mood("chill | calm")])
        check("sad songs", [.mood("melancholy | dark")])
        check("heartbreak", [.mood("melancholy | dark")])
        check("slow songs", [.number(.tempo, .atMost(100))])
        for word in ["hype", "party", "dance"] { check(word, [.mood("energetic | intense")]) }
        for word in ["workout", "gym", "running"] {
            check(word, [.mood("energetic | intense"), .number(.tempo, .atLeast(115))])
        }
        for word in ["happy", "summer", "sunny"] { check(word, [.mood("happy | energetic")]) }
        check("drive commute cooking", [])
        check("dark", [.mood("dark")])
        check("chill party", [.mood("chill | calm | energetic | intense")])
        check("workout under 100 bpm", [.mood("energetic | intense"), .number(.tempo, .atMost(100))])
        check("not sad", [], unknown: ["sad"])
    }

    func testTempoAndMinutes() {
        for words in ["over", "above", "faster than"] { check("\(words) 120 bpm", [.number(.tempo, .atLeast(120))]) }
        for words in ["under", "below", "nothing over", "no more than"] {
            check("\(words) 100 bpm", [.number(.tempo, .atMost(100))])
        }
        check("nothing over 100", [.number(.tempo, .atMost(100))])
        check("120-140 bpm", [.number(.tempo, .between(120, 140))])
        check("120-140bpm", [.number(.tempo, .between(120, 140))])
        check("between 120 and 140 bpm", [.number(.tempo, .between(120, 140))])
        check("around 120 bpm", [.number(.tempo, .between(115, 125))])
        check("120bpm", [.number(.tempo, .between(115, 125))])
        check("over 6 minutes", [.number(.minutes, .atLeast(6))])
        check("songs under 3 minutes", [.number(.minutes, .atMost(3))])
        check("between 3 and 5 minutes", [.number(.minutes, .between(3, 5))])
        check("around 10 minutes", [.number(.minutes, .between(5, 15))])
        check("100 bpm or less", [.number(.tempo, .atMost(100))])
    }

    func testYears() {
        check("90s", [.number(.year, .between(1990, 1999))])
        check("'90s", [.number(.year, .between(1990, 1999))])
        check("80s and 90s", [.number(.year, .between(1980, 1999))])
        check("late 90s", [.number(.year, .between(1996, 1999))])
        check("from 1994", [.number(.year, .between(1994, 1994))])
        check("before 2000", [.number(.year, .atMost(1999))])
        check("after 2000", [.number(.year, .atLeast(2001))])
        check("since 2000", [.number(.year, .atLeast(2000))])
        check("this year", [.number(.year, .between(2026, 2026))])
        check("2015 to 2018", [.number(.year, .between(2015, 2018))])
    }

    func testLikedPlayedAddedAndDownloaded() {
        for word in ["liked", "favourites", "favorites"] { check(word, [.liked(true)]) }
        check("not liked", [.liked(false)])
        check("never played", [.number(.plays, .atMost(0))])
        check("songs I haven't heard", [.number(.plays, .atMost(0))])
        check("haven't heard in a while", [.notPlayedWithin(days: 90)])
        check("not lately", [.notPlayedWithin(days: 90)])
        check("haven't heard in a month", [.notPlayedWithin(days: 30)])
        check("haven't heard in a year", [.notPlayedWithin(days: 365)])
        check("haven't heard in 3 weeks", [.notPlayedWithin(days: 21)])
        check("played this week", [.playedWithin(days: 7)])
        check("played this month", [.playedWithin(days: 30)])
        for words in ["new", "recently added", "added lately"] {
            check(words, [.addedWithin(days: 30)])
            XCTAssertEqual(read(words).order, .newest, words)
        }
        check("most played rock", [.text(.genre, .contains, "Rock")])
        XCTAssertEqual(read("most played rock").order, .mostPlayed)
        check("my most played", [.number(.plays, .atLeast(1))])
        check("downloaded", [.downloaded(true)])
        check("offline", [.downloaded(true)])
        check("not downloaded", [.downloaded(false)])
    }

    func testHowManySongs() {
        XCTAssertEqual(read("20 songs").limit, 20)
        XCTAssertEqual(read("9999 songs").limit, 500)
        XCTAssertEqual(read("two hours").limit, 30)
        XCTAssertEqual(read("an hour of jazz").limit, 15)
        let top = read("top 20")
        XCTAssertEqual(top.limit, 20)
        XCTAssertEqual(top.order, .mostPlayed)
        XCTAssertEqual(top.unknown, [])
    }

    func testArtistsAndGenresAndLeavingOut() {
        for words in ["no", "without", "nothing by", "not"] {
            check("\(words) Drake", [.text(.artist, .exactlyNot, "Drake")])
        }
        for words in ["no", "without"] { check("\(words) jazz", [.text(.genre, .containsNot, "Jazz")]) }
        check("songs like Future, never played", [.text(.artist, .exactly, "Future"), .number(.plays, .atMost(0))])
        check("by Nas, Jay-Z and Mobb Deep", [.text(.artist, .exactly, "Nas | Jay-Z | Mobb Deep")])
        check("lil uzi vert", [.text(.artist, .exactly, "Lil Uzi Vert")])
        check("nasty c", [.text(.artist, .exactly, "Nasty C")])
        check("90s hip hop", [.number(.year, .between(1990, 1999)), .text(.genre, .contains, "Hip-Hop")])
        check("liked songs I haven't heard in a while, no Drake",
              [.liked(true), .notPlayedWithin(days: 90), .text(.artist, .exactlyNot, "Drake")])
    }

    func testWhatThePhoneCannotAskIsSaidBack() {
        check("songs about rain and heartbreak by Drake", [.text(.artist, .exactly, "Drake")],
              unknown: ["about", "rain", "heartbreak"])
        check("produced by Drake", [], unknown: ["produced", "Drake"])
        check("5 stars", [], unknown: ["5", "stars"])
        check("lossless rock", [.text(.genre, .contains, "Rock")], unknown: ["lossless"])
        check("4+ stars", [.liked(true)])
        check("at least 4 stars", [.liked(true)])
    }

    // Ported from the desktop's tests.
    func testDesktopSentences() {
        check("rainy night drive, nothing over 100 BPM", [.mood("chill | calm"), .number(.tempo, .atMost(100))])
        let gym = read("gym 120-140bpm an hour")
        XCTAssertTrue(gym.rules.contains(.number(.tempo, .between(120, 140))))
        XCTAssertFalse(gym.rules.contains(.number(.tempo, .atLeast(115))), "the tempo asked for wins")
        XCTAssertEqual(gym.limit, 15)
        check("yes give me upbeat stuff", [.mood("energetic | intense")], unknown: ["yes"])
        check("songs by Yes", [.text(.artist, .exactly, "Yes")])
        check("xyzzy Plugh", [], unknown: ["xyzzy", "Plugh"])
    }

    func testName() {
        XCTAssertEqual(read("rainy night drive, nothing over 100 BPM!").name, "Rainy night drive, nothing over 100 BPM")
        XCTAssertEqual(read("chill 90s hip hop by Nas and Mobb Deep, nothing over 100 bpm").name,
                       "Chill 90s hip hop by Nas and Mobb Deep")
        XCTAssertEqual(read("  ").name, "")
    }

    func testAnyTextIsSafe() {
        let odd = ["", " ", "...,,,!!!", "-", "'", "&&& +++", "🎧🔥 90s 🎶", "top", "between and", "over", "no", "nothing by",
                   "before", "rated", "5-star", "-star", "s", "'s", "0s", "99999999999999999999 songs",
                   "9223372036854775807 hours", "1000000 years", "not played in 1000000 years", "120- bpm", "+ bpm",
                   String(repeating: "a", count: 10_000), String(repeating: "no by nas 90s ", count: 700),
                   String(repeating: "( ", count: 5_000)]
        for sentence in odd {
            let made = read(sentence)
            XCTAssertEqual(made, read(sentence), "same input, same answer")
            XCTAssertLessThanOrEqual(made.name.count, 41)
            if let limit = made.limit { XCTAssertTrue((1...500).contains(limit)) }
        }
        XCTAssertEqual(read("...,,,!!!").rules, [])
    }
}
