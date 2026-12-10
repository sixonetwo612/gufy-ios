import XCTest
@testable import GufyPlayer

// Batch 9e, L2: pins AlbumStory. Skipped until L2 builds it (remove the skip line in setUpWithError).
final class AlbumStoryTests: XCTestCase {
    override func setUpWithError() throws {
        throw XCTSkip("9e L2: AlbumStory not built yet")
    }

    private func song(_ title: String, notes: String, row: Int) -> TrackerSong {
        TrackerSong(title: title, displayTitle: title, emoji: nil, length: nil, leakDate: nil, kind: nil,
                    tags: [], notes: notes, link: nil, playableLink: nil, row: row, cells: [])
    }

    private func era(_ name: String, names: [String] = [], story: String = "", songs: [TrackerSong] = []) -> TrackerEra {
        TrackerEra(name: name, subtitle: "", names: names, story: story, timeline: "", counts: "", songs: songs)
    }

    func testMatchEra() {
        let eras = [era("Vultures"), era("BULLY "), era("Other", names: ["Bully"])]
        XCTAssertEqual(AlbumStory.matchEra(albumTitle: "Bully", eras: eras)?.name, "BULLY ")
        XCTAssertEqual(AlbumStory.matchEra(albumTitle: "Bullý", eras: eras)?.name, "BULLY ")
        XCTAssertEqual(AlbumStory.matchEra(albumTitle: "Donda", eras: [era("Y"), era("Z", names: ["donda"])])?.name, "Z")
        XCTAssertNil(AlbumStory.matchEra(albumTitle: "Nope", eras: eras))
        XCTAssertNil(AlbumStory.matchEra(albumTitle: "", eras: eras))
    }

    func testFirstSentence() {
        XCTAssertEqual(AlbumStory.firstSentence("Made in Tokyo. Then lost."), "Made in Tokyo.")
        XCTAssertEqual(AlbumStory.firstSentence("  Wow! More.  "), "Wow!")
        XCTAssertEqual(AlbumStory.firstSentence("Why? Because."), "Why?")
        XCTAssertEqual(AlbumStory.firstSentence("No stop here"), "No stop here")
        XCTAssertEqual(AlbumStory.firstSentence(""), "")
        let long = String(repeating: "word ", count: 40)
        let want = Array(repeating: "word", count: 27).joined(separator: " ") + "…"
        XCTAssertEqual(AlbumStory.firstSentence(long), want)
        XCTAssertEqual(want.count, 135)
    }

    func testCards() {
        let tracks = [Track(key: "1", title: "Intro", year: 2024),
                      Track(key: "2", title: "Carnival", year: 2024),
                      Track(key: "3", title: "Outro", year: 2024)]
        let e = era("Bully", story: "Recorded in Tokyo. Then more.",
                    songs: [song("CARNIVAL", notes: "Played live first. Later cut.", row: 0)])
        let cards = AlbumStory.cards(tracks: tracks, albumYear: 2025, era: e, eraPicture: "https://x/p.jpg",
                                     plays: ["2": 1, "3": 4])
        XCTAssertEqual(cards.count, 3)
        XCTAssertEqual(cards[0], StoryCard(id: "1", heading: "Song 1 of 3", title: "Intro",
                                           facts: ["Recorded in Tokyo.", "First time you hear it"],
                                           pictureURL: "https://x/p.jpg"))
        XCTAssertEqual(cards[1].facts, ["Played live first.", "You've played it once"])
        XCTAssertEqual(cards[1].heading, "Song 2 of 3")
        XCTAssertEqual(cards[2].facts, ["You've played it 4 times", "Last song of the album"])
    }

    func testCardsWithoutEra() {
        let one = AlbumStory.cards(tracks: [Track(key: "a", title: "Solo", year: 1999)], albumYear: nil,
                                   era: nil, eraPicture: nil, plays: [:])
        XCTAssertEqual(one, [StoryCard(id: "a", heading: "Song 1 of 1", title: "Solo",
                                       facts: ["Released in 1999", "First time you hear it"], pictureURL: nil)])
        let noYear = AlbumStory.cards(tracks: [Track(key: "b", title: "B")], albumYear: nil, era: nil,
                                      eraPicture: nil, plays: ["b": 2])
        XCTAssertEqual(noYear.first?.facts, ["You've played it 2 times"])
        XCTAssertEqual(AlbumStory.cards(tracks: [], albumYear: 2020, era: nil, eraPicture: nil, plays: [:]), [])
    }
}
