import Foundation

// Batch 9e (Beat pads): what the pads do to the playing song.
// Rules: no repeating timers (the loop and each pending action is one sleeping Task), nothing saved,
// and `close()` puts karaoke and the stem levels back exactly as they were when the sheet opened.
@MainActor
final class BeatPadsModel: ObservableObject {
    // The pads that can have a scheduled action.
    enum Pad: Hashable { case dropVocals, drums, bass, other }

    @Published var grid: BeatGrid?
    @Published var looping = false
    // Pads whose action is waiting for the next beat or bar line (shown with a dot).
    @Published private(set) var pending: Set<Pad> = []
    // What the pads have switched off right now.
    @Published private(set) var vocalsDropped = false
    @Published private(set) var mutedStems: Set<Pad> = []

    private weak var player: PlayerModel?
    private weak var karaoke: KaraokeModel?
    private weak var stemMixer: StemMixerModel?
    private weak var songInfo: SongInfoModel?

    // How things were when the sheet opened (put back on close).
    private var startMode: KaraokeModel.Mode = .normal
    private var startVoiceLevel: Double = 0
    private var startLevels: StemLevels = .flat
    private var attached = false

    private var loopBar: (start: Double, end: Double)?
    private var loopTask: Task<Void, Never>?
    private var pendingTasks: [Pad: Task<Void, Never>] = [:]
    private var gridTask: Task<Void, Never>?
    private var songIdentity: String?

    // MARK: open and close

    // The sheet appeared: remember how things are and load the grid.
    func open(player: PlayerModel, karaoke: KaraokeModel, stemMixer: StemMixerModel, songInfo: SongInfoModel) {
        if attached { return }
        attached = true
        self.player = player
        self.karaoke = karaoke
        self.stemMixer = stemMixer
        self.songInfo = songInfo
        startMode = karaoke.mode
        startVoiceLevel = karaoke.voiceLevel
        startLevels = stemMixer.levels
        songIdentity = player.currentSong?.identity
        loadGrid()
    }

    // The sheet went away: stop everything and put sound settings back.
    func close() {
        guard attached else { return }
        stopLoop()
        cancelPending()
        gridTask?.cancel()
        gridTask = nil
        restoreSound()
        attached = false
    }

    // The playing song changed while the sheet is open.
    func songChanged() {
        guard attached else { return }
        let identity = player?.currentSong?.identity
        if identity == songIdentity { return }
        songIdentity = identity
        stopLoop()
        cancelPending()
        grid = nil
        loadGrid()
    }

    private func restoreSound() {
        vocalsDropped = false
        mutedStems = []
        if let karaoke = karaoke {
            if karaoke.voiceLevel != startVoiceLevel { karaoke.voiceLevel = startVoiceLevel }
            if karaoke.mode != startMode { karaoke.mode = startMode }
        }
        if let stemMixer = stemMixer, stemMixer.levels != startLevels { stemMixer.levels = startLevels }
    }

    private func loadGrid() {
        gridTask?.cancel()
        guard let songInfo = songInfo, let player = player else { return }
        let song = player.currentSong
        gridTask = Task { [weak self] in
            let loaded = await songInfo.beatGrid(for: song)
            guard !Task.isCancelled, let self = self else { return }
            self.grid = (loaded?.isUsable ?? false) ? loaded : nil
        }
    }

    // MARK: what the pads may do

    var hasGrid: Bool { grid?.isUsable ?? false }

    // nil = the voice pad can be used; else the short reason it can't.
    var voiceUnavailableReason: String? {
        guard let karaoke = karaoke else { return "Not ready" }
        if karaoke.isFake { return nil }
        if !karaoke.isSignedIn() { return "Sign in to your server" }
        let status = karaoke.status ?? ""
        let hard = ["Karaoke needs", "Too long", "Your Gufy account", "Your Gufy server doesn't",
                    "This song's voice doesn't fit", "Couldn't", "Can't reach", "Your Gufy server refused",
                    "Your Gufy server is too busy", "Your Gufy server had a problem"]
        if hard.contains(where: { status.hasPrefix($0) }) { return "Voice not ready" }
        return nil
    }

    // nil = the stem pads can be used; else the short reason.
    var stemsUnavailableReason: String? {
        guard let stemMixer = stemMixer else { return "Not ready" }
        if stemMixer.isFake { return nil }
        if !stemMixer.isSignedIn() { return "Sign in to your server" }
        if stemMixer.status.hasPrefix("Not available") { return "Stems not available" }
        return nil
    }

    // MARK: loop

    func toggleLoop() {
        if looping { stopLoop(); return }
        startLoop()
    }

    private func startLoop() {
        guard let grid = grid, let player = player, let bar = grid.bar(at: player.elapsed()) else { return }
        loopBar = bar
        looping = true
        armLoop()
    }

    func stopLoop() {
        loopTask?.cancel()
        loopTask = nil
        loopBar = nil
        if looping { looping = false }
    }

    // One sleeping Task that wakes when the play head should reach the bar end.
    // `from`: where the play head is (just after a seek, the bar start; the player's clock may lag the seek).
    private func armLoop(from: Double? = nil) {
        loopTask?.cancel()
        guard looping, let bar = loopBar, let player = player else { return }
        let left = max(0, bar.end - (from ?? player.elapsed()))
        // A paused song does not move: look again after about a bar, not in a tight loop.
        let wait = max(PlaybackSpeed.wallSeconds(left, speed: PlaybackSpeed.chosen()), player.isPlaying ? 0 : 0.5)
        loopTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.loopWoke()
        }
    }

    private func loopWoke() {
        guard looping, let bar = loopBar, let player = player else { return }
        let now = player.elapsed()
        // The play head left the bar by a manual seek: the loop ends.
        if now < bar.start - 0.3 || now > bar.end + 0.5 { stopLoop(); return }
        if player.isPlaying && now >= bar.end - 0.15 {
            player.seek(to: bar.start)
            armLoop(from: bar.start)
            return
        }
        armLoop()
    }

    // MARK: jumps

    func jump(beats: Int) {
        guard let grid = grid, let player = player, let target = grid.jump(from: player.elapsed(), beats: beats) else { return }
        moved(to: target)
    }

    func jump(bars: Int) {
        guard let grid = grid, let player = player, let target = grid.jump(from: player.elapsed(), bars: bars) else { return }
        moved(to: target)
    }

    private func moved(to target: Double) {
        guard let player = player else { return }
        player.seek(to: target)
        if looping {
            // The loop moves to the bar at the new place.
            if let bar = grid?.bar(at: target) {
                loopBar = bar
                armLoop(from: target)
            } else {
                stopLoop()
            }
        }
    }

    // MARK: sound pads

    // Tap: schedule the toggle (voice at the next bar line, stems at the next beat). Tap again while it waits: cancel it.
    func tap(_ pad: Pad) {
        if pending.contains(pad) { cancelPending(pad); return }
        guard let player = player else { return }
        let now = player.elapsed()
        let target: Double?
        if pad == .dropVocals {
            target = grid?.nextDownbeat(after: now)
        } else {
            target = grid?.nextBeat(after: now)
        }
        guard let when = target else {
            apply(pad)   // no beat or bar line ahead: right away
            return
        }
        let wait = PlaybackSpeed.wallSeconds(max(0, when - now), speed: PlaybackSpeed.chosen())
        pending.insert(pad)
        pendingTasks[pad] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.fire(pad)
        }
    }

    private func fire(_ pad: Pad) {
        pendingTasks[pad] = nil
        pending.remove(pad)
        apply(pad)
    }

    private func cancelPending(_ pad: Pad) {
        pendingTasks[pad]?.cancel()
        pendingTasks[pad] = nil
        pending.remove(pad)
    }

    private func cancelPending() {
        for task in pendingTasks.values { task.cancel() }
        pendingTasks = [:]
        pending = []
    }

    // Does the real change to karaoke or the stem levels.
    private func apply(_ pad: Pad) {
        switch pad {
        case .dropVocals:
            guard let karaoke = karaoke else { return }
            if vocalsDropped {
                // Voice back: the mode we started with, unless that one also had the voice out.
                karaoke.voiceLevel = startVoiceLevel
                karaoke.mode = startMode == .karaoke ? .normal : startMode
                vocalsDropped = false
            } else {
                karaoke.voiceLevel = 0
                karaoke.mode = .karaoke
                vocalsDropped = true
            }
        case .drums, .bass, .other:
            guard let stemMixer = stemMixer else { return }
            var levels = stemMixer.levels
            let muting = !mutedStems.contains(pad)
            switch pad {
            case .drums: levels.drums = muting ? 0 : (startLevels.drums > 0 ? startLevels.drums : 1)
            case .bass: levels.bass = muting ? 0 : (startLevels.bass > 0 ? startLevels.bass : 1)
            default: levels.other = muting ? 0 : (startLevels.other > 0 ? startLevels.other : 1)
            }
            stemMixer.levels = levels
            if muting { mutedStems.insert(pad) } else { mutedStems.remove(pad) }
        }
    }
}
