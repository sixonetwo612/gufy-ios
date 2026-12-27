import Foundation

// Lyrics in another script, read out in Latin letters: Japanese as romaji, Korean by the Revised
// Romanization, Chinese as pinyin, Cyrillic and Greek letter by letter. A port of the desktop's
// romanize.rs. Kanji are read by Apple's Japanese tokenizer. Nothing leaves the phone.
enum Romanize {
    // The Settings switch "Show how it sounds" (on by default).
    static let showKey = "lyrics.sounds"

    enum Script: Equatable {
        case japanese, korean, chinese, cyrillic, greek
    }

    // One word as read: as written, read in kana, and whether it starts a phrase.
    struct Word: Equatable {
        var shown: String
        var reading: String
        var phraseStart: Bool
    }

    // MARK: - Which script

    static func isKana(_ c: Unicode.Scalar) -> Bool {
        switch c.value {
        case 0x3041...0x309F, 0x30A0...0x30FF, 0x31F0...0x31FF: return true
        default: return false
        }
    }

    static func isHan(_ c: Unicode.Scalar) -> Bool {
        switch c.value {
        case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0xF900...0xFAFF, 0x20000...0x2A6DF: return true
        default: return false
        }
    }

    static func isHangul(_ c: Unicode.Scalar) -> Bool {
        return (0xAC00...0xD7A3).contains(c.value)
    }

    // Kana make a song Japanese whatever else is in it; a few letters of another script among
    // English ones are not enough.
    static func script(of lines: [String]) -> Script? {
        var kana = 0, han = 0, hangul = 0, cyrillic = 0, greek = 0
        for line in lines {
            for c in line.unicodeScalars where c.value >= 0x370 {
                if isKana(c) { kana += 1 }
                else if isHan(c) { han += 1 }
                else if isHangul(c) { hangul += 1 }
                else if (0x400...0x4FF).contains(c.value) { cyrillic += 1 }
                else if (0x370...0x3FF).contains(c.value) || (0x1F00...0x1FFF).contains(c.value) { greek += 1 }
            }
        }
        if kana >= 2 { return .japanese }
        if han >= 2 && han >= hangul && han >= cyrillic { return .chinese }
        let most: [(count: Int, script: Script)] = [(hangul, .korean), (cyrillic, .cyrillic), (greek, .greek)]
        return most.filter { $0.count >= 3 }.max { $0.count < $1.count }?.script
    }

    // MARK: - Reading lines

    // Each line read out; nil when there is nothing to show. Same count as the input.
    static func lines(_ lines: [String]) -> [String?] {
        guard let script = script(of: lines) else { return lines.map { _ in nil } }
        var pinyin: [Unicode.Scalar: String] = [:]   // each character looked up once
        return lines.map { read($0, as: script, pinyin: &pinyin) }
    }

    // One line in a known script.
    static func line(_ text: String, as script: Script) -> String? {
        var pinyin: [Unicode.Scalar: String] = [:]
        return read(text, as: script, pinyin: &pinyin)
    }

    private static func read(_ original: String, as script: Script, pinyin: inout [Unicode.Scalar: String]) -> String? {
        // Letters written in two parts are put together first, so the tables find them.
        let text = original.precomposedStringWithCanonicalMapping
        let read: String
        switch script {
        case .japanese: read = japanese(text)
        case .korean: read = korean(text)
        case .chinese: read = chinese(text, known: &pinyin)
        case .cyrillic: read = letters(text, cyrillicTable)
        case .greek: read = greek(text)
        }
        let neat = tidy(read)
        let plain = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return neat.isEmpty || neat == plain ? nil : neat
    }

    // Single spaces, none before a stop or a comma, none just inside brackets.
    static func tidy(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for c in text.unicodeScalars {
            if c.properties.isWhitespace {
                if let last = out.last, last != " ", last != "(" { out.append(" ") }
                continue
            }
            if ",.!?):;".unicodeScalars.contains(c), out.last == " " { out.removeLast() }
            out.append(c)
        }
        if out.last == " " { out.removeLast() }
        return String(out)
    }

    // Japanese and Chinese punctuation, and full-width letters and numbers, as their plain forms.
    private static let plainMarks: [Unicode.Scalar: String] = [
        "、": ", ", "，": ", ", "。": ". ", "．": ". ", "！": "! ", "？": "? ",
        "「": "\"", "」": "\"", "『": "\"", "』": "\"", "“": "\"", "”": "\"",
        "（": " (", "）": ") ", "～": "~", "〜": "~", "・": " ", "\u{3000}": " ",
        "：": ": ", "；": "; ", "…": "..."
    ]

    private static func pushOther(_ out: inout String, _ c: Unicode.Scalar) {
        if let mark = plainMarks[c] {
            out += mark
        } else if (0xFF01...0xFF5E).contains(c.value), let narrow = Unicode.Scalar(c.value - 0xFEE0) {
            out.unicodeScalars.append(narrow)
        } else {
            out.unicodeScalars.append(c)
        }
    }

    // MARK: - Japanese

    // Katakana as hiragana; anything else as it was.
    private static func toHiragana(_ c: Unicode.Scalar) -> Unicode.Scalar {
        guard (0x30A1...0x30F6).contains(c.value), let h = Unicode.Scalar(c.value - 0x60) else { return c }
        return h
    }

    private static let syllables: [Unicode.Scalar: String] = [
        "あ": "a", "ぁ": "a", "い": "i", "ぃ": "i", "う": "u", "ぅ": "u", "え": "e", "ぇ": "e", "お": "o", "ぉ": "o",
        "か": "ka", "ゕ": "ka", "き": "ki", "く": "ku", "け": "ke", "ゖ": "ke", "こ": "ko",
        "が": "ga", "ぎ": "gi", "ぐ": "gu", "げ": "ge", "ご": "go",
        "さ": "sa", "し": "shi", "す": "su", "せ": "se", "そ": "so",
        "ざ": "za", "じ": "ji", "ず": "zu", "ぜ": "ze", "ぞ": "zo",
        "た": "ta", "ち": "chi", "つ": "tsu", "て": "te", "と": "to",
        "だ": "da", "ぢ": "ji", "づ": "zu", "で": "de", "ど": "do",
        "な": "na", "に": "ni", "ぬ": "nu", "ね": "ne", "の": "no",
        "は": "ha", "ひ": "hi", "ふ": "fu", "へ": "he", "ほ": "ho",
        "ば": "ba", "び": "bi", "ぶ": "bu", "べ": "be", "ぼ": "bo",
        "ぱ": "pa", "ぴ": "pi", "ぷ": "pu", "ぺ": "pe", "ぽ": "po",
        "ま": "ma", "み": "mi", "む": "mu", "め": "me", "も": "mo",
        "や": "ya", "ゃ": "ya", "ゆ": "yu", "ゅ": "yu", "よ": "yo", "ょ": "yo",
        "ら": "ra", "り": "ri", "る": "ru", "れ": "re", "ろ": "ro",
        "わ": "wa", "ゎ": "wa", "ゐ": "i", "ゑ": "e", "を": "o", "ゔ": "vu"
    ]

    // A small ya, yu or yo joins the i-sound before it: ki and small ya are kya.
    private static let smallY: [Unicode.Scalar: String] = ["ゃ": "a", "ゅ": "u", "ょ": "o"]
    // Small vowels make sounds Japanese did not have: fu and small a are fa.
    private static let smallVowels: [Unicode.Scalar: String] = ["ぁ": "a", "ぃ": "i", "ぅ": "u", "ぇ": "e", "ぉ": "o"]

    private static func isVowel(_ c: Character) -> Bool {
        return "aeiou".contains(c)
    }

    // Kana in Hepburn romaji: long vowels doubled as written (toukyou), a small tsu doubles the
    // next sound, n before a vowel kept apart (shin'ya). Anything else is left as it is.
    static func kanaToRomaji(_ text: String) -> String {
        let letters = text.unicodeScalars.map(toHiragana)
        var out = ""
        var double = false
        var at = 0
        while at < letters.count {
            let letter = letters[at]
            if letter == "っ" {
                double = true
                at += 1
                continue
            }
            if letter == "ー" {
                if let last = out.last, isVowel(last) { out.append(last) }
                at += 1
                continue
            }
            if letter == "ん" {
                out += "n"
                if at + 1 < letters.count, let first = syllables[letters[at + 1]]?.first, isVowel(first) || first == "y" {
                    out += "'"
                }
                double = false
                at += 1
                continue
            }
            guard var sound = syllables[letter] else {
                double = false
                pushOther(&out, letter)
                at += 1
                continue
            }
            if at + 1 < letters.count {
                let next = letters[at + 1]
                if let vowel = smallY[next], sound.count >= 2, sound.hasSuffix("i") {
                    sound.removeLast()
                    if !["sh", "ch", "j"].contains(sound) { sound += "y" }
                    sound += vowel
                    at += 1
                } else if let vowel = smallVowels[next], smallVowels[letter] == nil {
                    // A vowel on its own (u) takes a w: wi, we, wo.
                    if sound.count == 1 { sound = "w" } else { sound.removeLast() }
                    sound += vowel
                    at += 1
                }
            }
            if double {
                double = false
                sound = doubled(sound)
            }
            out += sound
            at += 1
        }
        return out
    }

    // The sound after a small tsu: its first consonant twice (tch for ch).
    private static func doubled(_ sound: String) -> String {
        if sound.hasPrefix("ch") { return "t" + sound }
        guard let first = sound.first, first.isLetter, !isVowel(first) else { return sound }
        return String(first) + sound
    }

    // Particles are written apart from the word before them.
    private static let particles: Set<String> = [
        "は", "が", "を", "に", "へ", "で", "と", "の", "も", "や", "か", "ね", "よ",
        "から", "まで", "より", "って", "けど", "しか", "だけ", "ので", "のに"
    ]

    // Verb and adjective endings run on from the word before (Apple doesn't say where phrases start).
    private static let endings: Set<String> = [
        "た", "たい", "たく", "たかっ", "たかった", "たら", "たり", "て", "てる", "てた", "てい", "ている", "ていた",
        "ます", "まし", "ました", "ませ", "ません", "ましょ", "ましょう", "ない", "なく", "なかっ", "なかった",
        "れ", "れる", "れた", "られ", "られる", "られた", "せる", "させ", "させる", "ちゃ", "ちゃう", "ちゃっ",
        "ちゃった", "じゃう", "う", "よう", "ば", "ながら", "ん", "る", "っ"
    ]

    // After a verb cut at ん the past and te forms run on: 呼ん+だ is yonda, 飲ん+で is nonde.
    private static let voicedEndings: Set<String> = ["だ", "で", "だら", "だり", "でる", "でた", "でい", "でいる", "でいた"]

    // A verb starts with a kanji and ends in ん; names and people (兄さん, 姉ちゃん) are not verbs.
    private static func isCutVerb(_ shown: String) -> Bool {
        guard let first = shown.unicodeScalars.first, isHan(first), shown.hasSuffix("ん") else { return false }
        return !["さん", "ちゃん", "くん"].contains { shown.hasSuffix($0) }
    }

    // Words set apart the way romaji lyrics are: a space between phrases and before and after
    // particles, the rest of a phrase run together.
    static func spaced(_ words: [Word]) -> String {
        var out = ""
        var afterParticle = false
        var double = false   // the word before ended in a small tsu
        for (index, word) in words.enumerated() {
            if word.shown.allSatisfy({ $0.isWhitespace }) {
                out += " "
                double = false
                continue
            }
            var reading = word.reading.unicodeScalars.contains(where: isKana) ? word.reading : word.shown
            let runsOn = index > 0 && voicedEndings.contains(word.shown) && isCutVerb(words[index - 1].shown)
            let particle = index > 0 && !runsOn && !word.phraseStart && particles.contains(word.shown)
            let tsu = word.shown.hasSuffix("っ") || word.shown.hasSuffix("ッ")
            if tsu && reading.hasSuffix("つ") { reading.removeLast() }
            var sound: String
            if particle && word.shown == "は" { sound = "wa" }
            else if particle && word.shown == "へ" { sound = "e" }
            else { sound = kanaToRomaji(reading) }
            if double { sound = doubled(sound) }
            let joins = index > 0 && (runsOn || !word.phraseStart) && !particle && !afterParticle
                && (sound.isEmpty || sound.first?.isLetter == true || sound.first?.isNumber == true)
            if !joins && !out.isEmpty && !double { out += " " }
            out += sound
            afterParticle = particle
            double = tsu
        }
        return out
    }

    private static func japanese(_ text: String) -> String {
        let words = words(in: text)
        return words.isEmpty ? kanaOnly(text) : spaced(words)
    }

    // The line cut into words by Apple's Japanese tokenizer, kanji with their reading in kana.
    private static func words(in text: String) -> [Word] {
        let whole = text as NSString
        guard whole.length > 0,
              let tokenizer = CFStringTokenizerCreate(kCFAllocatorDefault, text as CFString,
                                                      CFRange(location: 0, length: whole.length),
                                                      kCFStringTokenizerUnitWordBoundary,
                                                      Locale(identifier: "ja_JP") as CFLocale)
        else { return [] }
        var words: [Word] = []
        var end = 0
        var afterGap = true
        // Adds a piece of the line; spaces and punctuation make the next word start a phrase.
        func add(_ shown: String, reading: String) {
            if shown.isEmpty { return }
            let isWord = shown.contains { $0.isLetter || $0.isNumber }
            let runsOn = particles.contains(shown) || endings.contains(shown)
            if shown.allSatisfy({ $0.isWhitespace }) {
                words.append(Word(shown: " ", reading: "", phraseStart: true))
            } else {
                words.append(Word(shown: shown, reading: reading, phraseStart: isWord && (afterGap || !runsOn)))
            }
            afterGap = !isWord
        }
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            guard range.location >= end, range.length > 0, range.location + range.length <= whole.length else { continue }
            if range.location > end {
                add(whole.substring(with: NSRange(location: end, length: range.location - end)), reading: "")
            }
            let shown = whole.substring(with: NSRange(location: range.location, length: range.length))
            var reading = ""
            // Only kanji need the tokenizer's reading; kana are spelled from what is written.
            if shown.unicodeScalars.contains(where: { isHan($0) || $0 == "々" }),
               let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String {
                reading = kana(fromLatin: latin)
            }
            add(shown, reading: reading)
            end = range.location + range.length
        }
        if end < whole.length { add(whole.substring(from: end), reading: "") }
        return words
    }

    // Apple's Latin reading back to hiragana, long vowels written out first (tōkyō is toukyou).
    private static func kana(fromLatin latin: String) -> String {
        var plain = latin.lowercased().precomposedStringWithCanonicalMapping
        for (long, two) in [("ā", "aa"), ("ī", "ii"), ("ū", "uu"), ("ē", "ee"), ("ō", "ou")] {
            plain = plain.replacingOccurrences(of: long, with: two)
        }
        return plain.applyingTransform(.latinToHiragana, reverse: false) ?? ""
    }

    // Without kanji readings: the kana spelled out, each run of kanji kept and set apart by spaces.
    static func kanaOnly(_ text: String) -> String {
        var out = ""
        var run = String.UnicodeScalarView()
        var runIsHan = false
        func flush() {
            if run.isEmpty { return }
            let piece = runIsHan ? String(run) : kanaToRomaji(String(run))
            run = String.UnicodeScalarView()
            if let last = out.last, last != " ", let first = piece.first, !" ,.!?".contains(first) { out += " " }
            out += piece
        }
        for c in text.unicodeScalars {
            let han = isHan(c) || c == "々"
            if han != runIsHan {
                flush()
                runIsHan = han
            }
            run.append(c)
        }
        flush()
        return out
    }

    // MARK: - Korean

    private static let initials = ["g", "kk", "n", "d", "tt", "r", "m", "b", "pp", "s", "ss", "", "j", "jj", "ch", "k", "t", "p", "h"]
    private static let vowels = ["a", "ae", "ya", "yae", "eo", "e", "yeo", "ye", "o", "wa", "wae", "oe", "yo", "u", "wo", "we", "wi", "yu", "eu", "ui", "i"]
    private static let finals = ["", "k", "k", "k", "n", "n", "n", "t", "l", "k", "m", "l", "l", "l", "p", "l", "m", "p", "p", "t", "t", "ng", "t", "t", "k", "t", "p", "t"]
    // A final before a syllable that starts silent carries over: what stays, and what moves.
    private static let carriedOver: [(stays: String, moves: String)] = [
        ("", ""), ("", "g"), ("", "kk"), ("k", "s"), ("", "n"), ("n", "j"), ("", "n"), ("", "d"), ("", "r"),
        ("l", "g"), ("l", "m"), ("l", "b"), ("l", "s"), ("l", "t"), ("l", "p"), ("", "r"), ("", "m"), ("", "b"),
        ("p", "s"), ("", "s"), ("", "ss"), ("ng", ""), ("", "j"), ("", "ch"), ("", "k"), ("", "t"), ("", "p"), ("", "")
    ]
    private static let silentInitial = 11
    private static let rieulInitial = 5
    private static let rieulFinal = 8
    private static let nieunFinal = 4

    // A hangul syllable split into its first sound, vowel and last sound.
    private static func jamo(_ c: Unicode.Scalar) -> (initial: Int, vowel: Int, last: Int)? {
        guard isHangul(c) else { return nil }
        let index = Int(c.value) - 0xAC00
        return (index / 588, (index % 588) / 28, index % 28)
    }

    // Revised Romanization, with final carry-over (hangugeo) and two ㄹ sounds as ll.
    static func korean(_ text: String) -> String {
        let letters = Array(text.unicodeScalars)
        var out = ""
        var carried: String?
        var rieulBefore = false
        for (at, letter) in letters.enumerated() {
            guard let now = jamo(letter) else {
                carried = nil
                rieulBefore = false
                pushOther(&out, letter)
                continue
            }
            if let sound = carried, now.initial == silentInitial {
                out += sound
            } else if now.initial == rieulInitial && rieulBefore {
                out += "l"
            } else {
                out += initials[now.initial]
            }
            carried = nil
            out += vowels[now.vowel]
            let next = at + 1 < letters.count ? jamo(letters[at + 1]) : nil
            rieulBefore = false
            if let next = next, next.initial == silentInitial, now.last != 0 {
                out += carriedOver[now.last].stays
                carried = carriedOver[now.last].moves
            } else if let next = next, next.initial == rieulInitial, now.last == rieulFinal || now.last == nieunFinal {
                out += "l"
                rieulBefore = true
            } else {
                out += finals[now.last]
            }
        }
        return out
    }

    // MARK: - Chinese

    // Pinyin with tone marks, one character at a time, as on the desktop.
    private static func chinese(_ text: String, known: inout [Unicode.Scalar: String]) -> String {
        var out = ""
        for c in text.unicodeScalars {
            var reading = ""
            if isHan(c) {
                if let seen = known[c] {
                    reading = seen
                } else {
                    let letter = String(c)
                    let latin = letter.applyingTransform(.mandarinToLatin, reverse: false) ?? letter
                    reading = latin == letter ? "" : latin.trimmingCharacters(in: .whitespaces)
                    known[c] = reading
                }
            }
            if reading.isEmpty {
                pushOther(&out, c)
            } else {
                if !out.isEmpty && out.unicodeScalars.last != " " { out += " " }
                out += reading
                out += " "
            }
        }
        return out
    }

    // MARK: - Cyrillic and Greek

    private static let cyrillicTable: [Unicode.Scalar: String] = [
        "а": "a", "б": "b", "в": "v", "г": "g", "ґ": "g", "д": "d", "е": "e", "ё": "yo", "є": "ye", "ж": "zh",
        "з": "z", "и": "i", "і": "i", "ї": "yi", "й": "y", "к": "k", "л": "l", "м": "m", "н": "n", "о": "o",
        "п": "p", "р": "r", "с": "s", "т": "t", "у": "u", "ф": "f", "х": "kh", "ц": "ts", "ч": "ch", "ш": "sh",
        "щ": "shch", "ъ": "", "ы": "y", "ь": "", "э": "e", "ю": "yu", "я": "ya", "ђ": "dj", "ј": "j", "љ": "lj",
        "њ": "nj", "ћ": "c", "џ": "dz", "ў": "w"
    ]

    private static let greekTable: [Unicode.Scalar: String] = [
        "α": "a", "ά": "a", "β": "v", "γ": "g", "δ": "d", "ε": "e", "έ": "e", "ζ": "z", "η": "i", "ή": "i",
        "θ": "th", "ι": "i", "ί": "i", "ϊ": "i", "ΐ": "i", "κ": "k", "λ": "l", "μ": "m", "ν": "n", "ξ": "x",
        "ο": "o", "ό": "o", "π": "p", "ρ": "r", "σ": "s", "ς": "s", "τ": "t", "υ": "y", "ύ": "y", "ϋ": "y",
        "ΰ": "y", "φ": "f", "χ": "ch", "ψ": "ps", "ω": "o", "ώ": "o"
    ]

    // Spelled out by a table of lower-case letters; a capital stays a capital.
    private static func letters(_ text: String, _ table: [Unicode.Scalar: String]) -> String {
        var out = ""
        for c in text.unicodeScalars {
            let lower = String(c).lowercased().unicodeScalars.first ?? c
            guard let sound = table[lower] else {
                pushOther(&out, c)
                continue
            }
            if lower != c {
                out += sound.prefix(1).uppercased() + String(sound.dropFirst())
            } else {
                out += sound
            }
        }
        return out
    }

    // Greek, with ου said as ou rather than letter by letter.
    private static func greek(_ text: String) -> String {
        let joined = text
            .replacingOccurrences(of: "ου", with: "\u{E000}", options: .literal)
            .replacingOccurrences(of: "Ου", with: "\u{E001}", options: .literal)
            .replacingOccurrences(of: "ού", with: "\u{E000}", options: .literal)
        return letters(joined, greekTable)
            .replacingOccurrences(of: "\u{E000}", with: "ou", options: .literal)
            .replacingOccurrences(of: "\u{E001}", with: "Ou", options: .literal)
    }
}

// Reads a song's lines off the main thread, once: the last few songs are kept.
actor RomanizeCache {
    static let shared = RomanizeCache()
    private var saved: [[String]: [String?]] = [:]

    func lines(_ texts: [String]) -> [String?] {
        if let done = saved[texts] { return done }
        let done = Romanize.lines(texts)
        if saved.count >= 20 { saved.removeAll() }
        saved[texts] = done
        return done
    }
}
