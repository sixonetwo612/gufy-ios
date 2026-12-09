import AVFoundation

// The equalizer: its saved settings and the link to the songs that are playing.
// It also owns the one audio tap per song, which Karaoke shares (voice stage first, then the EQ).
// Every song gets its tap ONCE, when it is made, and keeps it for its whole life. A song that is already
// playing never gets its audio mix swapped or removed: that rebuilds the audio chain and clicks. When nothing
// is wanted the tap passes the audio through untouched (flat EQ, no voice, no mixer, no meter), which is
// nearly free. So switching the EQ, Karaoke, the stem mixer, the edge line or Milk on or off only changes
// numbers the tap already reads.
@MainActor
final class EqualizerModel: ObservableObject {
    // The small line under "Equalizer" in Settings.
    // Examples: "Off", "Bass boost", "Custom", "Sennheiser HD 650".
    @Published private(set) var summary: String = "Off"
    // Everything the page shows.
    @Published private(set) var settings = EQSettings()

    // True with -FakePlex: the headphone search uses a built-in list and no network.
    let isFake: Bool

    private static let saveKey = "eq.settings.v1"
    private let defaults: UserDefaults
    private let persists: Bool
    // The songs PlayerModel has made (the one playing and the preloaded one), with their numbers. Held weakly.
    private let items = NSMapTable<AVPlayerItem, NSNumber>.weakToStrongObjects()
    // True while Karaoke is on (set by KaraokeModel): songs need the tap even with the EQ off.
    private(set) var karaokeWanted = false
    // True while the mini player edge visualizer is switched on: songs need the tap to measure the sound.
    private(set) var edgeVizWanted = false
    // True while a full-screen Milk view is on screen: same reason.
    private(set) var milkWanted = false
    // True while the stem mixer is in use (levels not flat, or it already ran on this song): songs need the tap.
    private(set) var stemWanted = false
    private var allItems: [AVPlayerItem] { items.keyEnumerator().allObjects.compactMap { $0 as? AVPlayerItem } }
    // True when new songs get an audio mix (so they must be prepared before they are queued).
    var wantsTap: Bool { needsTap }
    private var needsTap: Bool { true }
    private var loggedAttachProblem = false

    init(defaults: UserDefaults = .standard,
         isFake: Bool = ProcessInfo.processInfo.arguments.contains("-FakePlex"),
         persists: Bool? = nil) {
        self.defaults = defaults
        self.isFake = isFake
        // The demo (-FakePlex) starts from a clean EQ every launch and saves nothing, so UI tests
        // never leave settings behind for each other.
        self.persists = persists ?? !isFake
        if self.persists, let data = defaults.data(forKey: Self.saveKey),
           let saved = try? JSONDecoder().decode(EQSettings.self, from: data) {
            settings = Self.cleaned(saved)
        }
        summary = settings.summary
        publishToTaps()
    }

    // After a settings restore: read the saved equalizer again and hand it to the audio side.
    func reloadFromDefaults() {
        guard persists else { return }
        if let data = defaults.data(forKey: Self.saveKey), let saved = try? JSONDecoder().decode(EQSettings.self, from: data) {
            settings = Self.cleaned(saved)
        } else {
            settings = EQSettings()
        }
        summary = settings.summary
        publishToTaps()
    }

    // PlayerModel calls this once for every AVPlayerItem it makes, with the item's number. When the EQ is
    // on or Karaoke is wanted it gives the item the audio mix (the tap); otherwise it leaves the item alone.
    // `track`: the song the item plays (for even volume; nil = no level change).
    func attach(to item: AVPlayerItem, token: Int, track: Track? = nil) {
        items.setObject(NSNumber(value: token), forKey: item)
        if needsTap { install(on: item, track: track) }
    }

    // Even volume (Batch 8): the dB for this song, and for a blend item the dB of the song before it.
    // Reads the setting now, so a change applies from the next song that gets a tap.
    private func evenLevels(track: Track?, previous: Track?, continuesPrevious: Bool) -> (db: Double, fromDB: Double?) {
        let on = defaults.object(forKey: Batch8Keys.evenVolume) as? Bool ?? Batch8Keys.evenVolumeDefault
        return EvenVolumePlan.levels(optionOn: on, lufs: track.flatMap { TraitsStore.shared.traits(for: $0)?.lufs },
                                     previousLufs: previous.flatMap { TraitsStore.shared.traits(for: $0)?.lufs },
                                     continuesPrevious: continuesPrevious)
    }

    // Like `attach`, but waits until the song has its audio mix. PlayerModel uses it for a blend item
    // BEFORE putting it into the player's queue, so the mix is never added to an item that is already
    // lined up or playing (that would rebuild its audio chain and can drop the sound for a moment).
    func attachAndWait(to item: AVPlayerItem, token: Int, continuesPrevious: Bool = false,
                           song: Track? = nil, previous: Track? = nil) async {
        items.setObject(NSNumber(value: token), forKey: item)
        guard needsTap else { return }
        guard let tracks = try? await item.asset.loadTracks(withMediaType: .audio), let track = tracks.first else { return }
        // A blend item carries on from the song before it, so its tap must not fade the sound in from silence.
        let even = evenLevels(track: song, previous: previous, continuesPrevious: continuesPrevious)
        guard EQMixPolicy.shouldAssign(needsTap: needsTap, hasMix: item.audioMix != nil, tokenKnown: true),
              let mix = EQTap.makeMix(for: track, token: token, continuesPreviousAudio: continuesPrevious,
                                      evenDB: even.db, evenFromDB: even.fromDB) else { return }
        item.audioMix = mix
    }

    // KaraokeModel: Karaoke was switched on or off.
    func setKaraokeWanted(_ on: Bool) {
        guard on != karaokeWanted else { return }
        karaokeWanted = on
        // On or off: nothing to install, every song already has its tap.
        // Off: the tap stays; the voice stage fades the change out (VoiceRamp) and then does nothing.
    }

    // StemMixerModel: the mixer is in use (or no longer).
    func setStemWanted(_ on: Bool) {
        guard on != stemWanted else { return }
        stemWanted = on
        // Nothing to install: every song already has its tap.
    }

    // EdgeVizModel: the edge visualizer was switched on or off in Settings.
    func setEdgeVizWanted(_ on: Bool) {
        guard on != edgeVizWanted else { return }
        edgeVizWanted = on
        // Nothing to install: every song already has its tap.
    }

    // MilkView: a full-screen Milk view appeared or went away.
    func setMilkWanted(_ on: Bool) {
        guard on != milkWanted else { return }
        milkWanted = on
        // Nothing to install: every song already has its tap.
    }

    // MARK: what the page changes

    func setEnabled(_ on: Bool) {
        guard on != settings.enabled else { return }
        settings.enabled = on
        commit()
        if on {
            Log.shared.write("eq on preset=\(settings.headphone == nil ? settings.preset : "headphone")")
        } else {
            Log.shared.write("eq off")
        }
    }

    func setPreset(_ name: String) {
        guard let preset = EQPresets.named(name) else { return }
        settings.preset = preset.name
        settings.gains = preset.gains
        commit()
    }

    // Moving any band slider makes the preset "Custom".
    func setGain(band: Int, db: Double) {
        guard settings.headphone == nil, band >= 0, band < EQMath.bandCount else { return }
        let value = EQSettings.snapped(db)
        guard settings.gains[band] != value else { return }
        settings.gains[band] = value
        settings.preset = EQPresets.customName
        commit()
    }

    func setPreamp(db: Double) {
        guard settings.headphone == nil else { return }
        let value = EQSettings.snappedPreamp(db)
        guard settings.preamp != value else { return }
        settings.preamp = value
        commit()
    }

    // A headphone profile replaces the bands. Using one turns the equalizer on.
    func applyHeadphone(name: String, profile: AutoEQProfile) {
        settings.headphone = EQHeadphone(name: name, preamp: profile.preamp, filters: profile.filters)
        Log.shared.write("eq headphone applied filters=\(profile.filters.count)")
        settings.enabled = true
        commit()
    }

    // Drops the headphone profile; the user's own bands and preset come back.
    func backToMyEQ() {
        guard settings.headphone != nil else { return }
        settings.headphone = nil
        Log.shared.write("eq headphone removed")
        commit()
    }

    // MARK: inside

    private static func cleaned(_ s: EQSettings) -> EQSettings {
        var s = s
        var gains = s.gains.prefix(EQMath.bandCount).map { EQSettings.snapped($0) }
        while gains.count < EQMath.bandCount { gains.append(0) }
        s.gains = gains
        s.preamp = EQSettings.snappedPreamp(s.preamp)
        if let h = s.headphone {
            if h.filters.isEmpty || h.filters.count > EQMath.maxSections { s.headphone = nil }
        }
        return s
    }

    // Saves, shows the new summary and hands the new numbers to the audio side.
    private func commit() {
        if persists, let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: Self.saveKey)
        }
        summary = settings.summary
        publishToTaps()
    }

    // The taps read these numbers. While the EQ is off they get a flat EQ (the tap may exist only for Karaoke).
    private func publishToTaps() {
        if settings.enabled {
            // The preamp is lowered by the height of the boost, so the sound has headroom. The curve is
            // measured here on the main thread, never on the audio thread.
            let filters = settings.activeFilters
            let safe = EQMath.safePreampDB(filters: filters, preampDB: settings.activePreamp)
            EQShared.shared.publish(filters: filters, preampDB: safe)
        } else {
            EQShared.shared.publish(filters: [], preampDB: 0)
        }
    }

    // Puts the equalizer on one song. The audio track loads in the background; if anything
    // goes wrong the song just plays without the EQ.
    private func install(on item: AVPlayerItem, track song: Track?) {
        Task { [weak self, weak item] in
            guard let item = item else { return }
            var failure: String?
            do {
                let tracks = try await item.asset.loadTracks(withMediaType: .audio)
                let token = self?.items.object(forKey: item)?.intValue
                guard let self = self,
                      EQMixPolicy.shouldAssign(needsTap: self.needsTap, hasMix: item.audioMix != nil,
                                               tokenKnown: token != nil),
                      let token = token else { return }
                let evenDB = self.evenLevels(track: song, previous: nil, continuesPrevious: false).db
                if let track = tracks.first, let mix = EQTap.makeMix(for: track, token: token, evenDB: evenDB) {
                    item.audioMix = mix
                    return
                }
                failure = tracks.isEmpty ? "no-track" : "tap-failed"
            } catch {
                failure = "load-failed"
            }
            if let self = self, !self.loggedAttachProblem {
                self.loggedAttachProblem = true
                Log.shared.write("eq attach skipped reason=\(failure ?? "unknown")")
            }
        }
    }
}
