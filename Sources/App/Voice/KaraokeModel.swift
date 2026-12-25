import Foundation

// Karaoke: takes the singer's voice out of the song (or plays only the voice), using the voice
// the Gufy server separated from the song (VoiceFile). The phone only subtracts; it never
// separates anything itself.
//
// Modes: Normal (the song as it is), Karaoke (voice taken out, `voiceLevel` of it kept), Voice only.
// The mode lasts while the app runs; it is not saved. Only for songs played from their Original
// file. The voice (about 20 MB) is downloaded on Wi-Fi only (AutoMix's rule) and kept in Caches.
// The demo (-FakePlex) shows Karaoke as on but leaves the sound alone.
//
// How the pieces fit: this class gets the voice ready (hash, fetch, decode, line up) and hands the
// finished buffer and the gains to VoiceShared; the audio taps (EqualizerTap.swift) do the maths.
@MainActor
final class KaraokeModel: ObservableObject {
    enum Mode: String, CaseIterable, Identifiable {
        case normal, karaoke, voiceOnly
        var id: String { rawValue }
        var title: String {
            switch self {
            case .normal: return "Normal"
            case .karaoke: return "Karaoke"
            case .voiceOnly: return "Voice only"
            }
        }
    }

    @Published var mode: Mode = .normal {
        didSet { if mode != oldValue { modeChanged() } }
    }
    // Karaoke mode: how much of the voice stays, 0 (none) ... 1 (all of it).
    @Published var voiceLevel: Double = 0 {
        didSet { publishGains() }
    }
    // One short line under the controls ("Getting the voice…", "On", "Needs Wi-Fi"); nil = nothing to say.
    @Published private(set) var status: String?

    // Set by GufyApp: true while signed in to the Gufy server.
    var isSignedIn: () -> Bool = { true }
    // Set by GufyApp.
    weak var player: PlayerModel?

    let isFake: Bool
    private let client: GufyServerClient
    private let hashes: HashBook
    private let app: AppModel
    private let store: VoiceStore

    // The 403 rule, as AutoMix: the account may not analyse songs until the next sign-in.
    private var notAllowed = false

    // The current song's voice, in raw memory (the taps read it; see VoiceShared).
    private var voiceBuffer: UnsafeMutablePointer<Int16>?
    private var voiceRate = 0
    private var voiceLag: Int?
    private var voiceIdentity: String?      // the song the buffer belongs to
    private var loadedFor: String?          // the song and file the last pipeline run was started for
    // The file that plays when it is not the song's own: a blend or a gapless join with the song after it, and how
    // its time relates to the song's.
    private var playing: PlayingFile?
    struct PlayingFile: Sendable {
        let url: URL
        let offset: Double       // song time = file time + this
        let notBefore: Double    // file time from which the song plays alone
    }
    private var fits = true                 // false when the tap's rate/format does not match the voice

    // The item playing now (PlayerModel's number), and what the taps told us about each item.
    private var currentToken: Int?
    private var tapInfo: [Int: (rate: Int, channels: Int, active: Bool)] = [:]
    private var loggedTaps = Set<Int>()

    private var task: Task<Void, Never>?
    private var generation = 0

    private var wanted: Bool { mode != .normal }
    private var usable: Bool { voiceBuffer != nil && voiceLag != nil && fits }

    // Seconds to wait before asking again while the server separates the voice.
    private static let retryDelays: [UInt64] = [30, 60, 120, 240]
    private static let longestSong = 15 * 60.0

    init(client: GufyServerClient, hashes: HashBook, app: AppModel,
         isFake: Bool = ProcessInfo.processInfo.arguments.contains("-FakePlex"),
         store: VoiceStore = VoiceStore()) {
        self.client = client
        self.hashes = hashes
        self.app = app
        self.isFake = isFake
        self.store = store
    }

    // The 403 rule, as AutoMix: a new sign-in may be allowed.
    func accountSignedIn() {
        notAllowed = false
        if wanted && !usable { start() }
    }

    // The sheet opened: try again if the last try ended without a voice (the song may have downloaded since).
    func sheetOpened() {
        if wanted && !usable && task == nil { start() }
    }

    // MARK: what the player tells us (no timers; called when the playing item changes)

    // `token` is the playing item's number (nil: nothing plays). `offset`: the song's own time minus the
    // item's time (AutoMix blend items start earlier than the song). `notBefore`: item time before which the
    // item is not the song yet (the blend part, two songs), 0 for a normal item.
    // `playing`: the file of such a blend item, nil when the song's own file plays.
    func itemChanged(token: Int?, offset: Double, notBefore: Double, playing url: URL? = nil) {
        currentToken = token
        VoiceShared.shared.setItem(token: token ?? 0, offsetSeconds: offset, notBeforeSeconds: notBefore)
        if isFake { return }
        let identity = token == nil ? nil : player?.currentSong?.identity
        playing = url.map { PlayingFile(url: $0, offset: offset, notBefore: notBefore) }
        let key = loadKey(identity)
        if key != loadedFor {
            // Another song: its voice is not this one's. (The same song from another file is lined up again.)
            cancelWork()
            dropVoice()
            loadedFor = key
            if wanted && token != nil { start() }
        }
        evaluateFit()
    }

    private func loadKey(_ identity: String?) -> String? {
        identity.map { $0 + "|" + (playing?.url.lastPathComponent ?? "") }
    }

    // A tap told us the rate it processes this item at (called on the main thread from its prepare step).
    func tapPrepared(token: Int, rate: Int, channels: Int, active: Bool) {
        tapInfo[token] = (rate, channels, active)
        if tapInfo.count > 12 {
            for key in tapInfo.keys.sorted().dropLast(12) { tapInfo[key] = nil }
        }
        if loggedTaps.insert(token).inserted {
            Log.shared.write("karaoke tap rate=\(rate) ch=\(channels) active=\(active)")
            if loggedTaps.count > 50 { loggedTaps = [token] }
        }
        if token == currentToken { evaluateFit() }
    }

    // MARK: mode changes

    private func modeChanged() {
        if isFake {
            status = wanted ? "On" : nil
            return
        }
        Log.shared.write("karaoke mode=\(mode.rawValue)")
        AppServices.equalizer?.setKaraokeWanted(wanted)
        publishGains()
        if !wanted {
            cancelWork()
            status = nil
            return
        }
        if usable {
            status = "On"
        } else if task == nil {
            start()
        }
    }

    private func publishGains() {
        let g = usable ? VoiceStage.gains(mode: mode, voiceLevel: voiceLevel) : (a: Float(1), b: Float(0))
        VoiceShared.shared.setGains(a: g.a, b: g.b)
    }

    // The tap's rate must equal the voice's rate: the voice is subtracted frame for frame.
    private func evaluateFit() {
        let before = fits
        if let token = currentToken, let info = tapInfo[token], voiceBuffer != nil {
            fits = info.active && info.rate == voiceRate
            if !fits && before {
                Log.shared.write("karaoke rate mismatch tap=\(info.rate) voice=\(voiceRate) active=\(info.active)")
            }
        } else {
            fits = true
        }
        if fits != before {
            publishGains()
            if wanted { status = fits ? (usable ? "On" : status) : "This song's voice doesn't fit." }
        }
    }

    // MARK: the voice buffer

    // Takes the voice away from the taps, then frees it (never while a tap may still read it).
    private func dropVoice() {
        let old = VoiceShared.shared.setVoice(nil, frames: 0, channels: 0, rate: 0, lag: 0)
        old?.deallocate()
        voiceBuffer = nil
        voiceLag = nil
        voiceIdentity = nil
        voiceRate = 0
        fits = true
        publishGains()
    }

    private func cancelWork() {
        generation += 1
        task?.cancel()
        task = nil
    }

    // MARK: getting the voice ready

    private func start() {
        cancelWork()
        let gen = generation
        task = Task { [weak self] in
            await self?.run(gen)
            if let self = self, self.generation == gen { self.task = nil }
        }
    }

    // True while this run is still the one wanted (same song, karaoke still on).
    private func live(_ gen: Int) -> Bool {
        return gen == generation && wanted && !Task.isCancelled
    }

    private func run(_ gen: Int) async {
        // The song must be on disk (a song that is still downloading has no file to read yet).
        var song = player?.currentSong
        var waited = 0
        while song == nil {
            guard player?.currentTrack != nil else { return }
            status = "Karaoke starts when the song has downloaded."
            if waited >= 6 { return }
            waited += 1
            try? await Task.sleep(nanoseconds: 10 * 1_000_000_000)
            guard live(gen) else { return }
            song = player?.currentSong
        }
        guard let song = song else { return }
        loadedFor = loadKey(song.identity)
        if song.duration > KaraokeModel.longestSong {
            status = "Too long for karaoke."
            return
        }
        let hash = await hashes.hash(identity: song.identity, file: song.file, isOriginal: song.isOriginal)
        guard live(gen) else { return }
        guard let hash = hash else {
            status = "Karaoke needs the song's Original file. Play it on Wi-Fi once."
            return
        }
        if !isSignedIn() {
            status = "Sign in to your Gufy server in Settings."
            return
        }
        if notAllowed {
            status = "Your Gufy account can't use song analysis."
            return
        }
        if let data = store.load(hash: hash) {
            await prepare(data, hash: hash, song: song, gen: gen)
            return
        }
        let net = app.network.state
        if !(net.isOnline && net.onWiFi && !net.isExpensive && !net.isConstrained) {
            status = "The voice downloads on Wi-Fi."
            return
        }
        await download(hash: hash, song: song, gen: gen)
    }

    private func download(hash: String, song: BlendSong, gen: Int) async {
        var attempt = 0
        var askedAnalysis = false
        while live(gen) {
            status = "Getting the voice…"
            let answer: VoiceFetch
            do {
                answer = try await client.voice(hash: hash)
            } catch GufyError.notAllowed {
                notAllowed = true
                if live(gen) { status = "Your Gufy account can't use song analysis." }
                return
            } catch {
                if live(gen) { status = SongPartsTrouble.words(for: error) + "." }
                Log.shared.write("karaoke voice fetch failed: \(SongPartsTrouble.words(for: error))")
                return
            }
            guard live(gen) else { return }
            switch answer {
            case .ready(let data):
                store.save(data, hash: hash)
                Log.shared.write("karaoke voice downloaded bytes=\(data.count)")
                await prepare(data, hash: hash, song: song, gen: gen)
                return
            case .notYet:
                if attempt >= KaraokeModel.retryDelays.count {
                    status = "Your Gufy server is still separating the voice. Try again later."
                    return
                }
                status = "Your Gufy server is separating the voice…"
                try? await Task.sleep(nanoseconds: KaraokeModel.retryDelays[attempt] * 1_000_000_000)
                attempt += 1
            case .unknown:
                if askedAnalysis {
                    status = "Try again later."
                    return
                }
                askedAnalysis = true
                if !(await askForAnalysis(hash: hash, gen: gen)) { return }
            }
        }
    }

    // The server has never seen the song: ask it to analyse it now and wait. False = stop (status is set).
    private func askForAnalysis(hash: String, gen: Int) async -> Bool {
        status = "Your Gufy server is separating the voice…"
        do {
            var known = try await client.requestAnalysis(hash: hash, rate: 48000, priority: "now")
            var rounds = 0
            while !known.ready {
                guard live(gen) else { return false }
                if known.needsUpload {
                    status = "Your Gufy server doesn't have this song."
                    return false
                }
                if !known.isBusy {
                    status = "Try again later."
                    return false
                }
                rounds += 1
                if rounds > 15 {
                    status = "Try again later."
                    return false
                }
                known = try await client.waitAnalysis(hash: hash, rate: 48000, timeout: 20)
            }
            return live(gen)
        } catch GufyError.notAllowed {
            notAllowed = true
            if live(gen) { status = "Your Gufy account can't use song analysis." }
            return false
        } catch {
            if live(gen) { status = SongPartsTrouble.words(for: error) + "." }
            return false
        }
    }

    // Raw result of the decode step (the buffer is freed by whoever ends up not using it).
    private struct Decoded: @unchecked Sendable {
        let file: VoiceFile
        let buffer: UnsafeMutablePointer<Int16>
    }

    private enum LineUp: @unchecked Sendable {
        case lag(Int)
        case none
        case wrongRate
    }

    // Decodes the voice off the main thread, lines it up with the song, then hands it to the taps.
    private func prepare(_ data: Data, hash: String, song: BlendSong, gen: Int) async {
        status = "Getting the voice…"
        let maxFrames = Int(KaraokeModel.longestSong)
        let decoded: Decoded? = await Task.detached(priority: .utility) { () -> Decoded? in
            guard let file = try? VoiceFile(data: data) else { return nil }
            if file.frames > maxFrames * file.rate { return nil }
            let count = file.frames * file.channels
            if count <= 0 { return nil }
            let buffer = UnsafeMutablePointer<Int16>.allocate(capacity: count)
            buffer.initialize(repeating: 0, count: count)
            do {
                try file.decodeAll(into: buffer)
            } catch {
                buffer.deallocate()
                return nil
            }
            return Decoded(file: file, buffer: buffer)
        }.value
        guard let voice = decoded else {
            // A broken file in the cache would fail every time: remove it so the next try downloads it again.
            store.remove(hash: hash)
            if live(gen) { status = "Couldn't read the voice. Try again later." }
            return
        }
        guard live(gen) else {
            voice.buffer.deallocate()
            return
        }
        let result = await findLag(voice.file, song: song, playing: playing)
        guard live(gen) else {
            voice.buffer.deallocate()
            return
        }
        switch result {
        case .none:
            voice.buffer.deallocate()
            Log.shared.write("karaoke lineup failed")
            status = "Couldn't line the voice up with this song."
        case .wrongRate:
            voice.buffer.deallocate()
            Log.shared.write("karaoke song rate differs from voice rate=\(voice.file.rate)")
            status = "This song's voice doesn't fit."
        case .lag(let lag):
            Log.shared.write("karaoke lineup lag=\(lag) rate=\(voice.file.rate) ch=\(voice.file.channels)")
            let old = VoiceShared.shared.setVoice(voice.buffer, frames: voice.file.frames, channels: voice.file.channels,
                                                  rate: voice.file.rate, lag: lag)
            old?.deallocate()
            voiceBuffer = voice.buffer
            voiceRate = voice.file.rate
            voiceLag = lag
            voiceIdentity = song.identity
            fits = true
            evaluateFit()
            publishGains()
            status = fits ? "On" : "This song's voice doesn't fit."
        }
    }

    // Finds where the voice sits against the song as this phone decodes it: a stretch where the voice
    // sings is read from the song file and matched (VoiceLineUp). Up to 3 stretches decide together.
    // After a blend or a gapless join the joined file is read instead: that is what the taps hear.
    private func findLag(_ file: VoiceFile, song: BlendSong, playing: PlayingFile?) async -> LineUp {
        if let playing {
            let shift = Int((playing.offset * Double(file.rate)).rounded())
            let alone = Int(((playing.notBefore + playing.offset) * Double(file.rate)).rounded())
            if case .lag(let lag) = await findLag(file, in: playing.url, shift: shift, from: alone) { return .lag(lag) }
            Log.shared.write("karaoke lineup on the joined file failed, using the song's file")
        }
        return await findLag(file, in: song.file, shift: 0, from: 0)
    }

    // `shift`: song frame = file frame + shift. `from`: the first song frame that may be used.
    private func findLag(_ file: VoiceFile, in url: URL, shift: Int, from: Int) async -> LineUp {
        let window = VoiceLineUp.window
        let maxLag = VoiceLineUp.maxLag
        let rate = file.rate
        var start = Int(Double(file.frames) * 0.3)
        start = max(maxLag, min(start, file.frames - window - maxLag), from)
        let step = 3 * rate
        var sang = 0
        var matches: [VoiceLineUp.Match] = []
        var k = 0
        while k < 10 && sang < 3 {
            let s = start + k * step
            k += 1
            if s - maxLag < 0 || s + window + maxLag > file.frames { break }
            let voiceFrames: [Float] = await Task.detached(priority: .utility) {
                return (try? file.mono(from: s - maxLag, count: window + 2 * maxLag)) ?? []
            }.value
            if voiceFrames.count != window + 2 * maxLag { continue }
            if !VoiceLineUp.isSinging(Array(voiceFrames[maxLag ..< maxLag + window])) { continue }
            sang += 1
            guard let piece = await SongReader.mono(file: url, start: s - shift, frames: window) else { continue }
            if piece.rate != rate { return .wrongRate }
            let match = await Task.detached(priority: .utility) {
                VoiceLineUp.match(song: piece.samples, voice: voiceFrames)
            }.value
            if let match { matches.append(match) }
        }
        // All together first; if one odd stretch spoils that, the first stretch that fits by itself.
        let lag = VoiceLineUp.lag(of: matches) ?? matches.compactMap { VoiceLineUp.lag(of: [$0]) }.first
        return lag.map { LineUp.lag($0) } ?? LineUp.none
    }
}
