import SwiftUI
import NaturalLanguage
import Translation

// Everything the lyrics screen needs for one song: the text, and the optional translation.
@MainActor
final class LyricsModel: ObservableObject {
    enum State: Equatable {
        case loading
        case ready(lines: [LyricLine], synced: Bool)
        case none
        case failed
    }

    @Published private(set) var state: State = .loading
    // Translated text by line number (only lines that have text).
    @Published private(set) var translated: [Int: String] = [:]
    // A short message when translating is not possible or not needed.
    @Published private(set) var translationNote: String?
    @Published private(set) var isTranslating = false
    // How each line sounds in Latin letters, by line number (nil: nothing to show).
    @Published private(set) var sounds: [String?] = []
    // Setting this makes the system translate (and offer a language download if needed).
    @Published var downloadConfig: TranslationSession.Configuration?

    private let store = LyricsStore(folder: LyricsStore.defaultFolder())
    private var trackKey = ""
    private var language = ""

    // Looks the lyrics up (disk first, then Plex, then LRCLIB if allowed). Called once per song.
    func load(track: Track, server: PlexServer?, provider: LyricsProviding) async {
        trackKey = track.key
        state = .loading
        translated = [:]
        sounds = []
        translationNote = nil
        downloadConfig = nil
        let outcome = await provider.lyrics(for: track, server: server, online: LyricsSettings.onlineEnabled())
        if Task.isCancelled { return }
        switch outcome {
        case .found(let doc):
            let lines = doc.lines
            state = lines.isEmpty ? .none : .ready(lines: lines, synced: doc.kind == .synced)
        case .none: state = .none
        case .failed: state = .failed
        }
    }

    func clearTranslation() {
        downloadConfig = nil
        translationNote = nil
        isTranslating = false
    }

    // Reads the song out in Latin letters, away from the main thread (kept for next time).
    func loadSounds() async {
        guard case .ready(let lines, _) = state else { return }
        let key = trackKey
        let read = await RomanizeCache.shared.lines(lines.map(\.text))
        if key == trackKey { sounds = read }
    }

    // Translates every line in one go, into the phone's language. Only called when the toggle is on.
    func startTranslation() async {
        guard case .ready(let lines, _) = state, !trackKey.isEmpty else { return }
        let target = Locale.current.language
        language = target.minimalIdentifier
        translationNote = nil
        if let saved = store.loadTranslation(trackKey: trackKey, language: language), saved.count == lines.count {
            apply(saved)
            return
        }
        guard let source = detectLanguage(lines) else {
            translationNote = "Could not tell which language this song is in."
            return
        }
        if source.minimalIdentifier == language {
            translationNote = "This song is already in your language."
            return
        }
        // iOS 26 and later can translate quietly, with no screen, once the language is installed.
        if #available(iOS 26.0, *) {
            let status = await LanguageAvailability().status(from: source, to: target)
            if status == .installed {
                let session = TranslationSession(installedSource: source, target: target)
                await translate(with: session)
                return
            }
        }
        // Otherwise the system translation task runs (and may ask to download the language).
        downloadConfig = TranslationSession.Configuration(source: source, target: target)
    }

    // Sends all the non-empty lines as one batch and keeps the answer.
    func translate(with session: TranslationSession) async {
        guard case .ready(let lines, _) = state else { return }
        isTranslating = true
        defer { isTranslating = false }
        var requests: [TranslationSession.Request] = []
        for (number, line) in lines.enumerated() where !line.text.isEmpty {
            requests.append(TranslationSession.Request(sourceText: line.text, clientIdentifier: String(number)))
        }
        do {
            let responses = try await session.translations(from: requests)
            var result = [String](repeating: "", count: lines.count)
            for response in responses {
                if let id = response.clientIdentifier, let number = Int(id), number < result.count {
                    result[number] = response.targetText
                }
            }
            store.saveTranslation(result, trackKey: trackKey, language: language)
            apply(result)
        } catch {
            translationNote = "Translation did not work this time."
        }
    }

    private func apply(_ texts: [String]) {
        var map: [Int: String] = [:]
        for (number, text) in texts.enumerated() where !text.isEmpty { map[number] = text }
        translated = map
    }

    private func detectLanguage(_ lines: [LyricLine]) -> Locale.Language? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(lines.map(\.text).joined(separator: "\n"))
        guard let dominant = recognizer.dominantLanguage else { return nil }
        return Locale.Language(identifier: dominant.rawValue)
    }
}

// The full-screen lyrics page: the current line is big and bright, the rest are quiet.
struct LyricsView: View {
    @EnvironmentObject private var player: PlayerModel
    @Environment(\.stillLook) private var still
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var lyrics = LyricsModel()
    @State private var current: Int?
    @State private var translate = false
    @State private var showShare = false
    // Sync: this song's offset (seconds), whether the panel is open, and "tap the line being sung" mode.
    @State private var offset = 0.0
    @State private var showSync = false
    @State private var tapMode = false
    // True while this page is on screen (the word highlight ticks faster only then).
    @State private var onScreen = false
    @AppStorage(WordHighlight.key) private var wordModeRaw = WordHighlight.timed.rawValue
    // Look settings: text size, font and alignment (see Settings > Lyrics).
    @AppStorage(LookKeys.lyricsSize) private var sizeRaw = LyricsTextSize.standard.rawValue
    @AppStorage(LookKeys.lyricsFont) private var fontRaw = LyricsTextFont.serif.rawValue
    @AppStorage(LookKeys.lyricsAlign) private var alignRaw = LyricsTextAlign.leading.rawValue
    // Settings > Lyrics > Show how it sounds.
    @AppStorage(Romanize.showKey) private var showSounds = true
    // Set when the lyrics sit inside sideways Now Playing instead of being presented: pull-down calls it.
    private let close: (() -> Void)?

    init(close: (() -> Void)? = nil) { self.close = close }

    var body: some View {
        let track = player.currentTrack
        CoverTintReader(thumb: track?.thumb, title: track?.album ?? "") { tint in
            NavigationStack {
                content
                    .velvetBackground(tint, glow: 0.5, reach: 0.65)
                    .navigationTitle(track?.title ?? "Lyrics")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        // Opens the picker for sharing lines as a picture (only when there are lyrics).
                        ToolbarItem(placement: .topBarTrailing) {
                            if case .ready = lyrics.state {
                                Button { showShare = true } label: {
                                    Image(systemName: "square.and.arrow.up")
                                        .foregroundStyle(Velvet.Color.text)
                                }
                                .accessibilityLabel("Share lyrics")
                                .accessibilityIdentifier("lyricShareButton")
                            }
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            if case .ready(_, let synced) = lyrics.state, synced {
                                Button { showSync.toggle(); if !showSync { tapMode = false } } label: {
                                    Image(systemName: "timer")
                                        .foregroundStyle(showSync ? Velvet.Color.accent(tint) : Velvet.Color.text)
                                }
                                .accessibilityLabel("Sync lyrics")
                                .accessibilityIdentifier("lyricsSyncButton")
                            }
                        }
                        ToolbarItem(placement: .topBarLeading) {
                            if case .ready = lyrics.state {
                                Toggle("Translate", isOn: $translate)
                                    .toggleStyle(.button)
                                    .foregroundStyle(Velvet.Color.text)
                                    .accessibilityIdentifier("translateToggle")
                            }
                        }
                    }
            }
            .tint(Velvet.Color.accent(tint))
        }
        // Pull down from the top to close (the list below scrolls, so only the top part counts).
        .pullDownToClose(startZone: 170) { if let close { close() } else { dismiss() } }
        // Runs when the page opens and again when the song changes; never in the background.
        .task(id: track?.key) {
            current = nil
            tapMode = false
            offset = track.map { LyricSync.clean(UserDefaults.standard.double(forKey: LyricSync.key(for: $0.key))) } ?? 0
            if let track = track {
                await lyrics.load(track: track, server: model.server, provider: model.lyrics)
                if showSounds { await lyrics.loadSounds() }
                if translate { await lyrics.startTranslation() }
            }
        }
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .onChange(of: showSounds) { _, isOn in
            if isOn { Task { await lyrics.loadSounds() } }
        }
        .onChange(of: translate) { _, isOn in
            if isOn {
                Task { await lyrics.startTranslation() }
            } else {
                lyrics.clearTranslation()
            }
        }
        .sheet(isPresented: $showShare) {
            if let track = track, case .ready(let lines, let synced) = lyrics.state {
                LyricShareSheet(track: track, lines: lines, current: synced ? current : nil)
                    .environmentObject(model)
            }
        }
        .translationTask(lyrics.downloadConfig) { session in
            await lyrics.translate(with: session)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch lyrics.state {
        case .loading:
            ProgressView().tint(Velvet.Color.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .none:
            message("No lyrics found for this song.")
        case .failed:
            message("Could not look up lyrics. Check your connection and open this page again.")
        case .ready(let lines, let synced):
            lyricsList(lines: lines, synced: synced)
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(Velvet.Font.medium(17, relativeTo: .body))
            .foregroundColor(Velvet.Color.muted)
            .multilineTextAlignment(.center)
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("lyricsMessage")
    }

    private func lyricsList(lines: [LyricLine], synced: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if let note = lyrics.translationNote, translate {
                        Text(note)
                            .font(Velvet.Font.medium(14, relativeTo: .footnote))
                            .foregroundColor(Velvet.Color.muted)
                    }
                    ForEach(lines.indices, id: \.self) { number in
                        lineRow(number: number, lines: lines, synced: synced)
                            .id(number)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 40)
            }
            .accessibilityIdentifier("lyricsScroll")
            .background {
                // Checks the song position and only updates `current` when the line changes. It sits
                // outside the LazyVStack on purpose: a lazy row is thrown away once the list scrolls
                // past it, and the highlight then froze a few lines into the song.
                if synced {
                    LyricsTicker(times: lines.map { $0.time ?? 0 }, paused: !player.isPlaying || scenePhase != .active,
                                 current: $current, offset: offset)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if showSync { syncPanel }
            }
            .onChange(of: current) { _, line in
                guard let line = line else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) {
                    proxy.scrollTo(line, anchor: .center)
                }
            }
            // The readings make rows taller when they arrive: put the current line back in the middle.
            .onChange(of: lyrics.sounds) { _, _ in
                if let line = current { proxy.scrollTo(line, anchor: .center) }
            }
        }
    }

    // The font of a lyric line. Serif and sans keep today's look; rounded is bold San Francisco Rounded.
    private func lineFont(size: Double) -> Font {
        switch LyricsTextFont.resolve(fontRaw) {
        case .serif: return Velvet.Font.make(.medium, size, .title, .newsreader)
        case .sans: return Velvet.Font.make(.semibold, size, .title, LookStore.shared.font.text)
        case .rounded: return Velvet.Font.make(.bold, size, .title, .sfRounded)
        }
    }

    // The font of the small second line.
    private func subFont(size: Double) -> Font {
        if LyricsTextFont.resolve(fontRaw) == .rounded {
            return Velvet.Font.make(.medium, size, .callout, .sfRounded)
        }
        return Velvet.Font.make(.medium, size, .callout, LookStore.shared.font.text)
    }

    // The panel under the lyrics: - / label / +, "tap the line being sung", Reset. Saved per song.
    private var syncPanel: some View {
        VStack(spacing: 10) {
            HStack(spacing: 18) {
                Button { setOffset(LyricSync.nudged(offset, by: -1)) } label: { Image(systemName: "minus.circle.fill") }
                    .accessibilityLabel("Lyrics earlier")
                    .accessibilityIdentifier("lyricsSyncMinus")
                Text(LyricSync.label(offset))
                    .font(Velvet.Font.medium(16, relativeTo: .body))
                    .foregroundColor(Velvet.Color.text)
                    .frame(minWidth: 120)
                    .accessibilityIdentifier("lyricsSyncLabel")
                Button { setOffset(LyricSync.nudged(offset, by: 1)) } label: { Image(systemName: "plus.circle.fill") }
                    .accessibilityLabel("Lyrics later")
                    .accessibilityIdentifier("lyricsSyncPlus")
            }
            .font(.title2)
            HStack(spacing: 14) {
                Button(tapMode ? "Tap the line now" : "Tap the line being sung") { tapMode.toggle() }
                    .accessibilityIdentifier("lyricsSyncTap")
                Button("Reset") { setOffset(0); tapMode = false }
                    .accessibilityIdentifier("lyricsSyncReset")
            }
            .font(Velvet.Font.medium(14, relativeTo: .footnote))
        }
        .foregroundColor(Velvet.Color.text)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(still ? AnyShapeStyle(Velvet.Color.bar) : AnyShapeStyle(.ultraThinMaterial))
    }

    // Keeps the offset for this song (screen and UserDefaults).
    private func setOffset(_ value: Double) {
        let clean = LyricSync.clean(value)
        offset = clean
        guard let key = player.currentTrack?.key else { return }
        if clean == 0 {
            UserDefaults.standard.removeObject(forKey: LyricSync.key(for: key))
        } else {
            UserDefaults.standard.set(clean, forKey: LyricSync.key(for: key))
        }
    }

    // The words of a line to highlight, or nil for the plain look. Timed words come from the lyrics;
    // estimated ones only when the setting is "always".
    private func highlightWords(lines: [LyricLine], number: Int) -> [LyricWord]? {
        let line = lines[number]
        switch WordHighlight.resolve(wordModeRaw) {
        case .off: return nil
        case .timed: return line.words
        case .always:
            if let words = line.words { return words }
            guard let start = line.time else { return nil }
            let words = LyricEstimate.estimatedWords(text: line.text, start: start, end: lineEnd(lines, number))
            return words.isEmpty ? nil : words
        }
    }

    // Where a line ends: the next line's time, or 5 s after the last line starts.
    private func lineEnd(_ lines: [LyricLine], _ number: Int) -> Double {
        if number + 1 < lines.count, let next = lines[number + 1].time { return next }
        return (lines[number].time ?? 0) + 5
    }

    @ViewBuilder
    private func lineRow(number: Int, lines: [LyricLine], synced: Bool) -> some View {
        let line = lines[number]
        if line.text.isEmpty {
            Color.clear.frame(height: 14)
        } else {
            let isCurrent = synced && current == number
            let size = LyricsTextSize.resolve(sizeRaw)
            let centred = LyricsTextAlign.resolve(alignRaw) == .centre
            let words = isCurrent ? highlightWords(lines: lines, number: number) : nil
            let row = VStack(alignment: centred ? .center : .leading, spacing: 4) {
                if let words = words {
                    // Words already sung are lit, the current one fills, later ones are dim.
                    WordLineText(words: words, lineEnd: lineEnd(lines, number), offset: offset,
                                 paused: !player.isPlaying || scenePhase != .active, fast: onScreen)
                        .font(lineFont(size: size.currentLine))
                        .multilineTextAlignment(centred ? .center : .leading)
                } else {
                    Text(line.text)
                        .font(lineFont(size: isCurrent ? size.currentLine : size.otherLine))
                        .foregroundColor(isCurrent || !synced ? Velvet.Color.text : Velvet.Color.muted.opacity(0.65))
                        .multilineTextAlignment(centred ? .center : .leading)
                }
                if showSounds, number < lyrics.sounds.count, let sound = lyrics.sounds[number] {
                    // How the line sounds. VoiceOver reads the original line only.
                    Text(verbatim: sound)
                        .font(subFont(size: size.subLine))
                        .foregroundColor(isCurrent || !synced ? Velvet.Color.muted : Velvet.Color.muted.opacity(0.65))
                        .multilineTextAlignment(centred ? .center : .leading)
                        .accessibilityHidden(true)
                }
                if translate, let text = lyrics.translated[number] {
                    Text(text)
                        .font(subFont(size: size.subLine))
                        .foregroundColor(Velvet.Color.muted)
                        .multilineTextAlignment(centred ? .center : .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: centred ? .center : .leading)
            if synced, let time = line.time {
                // Tap a line to jump the song to it (or, in sync mode, to say "this line is being sung now").
                Button(action: {
                    if tapMode {
                        setOffset(LyricSync.tapped(lineTime: time, playback: player.elapsed()))
                        tapMode = false
                    } else {
                        player.seek(to: LyricSync.playbackTime(lineTime: time, offset: offset)); current = number
                    }
                }) { row }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(isCurrent ? "lyricsCurrentLine" : "lyricsLine")
                    // Lets UI tests read which line is current (empty for every other line).
                    .accessibilityValue(isCurrent ? "line \(number)" : "")
            } else {
                row
            }
        }
    }
}

// The current line with word highlight: the sung part is bright, the rest dim. It is two pieces of
// text, so it wraps like a normal line. It asks the song position about 20 times a second, only
// while playing, the app is active and the Lyrics page is on screen (otherwise twice a second).
struct WordLineText: View {
    @EnvironmentObject private var player: PlayerModel
    let words: [LyricWord]
    let lineEnd: Double
    let offset: Double
    let paused: Bool
    let fast: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: fast ? 0.05 : 0.5, paused: paused)) { _ in
            let (lit, dim) = WordLineText.split(words, lineEnd: lineEnd,
                                                at: LyricSync.shownTime(playback: player.elapsed(), offset: offset))
            Text(verbatim: lit).foregroundColor(Velvet.Color.text)
                + Text(verbatim: dim).foregroundColor(Velvet.Color.muted.opacity(0.65))
        }
    }

    // The lit text and the dim text at `seconds`: sung words, plus the part of the current word
    // that is done (by letters), then the rest.
    static func split(_ words: [LyricWord], lineEnd: Double, at seconds: Double) -> (String, String) {
        guard let index = LRC.currentWord(words, at: seconds) else {
            return ("", words.map(\.text).joined())
        }
        let progress = LRC.wordProgress(words, index: index, lineEnd: lineEnd, at: seconds)
        let word = words[index].text
        let letters = Int((progress * Double(word.count)).rounded(.down))
        let lit = words[..<index].map(\.text).joined() + String(word.prefix(letters))
        let dim = String(word.dropFirst(letters)) + words[(index + 1)...].map(\.text).joined()
        return (lit, dim)
    }
}

// Invisible helper. While the song plays it looks at the position twice a second or so and,
// only when the line has moved on, updates `current`. It stops when paused or the screen is off.
struct LyricsTicker: View {
    @EnvironmentObject private var player: PlayerModel
    let times: [Double]
    let paused: Bool
    @Binding var current: Int?
    var offset: Double = 0      // this song's lyric sync offset (LyricSync)

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.3, paused: paused)) { _ in
            Color.clear
                .frame(height: 0)
                .onChange(of: LRC.currentIndex(times: times, at: LyricSync.shownTime(playback: player.elapsed(), offset: offset)), initial: true) { _, line in
                    if line != current { current = line }
                }
        }
    }
}
