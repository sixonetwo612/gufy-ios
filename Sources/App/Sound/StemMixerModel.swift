import Foundation

// The stem mixer (Phase 7B): four levels (Voice, Drums, Bass, Other) that turn those parts of the
// playing song up or down, using the "masks" the Gufy server made ahead of time (see Core/StemMix.swift
// for the file and the maths). The phone only reads the masks and scales sound; it never separates anything.
//
// Battery rules (strict): no timers and no polling. Masks are fetched ONLY while the levels are not flat,
// on Wi-Fi unless the user turned on "Use on mobile data" (default off), and masks already on the phone are
// used on any network. While the levels are flat the audio tap does nothing at all.
//
// How the pieces fit: this class gets the masks (hash, cache or download, parse), decodes the block that
// holds the playing spot and the next one (off the main thread), and hands the audio taps a
// StemMaskWindow through StemShared. The taps (EqualizerTap.swift) run the maths.
// The next block is decoded when playback reaches the start of the "next" one: the player tells us with a
// one-shot time mark (PlayerModel.setStemMark), the same kind AutoMix uses, never a timer.
@MainActor
final class StemMixerModel: ObservableObject {
    // The four levels, each 0...1. Saved on every change and kept across songs and launches.
    @Published var levels: StemLevels {
        didSet { if levels != oldValue { levelsChanged() } }
    }
    // "Use on mobile data" (off by default, saved).
    @Published var mobileData: Bool {
        didSet {
            if mobileData == oldValue { return }
            if persists { settings.save(mobileData: mobileData) }
            if !isFake { evaluate() }
        }
    }
    // Stage: the band around your head. On = parts are placed around you (and follow AirPods head turns).
    @Published var stageOn: Bool {
        didSet { if stageOn != oldValue { stageChanged() } }
    }
    // Lean in to solo: turn toward a part and it gets louder (only with Stage on).
    @Published var leanOn: Bool {
        didSet { if leanOn != oldValue { stageChanged() } }
    }
    @Published var stagePreset: StagePreset {
        didSet { if stagePreset != oldValue { stageChanged() } }
    }
    // The line under the sliders ("Off", "Getting the song's parts…", "Ready", ...).
    @Published private(set) var status: String = "Off"

    // Set by GufyApp: true while signed in to the Gufy server.
    var isSignedIn: () -> Bool = { true }
    // Set by GufyApp.
    weak var player: PlayerModel?

    let isFake: Bool
    private let client: GufyServerClient
    private let hashes: HashBook
    private let app: AppModel
    private let store: MaskStore
    private let settings: StemSettingsStore
    private let persists: Bool
    private let head = HeadTracker()

    // The 403 rule, as Karaoke: the account may not use song analysis until the next sign-in.
    private var notAllowed = false

    // The item playing now (PlayerModel's number) and what the taps told us about each item.
    private var currentToken: Int?
    private var itemOffset = 0.0            // song time = item time + this (not 0 after a blend or a gapless join)
    private var songStartsAt = 0.0          // the second of the song from which it plays alone (after the blend)
    private var tapInfo: [Int: (rate: Int, channels: Int, active: Bool)] = [:]
    private var loadedToken: Int?
    private var loadedIdentity: String?
    // Once the mixer ran on a song it keeps running (flat levels give the delayed dry sound), so the tap stays.
    private(set) var engaged = false
    private var tapWantedSent = false

    // The masks of the current song.
    private var file: MaskFile?
    private var readyKey: String?           // "identity|rate" of `file`
    private var taskKey: String?
    // The last failed request: the same song is not asked for again before `until`.
    private var trouble: (key: String, words: String, until: Date)?
    private var blocks: [Int: BlockMemory] = [:]    // decoded blocks by index (at most the playing one and the next)
    private var decoding = Set<Int>()
    private var focusIndex: Int?
    private var prefetchedKey: String?

    private var task: Task<Void, Never>?
    private var prefetchTask: Task<Void, Never>?
    private var generation = 0

    init(client: GufyServerClient, hashes: HashBook, app: AppModel,
         isFake: Bool = ProcessInfo.processInfo.arguments.contains("-FakePlex"),
         store: MaskStore = MaskStore(downloadedFolder: MaskStore.defaultDownloadedFolder()),
         defaults: UserDefaults = .standard) {
        self.client = client
        self.hashes = hashes
        self.app = app
        self.isFake = isFake
        self.store = store
        self.settings = StemSettingsStore(defaults: defaults)
        // The demo (-FakePlex) starts flat every launch and saves nothing, so UI tests never leave settings behind.
        self.persists = !isFake
        if isFake {
            levels = .flat
            mobileData = false
            stageOn = false
            leanOn = false
            stagePreset = .around
        } else {
            levels = settings.loadLevels()
            mobileData = settings.loadMobileData()
            stageOn = settings.loadStageOn()
            leanOn = settings.loadStageLean()
            stagePreset = settings.loadStagePreset()
        }
        status = flat ? "Off" : "Getting the song's parts…"
        head.onYaw = { yaw in StemShared.shared.setHeadYaw(yaw) }
        if !isFake {
            StemShared.shared.setLevels(levels)
            StemShared.shared.setStage(on: stageOn, layout: stagePreset.layout, lean: leanOn)
        }
        if stageOn { head.start() }
        engaged = !flat
    }

    // After a settings restore: read storage again. A changed value goes the same way as a slider or switch
    // move, so a song that is playing carries on without a hole.
    func reloadFromDefaults() {
        guard persists else { return }
        // Read everything first: setting one stage value saves all three.
        let savedLevels = settings.loadLevels()
        let savedMobileData = settings.loadMobileData()
        let savedOn = settings.loadStageOn()
        let savedLean = settings.loadStageLean()
        let savedPreset = settings.loadStagePreset()
        mobileData = savedMobileData
        levels = savedLevels
        stageOn = savedOn
        leanOn = savedLean
        stagePreset = savedPreset
    }

    // MARK: what the sheet changes

    func setPreset(_ preset: StemLevels) {
        levels = preset
    }

    func reset() {
        levels = .flat
    }

    // The way you face now becomes the front of the stage.
    func recenter() {
        head.recenter()
    }

    // Stage went on or off, or the preset changed.
    private func stageChanged() {
        if persists {
            settings.save(stageOn: stageOn)
            settings.save(stageLean: leanOn)
            settings.save(stagePreset: stagePreset)
        }
        if stageOn { head.start() } else { head.stop() }
        if isFake { return }
        StemShared.shared.setStage(on: stageOn, layout: stagePreset.layout, lean: leanOn)
        player?.mixerSwitched()
        if stageOn { engaged = true }
        updateTapWanted()
        evaluate()
    }

    // True when nothing needs the masks: flat levels and Stage off.
    private var flat: Bool { levels.isFlat && !stageOn }

    // The sheet opened: look again (the network, the sign-in or the server may have changed since).
    func sheetOpened() {
        if !isFake { evaluate() }
    }

    func accountSignedIn() {
        trouble = nil
        notAllowed = false
        if !isFake { evaluate() }
    }

    private func levelsChanged() {
        let clamped = StemSettingsStore.clamped(levels)
        if clamped != levels {
            levels = clamped
            return
        }
        if persists { settings.save(levels: levels) }
        if isFake {
            status = levels.isFlat ? "Off" : "Ready"
            return
        }
        StemShared.shared.setLevels(levels)
        player?.mixerSwitched()
        if !flat { engaged = true }
        updateTapWanted()
        evaluate()
    }

    // The tap must exist while the mixer is in use (not flat, or already engaged on this song).
    private func updateTapWanted() {
        let wanted = !flat || engaged
        if wanted == tapWantedSent { return }
        tapWantedSent = wanted
        AppServices.equalizer?.setStemWanted(wanted)
    }

    // MARK: what the player tells us (no timers)

    // Same call as KaraokeModel.itemChanged. An item made by AutoMix or a gapless join starts with two songs mixed
    // together: that part plays unchanged (the masks fit one song only), the song after it gets the mixer.
    func itemChanged(token: Int?, offset: Double, notBefore: Double) {
        currentToken = token
        itemOffset = offset
        songStartsAt = notBefore > 0 ? max(0, notBefore + offset) : 0
        if isFake { return }
        let identity = token == nil ? nil : player?.currentSong?.identity
        if token != loadedToken || identity != loadedIdentity {
            cancelWork()
            dropMasks(shareToken: token ?? 0)
            loadedToken = token
            loadedIdentity = identity
            engaged = !flat
            updateTapWanted()
        }
        evaluate()
    }

    // A tap told us the rate it processes this item at (main thread, from its prepare step).
    func tapPrepared(token: Int, rate: Int, channels: Int, active: Bool) {
        tapInfo[token] = (rate, channels, active)
        if tapInfo.count > 12 {
            for key in tapInfo.keys.sorted().dropLast(12) { tapInfo[key] = nil }
        }
        if token == currentToken && !isFake { evaluate() }
    }

    // After a seek, or when playback reaches the time mark: move the decoded blocks to the playing spot.
    func positionChanged() {
        if isFake || file == nil { return }
        refreshWindow()
    }

    // MARK: deciding what to do

    private func evaluate() {
        if isFake { return }
        if flat {
            // Nothing to fetch. Masks already in use stay (the dry sound keeps running); a download stops.
            if !engaged { cancelWork() }
            status = "Off"
            return
        }
        guard let token = currentToken else {
            status = "Getting the song's parts…"
            return
        }
        guard let song = player?.currentSong else {
            status = "Not ready for this song yet"
            return
        }
        guard let info = tapInfo[token] else {
            status = "Getting the song's parts…"   // the tap tells us its rate in a moment
            return
        }
        guard StemRates.layout(rate: info.rate) != nil else {
            status = "Not available at this sample rate"
            return
        }
        guard info.active, info.channels == 2 else {
            status = "Not available for this song"
            return
        }
        let key = "\(song.identity)|\(info.rate)"
        if key == readyKey && file != nil {
            refreshWindow()
            return
        }
        if task != nil && taskKey == key { return }
        if let trouble = trouble, trouble.key == key, Date() < trouble.until {
            status = trouble.words
            return
        }
        start(song: song, rate: info.rate, key: key)
    }

    private func cancelWork() {
        generation += 1
        task?.cancel()
        task = nil
        taskKey = nil
        prefetchTask?.cancel()
        prefetchTask = nil
        decoding.removeAll()
    }

    // True while this run is still the one wanted (same song, mixer in use).
    private func live(_ gen: Int) -> Bool {
        return gen == generation && !flat && !Task.isCancelled
    }

    private func start(song: BlendSong, rate: Int, key: String) {
        cancelWork()
        let gen = generation
        taskKey = key
        task = Task { [weak self] in
            await self?.run(gen, song: song, rate: rate, key: key)
            if let self = self, self.generation == gen {
                self.task = nil
                self.taskKey = nil
            }
        }
    }

    // MARK: getting the masks

    private func run(_ gen: Int, song: BlendSong, rate: Int, key: String) async {
        status = "Getting the song's parts…"
        let hash = await hashes.hash(identity: song.identity, file: song.file, isOriginal: song.isOriginal)
        guard live(gen) else { return }
        guard let hash = hash else {
            status = "Not ready for this song yet"
            return
        }
        let cached = store.has(hash: hash, rate: rate)
        switch StemFetchRule.decide(levelsFlat: flat, cached: cached, network: app.network.state,
                                    mobileData: mobileData) {
        case .nothing:
            return
        case .wifiOnly:
            status = "Wi-Fi only (turn on Use on mobile data)"
        case .offline:
            status = "Couldn't get the song's parts"
        case .useCache:
            await useCached(gen, hash: hash, rate: rate, key: key)
        case .download:
            if !isSignedIn() {
                status = "Sign in to your Gufy server in Settings."
                return
            }
            if notAllowed {
                status = SongPartsTrouble.words(for: MasksFetchError.notAllowed)
                return
            }
            await download(gen, hash: hash, rate: rate, key: key)
        }
    }

    private func useCached(_ gen: Int, hash: String, rate: Int, key: String) async {
        guard let data = store.load(hash: hash, rate: rate) else {
            status = "Couldn't get the song's parts"
            return
        }
        await install(data, gen: gen, hash: hash, rate: rate, key: key)
    }

    private func download(_ gen: Int, hash: String, rate: Int, key: String) async {
        let data: Data
        do {
            data = try await client.songMasks(hash: hash, rate: rate)
        } catch {
            if case MasksFetchError.notAllowed = error { notAllowed = true }
            guard live(gen) else { return }   // the song changed: this is an ended request, not trouble
            let words = SongPartsTrouble.words(for: error)
            status = words
            trouble = (key: key, words: words, until: Date().addingTimeInterval(SongPartsTrouble.rest(after: error)))
            Log.shared.write("stems fetch failed: \(words)")
            return
        }
        guard live(gen) else { return }
        // Only a file that parses is kept.
        let parsed = await Task.detached(priority: .utility) { StemRates.masks(data, rate: rate) != nil }.value
        guard parsed else {
            if live(gen) { status = "Couldn't get the song's parts" }
            Log.shared.write("stems masks unreadable")
            return
        }
        store.save(data, hash: hash, rate: rate)
        Log.shared.write("stems masks downloaded bytes=\(data.count)")
        await install(data, gen: gen, hash: hash, rate: rate, key: key)
    }

    // Parses the masks, makes them the current song's and decodes the first blocks.
    private func install(_ data: Data, gen: Int, hash: String, rate: Int, key: String) async {
        let parsed: MaskFile? = await Task.detached(priority: .utility) { StemRates.masks(data, rate: rate) }.value
        guard live(gen) else { return }
        guard let masks = parsed else {
            // A broken file in the cache would fail every time: remove it so the next try downloads it again.
            store.remove(hash: hash, rate: rate)
            status = "Couldn't get the song's parts"
            Log.shared.write("stems masks do not fit")
            return
        }
        file = masks
        readyKey = key
        focusIndex = nil
        Log.shared.write("stems masks loaded rate=\(rate) blocks=\(masks.blocks.count)")
        refreshWindow()
        prefetchNext(rate: rate, key: key)
    }

    // MARK: the decoded blocks and the window the taps read

    // Raw copy of one decoded block's rows (the audio thread reads it through a StemMaskSpan).
    private struct BlockMemory: @unchecked Sendable {
        let index: Int
        let firstSlice: Int
        let sliceCount: Int
        let bins: Int
        let rows: UnsafeMutablePointer<UInt8>
    }

    nonisolated private static func decode(_ file: MaskFile, index: Int) -> BlockMemory? {
        guard let block = try? file.decodeBlock(index), block.bins == file.bins, !block.rows.isEmpty,
              block.rows.count == block.sliceCount * block.bins * 3 else { return nil }
        let memory = UnsafeMutablePointer<UInt8>.allocate(capacity: block.rows.count)
        block.rows.withUnsafeBufferPointer { memory.initialize(from: $0.baseAddress!, count: block.rows.count) }
        return BlockMemory(index: index, firstSlice: block.firstSlice, sliceCount: block.sliceCount,
                           bins: block.bins, rows: memory)
    }

    // Works out which block holds the playing spot, starts decoding it and the next one if needed, and
    // publishes what is ready.
    private func refreshWindow() {
        guard let masks = file, !flat || engaged else { return }
        let seconds = player?.elapsed() ?? 0
        let slice = StemRates.slice(atSeconds: seconds, rate: masks.rate, hop: masks.hop)
        let playing = masks.blockIndex(forSlice: slice)
        focusIndex = playing
        let wanted = playing.map { [$0, $0 + 1].filter { $0 < masks.blocks.count } } ?? []
        let gen = generation
        for index in wanted where blocks[index] == nil && !decoding.contains(index) {
            decoding.insert(index)
            Task { [weak self] in
                let memory = await Task.detached(priority: .utility) { StemMixerModel.decode(masks, index: index) }.value
                self?.blockDecoded(memory, index: index, gen: gen)
            }
        }
        publishWindow()
    }

    private func blockDecoded(_ memory: BlockMemory?, index: Int, gen: Int) {
        guard gen == generation, file != nil else {
            memory?.rows.deallocate()   // the song changed meanwhile
            return
        }
        decoding.remove(index)
        guard let memory = memory else {
            status = "Couldn't get the song's parts"
            Log.shared.write("stems block damaged")
            return
        }
        if let old = blocks[index] { old.rows.deallocate() }   // (never read: it was not in the window)
        blocks[index] = memory
        publishWindow()
    }

    private func span(_ memory: BlockMemory?) -> StemMaskSpan {
        guard let m = memory else { return StemMaskSpan() }
        return StemMaskSpan(rows: UnsafePointer(m.rows), firstSlice: m.firstSlice, sliceCount: m.sliceCount)
    }

    // Hands the taps the playing block and the next one, then frees blocks the taps can no longer read.
    private func publishWindow() {
        guard let masks = file else { return }
        guard let playing = focusIndex else {
            // Past the last block: sound unchanged.
            StemShared.shared.setWindow(StemMaskWindow(), rate: masks.rate)
            freeBlocks(except: [])
            player?.setStemMark(atSongSeconds: nil)
            return
        }
        let alone = StemMaskWindow.firstSlice(notBefore: Int((songStartsAt * Double(masks.rate)).rounded()),
                                              size: masks.size, hop: masks.hop)
        let window = StemMaskWindow(bins: masks.bins, current: span(blocks[playing]), next: span(blocks[playing + 1]),
                                    firstAllowed: alone)
        StemShared.shared.setWindow(window, rate: masks.rate)
        // setWindow returned: the audio thread no longer holds the old pointers.
        freeBlocks(except: [playing, playing + 1])
        if blocks[playing] != nil, levelsAllow {
            status = "Ready"
        }
        // The next time to wake: when playback reaches the start of the block after `next`... that is, the
        // start of `next` (then it becomes the playing block and the following one is decoded).
        if playing + 1 < masks.blocks.count {
            let start = masks.blocks[playing + 1].firstSlice * masks.hop
            player?.setStemMark(atSongSeconds: Double(start) / Double(masks.rate) + 0.05)
        } else {
            player?.setStemMark(atSongSeconds: nil)
        }
    }

    private var levelsAllow: Bool { !flat }

    private func freeBlocks(except keep: Set<Int>) {
        for (index, memory) in blocks where !keep.contains(index) {
            memory.rows.deallocate()
            blocks[index] = nil
        }
    }

    // Takes the masks away from the taps, then frees them.
    private func dropMasks(shareToken: Int) {
        StemShared.shared.setItem(token: shareToken, offsetSeconds: itemOffset)   // clears the window; the taps stop reading it
        freeBlocks(except: [])
        decoding.removeAll()
        file = nil
        readyKey = nil
        focusIndex = nil
        prefetchedKey = nil
        player?.setStemMark(atSongSeconds: nil)
    }

    // MARK: the next song

    // Once per song, when this song's masks are in and the mixer is in use: fetch the next queued song's
    // masks too (same network rule), so a song change does not wait. Failures are ignored.
    private func prefetchNext(rate: Int, key: String) {
        guard !flat, prefetchedKey != key, let next = player?.nextSong else { return }
        prefetchedKey = key
        let gen = generation
        prefetchTask = Task { [weak self] in
            guard let self = self else { return }
            let hash = await self.hashes.hash(identity: next.identity, file: next.file, isOriginal: next.isOriginal)
            guard self.live(gen), let found = hash, !self.store.has(hash: found, rate: rate) else { return }
            guard StemFetchRule.decide(levelsFlat: self.flat, cached: false, network: self.app.network.state,
                                       mobileData: self.mobileData) == .download,
                  self.isSignedIn(), !self.notAllowed else { return }
            guard let data = try? await self.client.songMasks(hash: found, rate: rate), self.live(gen) else { return }
            let parsed = await Task.detached(priority: .utility) { StemRates.masks(data, rate: rate) != nil }.value
            if parsed {
                self.store.save(data, hash: found, rate: rate)
                Log.shared.write("stems next song masks kept")
            }
        }
    }
}
