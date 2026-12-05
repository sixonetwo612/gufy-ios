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
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var lyrics = LyricsModel()
    @State private var current: Int?
    @State private var translate = false
    @State private var showShare = false
    // Look settings: text size, font and alignment (see Settings > Lyrics).
    @AppStorage(LookKeys.lyricsSize) private var sizeRaw = LyricsTextSize.standard.rawValue
    @AppStorage(LookKeys.lyricsFont) private var fontRaw = LyricsTextFont.serif.rawValue
    @AppStorage(LookKeys.lyricsAlign) private var alignRaw = LyricsTextAlign.leading.rawValue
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
            if let track = track {
                await lyrics.load(track: track, server: model.server, provider: model.lyrics)
                if translate { await lyrics.startTranslation() }
            }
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
                    if synced {
                        // Checks the song position and only updates `current` when the line changes.
                        LyricsTicker(times: lines.map { $0.time ?? 0 }, paused: !player.isPlaying || scenePhase != .active, current: $current)
                    }
                    ForEach(lines.indices, id: \.self) { number in
                        lineRow(number: number, line: lines[number], synced: synced)
                            .id(number)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 40)
            }
            .accessibilityIdentifier("lyricsScroll")
            .onChange(of: current) { _, line in
                guard let line = line else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) {
                    proxy.scrollTo(line, anchor: .center)
                }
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

    @ViewBuilder
    private func lineRow(number: Int, line: LyricLine, synced: Bool) -> some View {
        if line.text.isEmpty {
            Color.clear.frame(height: 14)
        } else {
            let isCurrent = synced && current == number
            let size = LyricsTextSize.resolve(sizeRaw)
            let centred = LyricsTextAlign.resolve(alignRaw) == .centre
            let row = VStack(alignment: centred ? .center : .leading, spacing: 4) {
                Text(line.text)
                    .font(lineFont(size: isCurrent ? size.currentLine : size.otherLine))
                    .foregroundColor(isCurrent || !synced ? Velvet.Color.text : Velvet.Color.muted.opacity(0.65))
                    .multilineTextAlignment(centred ? .center : .leading)
                if translate, let text = lyrics.translated[number] {
                    Text(text)
                        .font(subFont(size: size.subLine))
                        .foregroundColor(Velvet.Color.muted)
                        .multilineTextAlignment(centred ? .center : .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: centred ? .center : .leading)
            if synced, let time = line.time {
                // Tap a line to jump the song to it.
                Button(action: { player.seek(to: time); current = number }) { row }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(isCurrent ? "lyricsCurrentLine" : "lyricsLine")
            } else {
                row
            }
        }
    }
}

// Invisible helper. While the song plays it looks at the position twice a second or so and,
// only when the line has moved on, updates `current`. It stops when paused or the screen is off.
struct LyricsTicker: View {
    @EnvironmentObject private var player: PlayerModel
    let times: [Double]
    let paused: Bool
    @Binding var current: Int?

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.3, paused: paused)) { _ in
            Color.clear
                .frame(height: 0)
                .onChange(of: LRC.currentIndex(times: times, at: player.elapsed()), initial: true) { _, line in
                    if line != current { current = line }
                }
        }
    }
}
