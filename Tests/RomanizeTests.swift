import XCTest
@testable import GufyPlayer

// The desktop's romanize.rs test cases, with the same strings.
final class RomanizeTests: XCTestCase {
    func testKanaAreSpelledOutInHepburn() {
        let cases = [("がっこう", "gakkou"), ("ちょっと", "chotto"), ("まっちゃ", "matcha"), ("きょうと", "kyouto"),
                     ("しゃしん", "shashin"), ("しんや", "shin'ya"), ("かんぱい", "kanpai"), ("ラーメン", "raamen"),
                     ("ファン", "fan"), ("パーティー", "paatii"), ("ウィスキー", "wisukii"), ("チェック", "chekku"),
                     ("ヴァイオリン", "vaiorin"), ("baby ね", "baby ne"), ("「さよなら」、", "\"sayonara\", ")]
        for (kana, romaji) in cases {
            XCTAssertEqual(Romanize.kanaToRomaji(kana), romaji, kana)
        }
    }

    func testParticlesStandApartAndAPhraseRunsTogether() {
        func word(_ shown: String, _ reading: String, _ start: Bool) -> Romanize.Word {
            return Romanize.Word(shown: shown, reading: reading, phraseStart: start)
        }
        XCTAssertEqual(Romanize.spaced([word("君", "きみ", true), word("の", "の", false), word("名", "な", true), word("は", "は", false)]),
                       "kimi no na wa")
        let words = [word("東京", "とうきょう", true), word("に", "に", false), word("行き", "いき", true),
                     word("たい", "たい", false), word("、", "、", false)]
        XCTAssertEqual(Romanize.tidy(Romanize.spaced(words)), "toukyou ni ikitai,")
        // A small tsu at the end of one word doubles the start of the next.
        XCTAssertEqual(Romanize.spaced([word("行っ", "いっ", true), word("て", "て", false)]), "itte")
        // The voiced past and te forms run on after a verb, never after a person or a noun.
        XCTAssertEqual(Romanize.spaced([word("呼ん", "よん", true), word("だ", "だ", true)]), "yonda")
        XCTAssertEqual(Romanize.spaced([word("楽しん", "たのしん", true), word("で", "で", false)]), "tanoshinde")
        XCTAssertEqual(Romanize.spaced([word("兄さん", "にいさん", true), word("だ", "だ", true)]), "niisan da")
        XCTAssertEqual(Romanize.spaced([word("本", "ほん", true), word("で", "で", false)]), "hon de")
    }

    func testHangulFollowsTheRevisedRomanization() {
        let cases = [("안녕하세요", "annyeonghaseyo"), ("사랑해", "saranghae"), ("한국어", "hangugeo"), ("좋아", "joa"),
                     ("괜찮아", "gwaenchana"), ("읽어", "ilgeo"), ("신라", "silla"), ("서울 is", "seoul is")]
        for (hangul, romaji) in cases {
            XCTAssertEqual(Romanize.korean(hangul), romaji, hangul)
        }
    }

    func testChineseCyrillicAndGreekAreReadOut() {
        XCTAssertEqual(Romanize.line("我爱你", as: .chinese), "wǒ ài nǐ")
        XCTAssertEqual(Romanize.line("你好，世界！", as: .chinese), "nǐ hǎo, shì jiè!")
        XCTAssertEqual(Romanize.line("Привет, мир", as: .cyrillic), "Privet, mir")
        XCTAssertEqual(Romanize.line("Щука и ёжик", as: .cyrillic), "Shchuka i yozhik")
        XCTAssertEqual(Romanize.line("Καλημέρα κόσμε", as: .greek), "Kalimera kosme")
        XCTAssertEqual(Romanize.line("Πού είσαι", as: .greek), "Pou eisai")
        XCTAssertNil(Romanize.line("Just English", as: .cyrillic))
    }

    func testTheScriptIsToldFromTheLyrics() {
        XCTAssertEqual(Romanize.script(of: ["君の名は", "Baby baby"]), .japanese)
        XCTAssertEqual(Romanize.script(of: ["东京", "我爱你"]), .chinese)
        XCTAssertEqual(Romanize.script(of: ["사랑해 baby"]), .korean)
        XCTAssertEqual(Romanize.script(of: ["Я тебя люблю"]), .cyrillic)
        XCTAssertEqual(Romanize.script(of: ["Σ' αγαπώ"]), .greek)
        XCTAssertNil(Romanize.script(of: ["Just English", "and a café"]))
        XCTAssertNil(Romanize.script(of: ["Yeah, Tokyo 東"]))
    }

    func testWithoutAKanjiReadingTheKanaAreSpelledOutAndTheKanjiKept() {
        XCTAssertEqual(Romanize.kanaOnly("東京に行きたい"), "東京 ni 行 kitai")
        XCTAssertEqual(Romanize.kanaOnly("ありがとう、日本"), "arigatou, 日本")
        XCTAssertEqual(Romanize.tidy(Romanize.kanaOnly("君の名は")), "君 no 名 ha")
    }

    // Apple's reader may word things differently from Windows' (long vowels, spacing), so only
    // what must hold is asserted: kanji are read, and the particles sound right.
    func testAppleReadsKanji() {
        let read = Romanize.lines(["東京", "君の名は", "東京に行きたい", "静かな海の風", "君の名前を呼んだ", "ゆっくり歩こう"])
        print("ROMANIZE japanese: \(read)")
        XCTAssertEqual(read.count, 6)
        let all = read.compactMap { $0 }
        XCTAssertEqual(all.count, 6)
        XCTAssertFalse(all.joined().unicodeScalars.contains { Romanize.isHan($0) || Romanize.isKana($0) })
        guard all.count == 6 else { return }
        XCTAssertTrue(all[0].hasPrefix("to"), all[0])
        XCTAssertTrue(all[1].hasPrefix("kimi no "), all[1])
        XCTAssertTrue(all[1].hasSuffix(" wa"), all[1])
        XCTAssertTrue(all[2].contains(" ni "), all[2])
    }

    func testAMixedSongKeepsItsCount() {
        let song = ["Привет, мир", "Hello again", "", "🎵🎵", "Я тебя люблю"]
        XCTAssertEqual(Romanize.lines(song), ["Privet, mir", nil, nil, nil, "Ya tebya lyublyu"])
    }

    func testEnglishHasNothingToShow() {
        XCTAssertEqual(Romanize.lines(["Just English", "", "and a café"]), [nil, nil, nil])
        XCTAssertEqual(Romanize.lines([]), [])
    }

    func testOddLinesDoNotCrash() {
        let odd = ["", "   ", "っ", "ー", "ん", "ゃ", "🎵 あい 🎵", String(repeating: "漢字かな ", count: 500), "한ㄱ", "(　)"]
        XCTAssertEqual(Romanize.lines(odd).count, odd.count)
    }

    func testTwoHundredLinesAreQuick() {
        _ = Romanize.lines(["君の名は"])   // Apple's reader loads its dictionary once
        let songs = [Array(repeating: "東京に行きたい、君の名は", count: 200),
                     Array(repeating: "我爱你你好世界东京", count: 200),
                     Array(repeating: "Just some English words here", count: 200)]
        for song in songs {
            let start = Date()
            XCTAssertEqual(Romanize.lines(song).count, 200)
            // Runs off the main thread, once per song. CI's shared Macs take about 1.1 s, so 3 s catches a real slowdown only.
            XCTAssertLessThan(Date().timeIntervalSince(start), 3.0, song[0])
        }
    }
}
