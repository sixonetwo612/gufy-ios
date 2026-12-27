import AVFoundation
import MediaToolbox
import os
import Synchronization

// The audio side of the equalizer, of Karaoke and of the stem mixer: one MTAudioProcessingTap per song that
// first takes the voice out (VoiceStage, only for the item that has the voice), then runs the stem mixer
// (StemProcessor, only while masks are ready and the mixer is in use) and then filters the audio (EQ).
// The EQ stage does nothing while the equalizer is off (the tap may exist only for Karaoke).
//
// Rules for the audio thread (the "process" callback): no allocation, no blocking locks, no logging,
// no Swift arrays, no class retain/release. So everything it touches is raw memory made up front.
// New settings reach it through EQShared: the main thread writes under a lock, the audio thread
// only try-locks and keeps its old numbers when the lock is busy.

// Raw pointers to the one set of settings every tap reads. Plain copyable values.
struct EQSharedPointers {
    var lock: UnsafeMutablePointer<os_unfair_lock>
    var generation: UnsafeMutablePointer<UInt64>   // goes up by one on every change
    var preampDB: UnsafeMutablePointer<Double>
    var count: UnsafeMutablePointer<Int32>
    var kind: UnsafeMutablePointer<Int32>          // `maxSections` entries each from here down
    var frequency: UnsafeMutablePointer<Double>
    var q: UnsafeMutablePointer<Double>
    var gain: UnsafeMutablePointer<Double>
}

// The settings the taps share. One for the whole app; it lives as long as the app does.
final class EQShared {
    static let shared = EQShared()
    let pointers: EQSharedPointers

    private init() {
        let n = EQMath.maxSections
        let lock = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
        let generation = UnsafeMutablePointer<UInt64>.allocate(capacity: 1)
        generation.initialize(to: 0)
        let preamp = UnsafeMutablePointer<Double>.allocate(capacity: 1)
        preamp.initialize(to: 0)
        let count = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
        count.initialize(to: 0)
        let kind = UnsafeMutablePointer<Int32>.allocate(capacity: n)
        kind.initialize(repeating: 0, count: n)
        let freq = UnsafeMutablePointer<Double>.allocate(capacity: n)
        freq.initialize(repeating: 1000, count: n)
        let q = UnsafeMutablePointer<Double>.allocate(capacity: n)
        q.initialize(repeating: 1, count: n)
        let gain = UnsafeMutablePointer<Double>.allocate(capacity: n)
        gain.initialize(repeating: 0, count: n)
        pointers = EQSharedPointers(lock: lock, generation: generation, preampDB: preamp, count: count,
                                    kind: kind, frequency: freq, q: q, gain: gain)
    }

    // Main thread: hand the taps a new set of filters. The taps pick it up on their next buffer.
    func publish(filters: [EQFilter], preampDB: Double) {
        let p = pointers
        os_unfair_lock_lock(p.lock)
        let n = min(filters.count, EQMath.maxSections)
        for i in 0..<n {
            p.kind[i] = Int32(filters[i].kind.rawValue)
            p.frequency[i] = filters[i].frequency
            p.q[i] = filters[i].q
            p.gain[i] = filters[i].gain
        }
        p.count.pointee = Int32(n)
        p.preampDB.pointee = preampDB
        p.generation.pointee &+= 1
        os_unfair_lock_unlock(p.lock)
    }
}

// What one tap keeps for itself. Allocated in the tap's init callback, freed in finalize.
struct EQTapContext {
    var shared: EQSharedPointers
    var seen: UInt64                         // the generation of the numbers below
    var sampleRate: Double
    var channels: Int32
    var active: Bool                         // false: the audio goes through untouched
    // The filters are a fixed set of slots (slot i is filter i), as Doubles: per slot 5 coefficients,
    // then the preamp factor (EQMath.paramCount). `current` fades to `target` over EQMath.rampFrames.
    var current: UnsafeMutablePointer<Double>
    var target: UnsafeMutablePointer<Double>
    var step: UnsafeMutablePointer<Double>   // how much `current` moves per frame while fading
    var rampLeft: Int                        // frames of fade still to go (0 = steady)
    var state: UnsafeMutablePointer<Double>  // maxChannels * maxSections * 2
    // Karaoke (voice stage)
    var token: Int                           // the item's number (PlayerModel's per-item token)
    var voice: VoiceSharedPointers
    var ramp: VoiceRamp
    var nudge = VoiceNudge()                 // a frame more or less, found by listening
    var expected: Int                        // where the next buffer should start (song frames)
    var hasExpected: Bool
    var channelPointers: UnsafeMutablePointer<UnsafeMutablePointer<Float>>   // maxChannels entries
    // Stem mixer (stem stage). The processor is made in prepare for the item's rate and freed in unprepare/finalize.
    var stemShared: StemSharedPointers
    var stem: StemProcessor? = nil
    var stemEngaged: Bool = false            // the processor has run on this stretch (until a seek or the next song)
    var stemExpected: Int = 0                // where the next buffer should start (song frames)
    var stemHasExpected: Bool = false
    var stemLevels = StemLevels()            // the last settings read, for a buffer where the lock is taken
    var stemStageOn: Bool = false
    var stemOffset: Int = 0                  // song frame = item frame + this
    var stemNote = StemDelayNote()           // how late this item's sound is; copied to StemShared when the lock is ours
    var stemLeaning: Bool = false            // the last answer of the stem stage: a part is lifted, so the limiter must run
    // The edge visualizer's meter (EdgeViz.swift): measures the final audio, only while the edge is on screen.
    var meter: BandMeter
    var meterLevels: UnsafeMutablePointer<Float>   // the 8 levels of the last finished window
    var meterRunning: Bool
    var badBuffers: Int                            // buffers where the filters made broken numbers; 3 = give up (pass through)
    var limiterGain: UnsafeMutablePointer<Float>   // the peak limiter's current volume factor (1 = untouched)
    var limiterRelease: Float                      // how fast it lets go, per frame (set in prepare)
    // Fade-in on the first buffers after prepare (a song that starts from nothing). Blend items skip it:
    // they carry on from the song before, and a dip in the middle of a blend would be heard.
    var continuesPrevious: Bool
    var fadeDone: Int                              // frames of the fade-in already played
    var fadeTotal: Int                             // frames the fade-in lasts (0 = none)
    // Soft pause and play (SoftFadeAudio.swift): this tap's own volume factor, and which epoch it has seen.
    var softGain: Float = 1
    var softEpochSeen: Int = 0
    // Even volume (Batch 8): the song's own level factor, applied after the EQ and before the limiter.
    // The numbers come from makeMix; `even` is rebuilt in prepare (never on the audio thread).
    var even: EvenGainRamp = EvenGainRamp(steady: 1)
    var evenTarget: Float = 1                      // this song's factor
    var evenFrom: Float = 1                        // the song before's factor (blend items only)
    var hasEvenFrom: Bool = false
    // Crossfeed for headphones (Batch 9b, CrossfeedAudio.swift): stereo only, right after the stem stage.
    var crossfeed = CrossfeedState()
}

private let eqMaxChannels = 8

// Reads the shared settings into the tap's own numbers. `wait` is true only off the audio thread.
private func eqRefresh(_ ctx: UnsafeMutablePointer<EQTapContext>, wait: Bool) {
    let p = ctx.pointee.shared
    if wait {
        os_unfair_lock_lock(p.lock)
    } else if !os_unfair_lock_trylock(p.lock) {
        return   // the main thread is writing: keep the old numbers for this buffer
    }
    if p.generation.pointee != ctx.pointee.seen {
        let slots = EQMath.maxSections
        let target = ctx.pointee.target
        EQMath.writeFlat(target, slots: slots)
        let count = Int(p.count.pointee)
        for i in 0..<min(count, slots) {
            let kind = EQBandKind(rawValue: Int(p.kind[i])) ?? .peak
            EQMath.writeSlot(target + i * 5, kind: kind, frequency: p.frequency[i], gainDB: p.gain[i],
                             q: p.q[i], sampleRate: ctx.pointee.sampleRate)
        }
        target[slots * 5] = EQMath.linearGain(db: p.preampDB.pointee)
        // Fade to the new numbers instead of jumping, so nothing clicks.
        ctx.pointee.rampLeft = EQMath.beginRamp(current: ctx.pointee.current, target: target,
                                                step: ctx.pointee.step, slots: slots)
        ctx.pointee.seen = p.generation.pointee
    }
    os_unfair_lock_unlock(p.lock)
}

private let eqTapInit: MTAudioProcessingTapInitCallback = { _, clientInfo, storageOut in
    // clientInfo is a small Int made by EQTap.makeMix: the item's number. Read it and free it here.
    var token = 0
    var continues = false
    var evenTarget: Float = 1
    var evenFrom: Float = 1
    var hasEvenFrom = false
    if let raw = clientInfo {
        // Slots: token, continues, even dB (Float bits), has-from, from dB (Float bits).
        let box = raw.assumingMemoryBound(to: Int.self)
        token = box[0]
        continues = box[1] != 0
        evenTarget = EvenVolume.factor(db: Double(Float(bitPattern: UInt32(truncatingIfNeeded: box[2]))))
        hasEvenFrom = box[3] != 0
        evenFrom = EvenVolume.factor(db: Double(Float(bitPattern: UInt32(truncatingIfNeeded: box[4]))))
        box.deallocate()
    }
    let channelPointers = UnsafeMutablePointer<UnsafeMutablePointer<Float>>.allocate(capacity: eqMaxChannels)
    let n = EQMath.maxSections
    let params = EQMath.paramCount(slots: n)
    let current = UnsafeMutablePointer<Double>.allocate(capacity: params)
    let target = UnsafeMutablePointer<Double>.allocate(capacity: params)
    let step = UnsafeMutablePointer<Double>.allocate(capacity: params)
    current.initialize(repeating: 0, count: params)
    target.initialize(repeating: 0, count: params)
    step.initialize(repeating: 0, count: params)
    EQMath.writeFlat(current, slots: n)
    EQMath.writeFlat(target, slots: n)
    let state = UnsafeMutablePointer<Double>.allocate(capacity: eqMaxChannels * n * 2)
    state.initialize(repeating: 0, count: eqMaxChannels * n * 2)
    let meterLevels = UnsafeMutablePointer<Float>.allocate(capacity: EdgeMath.bands)
    meterLevels.initialize(repeating: 0, count: EdgeMath.bands)
    let limiterGain = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    limiterGain.initialize(to: 1)
    let ctx = UnsafeMutablePointer<EQTapContext>.allocate(capacity: 1)
    ctx.initialize(to: EQTapContext(shared: EQShared.shared.pointers, seen: UInt64.max, sampleRate: 44100,
                                    channels: 2, active: false,
                                    current: current, target: target, step: step, rampLeft: 0, state: state,
                                    token: token, voice: VoiceShared.shared.pointers, ramp: VoiceRamp(),
                                    expected: 0, hasExpected: false, channelPointers: channelPointers,
                                    stemShared: StemShared.shared.pointers,
                                    meter: BandMeter(sampleRate: 44100), meterLevels: meterLevels, meterRunning: false,
                                    badBuffers: 0, limiterGain: limiterGain,
                                    limiterRelease: EQMath.limiterRelease(sampleRate: 44100),
                                    continuesPrevious: continues, fadeDone: 0, fadeTotal: 0))
    ctx.pointee.evenTarget = evenTarget
    ctx.pointee.evenFrom = evenFrom
    ctx.pointee.hasEvenFrom = hasEvenFrom
    ctx.pointee.even = EvenGainRamp(steady: evenTarget)
    storageOut.pointee = UnsafeMutableRawPointer(ctx)
}

private let eqTapFinalize: MTAudioProcessingTapFinalizeCallback = { tap in
    let ctx = MTAudioProcessingTapGetStorage(tap).assumingMemoryBound(to: EQTapContext.self)
    ctx.pointee.stem?.deallocate()
    ctx.pointee.stem = nil
    ctx.pointee.current.deallocate()
    ctx.pointee.target.deallocate()
    ctx.pointee.step.deallocate()
    ctx.pointee.state.deallocate()
    ctx.pointee.channelPointers.deallocate()
    ctx.pointee.meter.deallocate()
    ctx.pointee.meterLevels.deallocate()
    ctx.pointee.limiterGain.deallocate()
    ctx.deinitialize(count: 1)
    ctx.deallocate()
}

// Called before audio flows (not on the audio thread). Checks the format and gets the filters ready.
private let eqTapPrepare: MTAudioProcessingTapPrepareCallback = { tap, _, format in
    let ctx = MTAudioProcessingTapGetStorage(tap).assumingMemoryBound(to: EQTapContext.self)
    let f = format.pointee
    let isFloat = f.mFormatID == kAudioFormatLinearPCM
        && (f.mFormatFlags & kAudioFormatFlagIsFloat) != 0 && f.mBitsPerChannel == 32
    let separate = (f.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
    let channels = Int(f.mChannelsPerFrame)
    ctx.pointee.sampleRate = f.mSampleRate
    ctx.pointee.channels = Int32(channels)
    // Anything unexpected: the tap stays inactive and the audio passes through untouched.
    ctx.pointee.active = EQTapFormat.isSupported(isLinearPCM: f.mFormatID == kAudioFormatLinearPCM, isFloat: isFloat,
                                                 bitsPerChannel: 32, nonInterleaved: separate,
                                                 channels: channels, maxChannels: eqMaxChannels)
        && f.mSampleRate >= 8000 && f.mSampleRate <= 384000
    ctx.pointee.badBuffers = 0
    // The stem mixer's processor for this item's rate (stereo only). Made here, never on the audio thread.
    ctx.pointee.stem?.deallocate()
    ctx.pointee.stem = nil
    ctx.pointee.stemEngaged = false
    ctx.pointee.stemHasExpected = false
    if ctx.pointee.active, channels == 2, let layout = StemRates.layout(rate: Int(f.mSampleRate)) {
        ctx.pointee.stem = StemProcessor(size: layout.size, hop: layout.hop)
    }
    // A new note for the hand-over: what the mixer can do to this item, nothing played yet.
    ctx.pointee.stemNote = StemDelayNote(token: ctx.pointee.token, rate: Int(f.mSampleRate), window: ctx.pointee.stem?.latency ?? 0)
    os_unfair_lock_lock(ctx.pointee.stemShared.lock)
    ctx.pointee.stemShared.write(ctx.pointee.stemNote)
    os_unfair_lock_unlock(ctx.pointee.stemShared.lock)
    // Crossfeed: cold filters, the amount wanted right now (no glide at a song start).
    ctx.pointee.crossfeed.reset(sampleRate: f.mSampleRate,
                                amount: Float(bitPattern: crossfeedAmountBits.load(ordering: .relaxed)))
    // The limiter starts fresh for each song and format.
    ctx.pointee.limiterGain.pointee = 1
    ctx.pointee.limiterRelease = EQMath.limiterRelease(sampleRate: f.mSampleRate)
    // Even volume: a blend item moves from the song before's level to its own; any other item starts at its own
    // level (the fade-in hides the start).
    if ctx.pointee.continuesPrevious && ctx.pointee.hasEvenFrom {
        ctx.pointee.even = EvenGainRamp(from: ctx.pointee.evenFrom, to: ctx.pointee.evenTarget,
                                        frames: EvenGainRamp.rampFrames(sampleRate: f.mSampleRate))
    } else {
        ctx.pointee.even = EvenGainRamp(steady: ctx.pointee.evenTarget)
    }
    ctx.pointee.state.update(repeating: 0, count: eqMaxChannels * EQMath.maxSections * 2)
    ctx.pointee.seen = UInt64.max
    // The filters start cold (empty memory), so they must not jump to the settings: start flat and fade
    // to the settings over EQMath.rampFrames (about 23 ms). eqRefresh sets the fade up from `current`.
    EQMath.writeFlat(ctx.pointee.current, slots: EQMath.maxSections)
    ctx.pointee.rampLeft = 0
    eqRefresh(ctx, wait: true)
    // The sound itself fades in over about 20 ms on the first buffers (not for a blend item).
    // Soft pause/play: start at whatever level the player is moving towards right now.
    ctx.pointee.softEpochSeen = softEpoch.load(ordering: .acquiring)
    ctx.pointee.softGain = Float(bitPattern: softTargetBits.load(ordering: .relaxed))
    ctx.pointee.fadeDone = 0
    ctx.pointee.fadeTotal = ctx.pointee.continuesPrevious ? 0 : SmoothTransition.fadeInFrames(sampleRate: f.mSampleRate)
    ctx.pointee.hasExpected = false
    ctx.pointee.ramp = VoiceRamp()
    // A fresh meter for this song's sample rate (made here, never on the audio thread).
    ctx.pointee.meter.deallocate()
    ctx.pointee.meter = BandMeter(sampleRate: Float(f.mSampleRate))
    ctx.pointee.meterRunning = false
    let rate = Int(f.mSampleRate)
    let active = ctx.pointee.active
    let token = ctx.pointee.token
    let why = !isFloat ? "not-float" : (!separate ? "interleaved" : "channels")
    DispatchQueue.main.async {
        // Karaoke wants to know the rate this item is processed at (the voice must match it).
        Task { @MainActor in AppServices.karaoke?.tapPrepared(token: token, rate: rate, channels: channels, active: active) }
        Task { @MainActor in AppServices.stem?.tapPrepared(token: token, rate: rate, channels: channels, active: active) }
        if active {
            Log.shared.write("eq attach ok rate=\(rate) ch=\(channels) item=\(token)")
        } else {
            Log.shared.write("eq attach skipped reason=\(why)")
        }
    }
}

private let eqTapUnprepare: MTAudioProcessingTapUnprepareCallback = { tap in
    // Audio has stopped flowing: the stem processor is not in use any more.
    let ctx = MTAudioProcessingTapGetStorage(tap).assumingMemoryBound(to: EQTapContext.self)
    ctx.pointee.stem?.deallocate()
    ctx.pointee.stem = nil
    ctx.pointee.stemEngaged = false
    Log.shared.write("eq tap unprepare item=\(ctx.pointee.token)")
}

// Karaoke's part of the audio thread: takes the voice out of (or keeps only the voice in) this buffer.
// Only the item whose number matches the shared one gets the voice (the player pre-rolls the NEXT item).
// The shared lock is held for the whole stage, so the voice cannot be freed under us; when the main
// thread holds it we skip the voice for this buffer.
private func voiceStage(_ ctx: UnsafeMutablePointer<EQTapContext>, _ bufferList: UnsafeMutablePointer<AudioBufferList>,
                        frameCount: Int, range: CMTimeRange) {
    if frameCount < 1 || !range.start.isValid { return }
    let rate = ctx.pointee.sampleRate
    let reported = Int((range.start.seconds * rate).rounded())
    let resolved = VoiceStage.resolveStart(reported: reported, expected: ctx.pointee.hasExpected ? ctx.pointee.expected : nil)
    ctx.pointee.expected = resolved.start + frameCount
    ctx.pointee.hasExpected = true
    if !resolved.continuous { ctx.pointee.nudge.reset() }
    let p = ctx.pointee.voice
    // The main thread holds it for a few words only: look again a few times, or the voice would be back for a moment.
    var locked = os_unfair_lock_trylock(p.lock)
    var tries = 0
    while !locked && tries < 20 { locked = os_unfair_lock_trylock(p.lock); tries += 1 }
    if !locked { return }
    defer { os_unfair_lock_unlock(p.lock) }
    let shared = p.state
    guard shared.pointee.token == ctx.pointee.token || shared.pointee.nextToken == ctx.pointee.token,
          let voice = shared.pointee.voice,
          shared.pointee.rate == Int(rate) else { return }
    let list = UnsafeMutableAudioBufferListPointer(bufferList)
    let channels = list.count
    if channels < 1 || channels > eqMaxChannels { return }
    var count = frameCount
    var channel = 0
    while channel < channels {
        guard let data = list[channel].mData else { return }
        count = min(count, Int(list[channel].mDataByteSize) / MemoryLayout<Float>.size)
        ctx.pointee.channelPointers[channel] = data.assumingMemoryBound(to: Float.self)
        channel += 1
    }
    ctx.pointee.ramp.retarget(a: shared.pointee.gainA, b: shared.pointee.gainB)
    // A seek or a first buffer: the voice part fades in again.
    if !resolved.continuous { ctx.pointee.ramp.restart() }
    let offset = Int((shared.pointee.offsetSeconds * rate).rounded())
    let notBefore = Int(((shared.pointee.notBeforeSeconds + shared.pointee.offsetSeconds) * rate).rounded())
    let startFrame = resolved.start + offset
    let lag = shared.pointee.lag
    // Listen only while the voice is in use and the song plays alone.
    if ctx.pointee.ramp.targetB != 0, startFrame >= notBefore {
        ctx.pointee.nudge.listen(song: ctx.pointee.channelPointers[0], songChannels: channels, count: count,
                                 voice: UnsafePointer(voice), voiceFrames: shared.pointee.frames,
                                 voiceChannels: shared.pointee.channels, at: startFrame + lag)
    }
    VoiceStage.process(song: UnsafePointer(ctx.pointee.channelPointers), songChannels: channels, frames: count,
                       voice: UnsafePointer(voice), voiceFrames: shared.pointee.frames,
                       voiceChannels: shared.pointee.channels, startFrame: startFrame,
                       notBefore: notBefore, lag: lag + ctx.pointee.nudge.frames, ramp: &ctx.pointee.ramp)
}

// The stem mixer's part of the audio thread: scales the song's parts (voice, drums, bass, other) with the
// server's masks. The mixer's sound comes out one window (46 ms) late, so every change between "in use" and "not in
// use" is a jump. These rules keep those jumps out of the music:
// - While the mixer is wanted EVERY item runs through it from its first buffer (and from the first one after a jump), also before its masks are here and
//   while it waits for its turn (no masks = the plain sound, equally late). All songs are then late by the same amount.
// - A song the mixer ran on stays late when it is switched off, until a jump. How late each item really is goes into
//   its StemDelayNote; the hand-over lines the two players up with that.
// - While it is not wanted the processor only remembers the last moment, so it can fade in when a slider moves.
// The shared lock is held for the whole stage, so the mask memory cannot be freed under us; when somebody else holds
// it this buffer plays without masks (skipping it would be a jump).
private func stemStage(_ ctx: UnsafeMutablePointer<EQTapContext>, _ bufferList: UnsafeMutablePointer<AudioBufferList>,
                       frameCount: Int, range: CMTimeRange) -> Bool {
    guard let processor = ctx.pointee.stem, frameCount > 0, range.start.isValid else { ctx.pointee.stemLeaning = false; return false }
    let list = UnsafeMutableAudioBufferListPointer(bufferList)
    guard list.count == 2, let leftData = list[0].mData, let rightData = list[1].mData else { ctx.pointee.stemLeaning = false; return false }
    let count = min(frameCount, Int(list[0].mDataByteSize) / MemoryLayout<Float>.size,
                    Int(list[1].mDataByteSize) / MemoryLayout<Float>.size)
    if count < 1 { ctx.pointee.stemLeaning = false; return false }
    let left = leftData.assumingMemoryBound(to: Float.self)
    let right = rightData.assumingMemoryBound(to: Float.self)
    let rate = ctx.pointee.sampleRate
    let reported = Int((range.start.seconds * rate).rounded())
    let resolved = VoiceStage.resolveStart(reported: reported, expected: ctx.pointee.stemHasExpected ? ctx.pointee.stemExpected : nil)
    ctx.pointee.stemExpected = resolved.start + frameCount
    ctx.pointee.stemHasExpected = true

    let p = ctx.pointee.stemShared
    var locked = os_unfair_lock_trylock(p.lock)
    var tries = 0
    while !locked && tries < 20 { locked = os_unfair_lock_trylock(p.lock); tries += 1 }
    defer { if locked { os_unfair_lock_unlock(p.lock) } }
    var window = StemMaskWindow()
    var stage = StageInput.off
    if locked {
        let shared = p.state
        ctx.pointee.stemLevels = shared.pointee.levels
        ctx.pointee.stemStageOn = shared.pointee.stageOn
        // Song time: item time plus the offset. Only the item that plays has one; the others have no masks yet.
        ctx.pointee.stemOffset = shared.pointee.token == ctx.pointee.token ? Int((shared.pointee.offsetSeconds * rate).rounded()) : 0
        if shared.pointee.token == ctx.pointee.token, shared.pointee.ready, shared.pointee.rate == Int(rate) {
            window = shared.pointee.window
            if shared.pointee.stageOn {
                stage = shared.pointee.stageLayout.input(headYaw: shared.pointee.headYaw, sampleRate: rate,
                                                         lean: shared.pointee.stageLean)
            }
        }
    }
    let levels = ctx.pointee.stemLevels
    let wanted = !levels.isFlat || ctx.pointee.stemStageOn
    // A seek with the mixer back at flat: the plain sound again.
    if !resolved.continuous && !wanted { ctx.pointee.stemEngaged = false }
    if !ctx.pointee.stemEngaged {
        if wanted && !resolved.continuous {
            // The item's first buffer, wherever it starts (also a late join or a song loaded at a spot), or the first
            // after a jump: as late as every other song. A next song that was made ready before the mixer was switched
            // on is made late by jumping it to its start again (PlayerModel.primeSpare).
            processor.forget()                      // what came before the jump must not be heard after it
            ctx.pointee.stemEngaged = true
        } else if wanted && processor.filled {
            processor.fadeFromDirect()              // in the middle of a song
            ctx.pointee.stemEngaged = true
        } else {
            processor.feed(left: left, right: right, frames: count, songFrame: resolved.start)
            ctx.pointee.stemNote.add(start: resolved.start, frames: count, late: 0, continuous: resolved.continuous)
            if locked { p.write(ctx.pointee.stemNote) }
            ctx.pointee.stemLeaning = false
            return false
        }
    }
    processor.process(left: left, right: right, frames: count, songFrame: resolved.start, maskOffset: ctx.pointee.stemOffset,
                      levels: levels, window: window, stage: stage)
    ctx.pointee.stemNote.add(start: resolved.start, frames: count, late: processor.latency, continuous: resolved.continuous)
    if locked { p.write(ctx.pointee.stemNote) }
    let leaning = ctx.pointee.stemStageOn && processor.leaning
    ctx.pointee.stemLeaning = leaning
    return leaning
}

// The edge visualizer's part of the audio thread: measures the 8 bands of the final audio, but only while
// something on screen wants them (one atomic read per buffer otherwise). The result goes out as one
// atomic number, so nothing waits and nothing is torn.
private func meterStage(_ ctx: UnsafeMutablePointer<EQTapContext>, _ bufferList: UnsafeMutablePointer<AudioBufferList>,
                        frameCount: Int) {
    // The edge line and the full-screen Milk view can each want the meter (MilkAudio.swift has Milk's part).
    let edgeWanted = edgeMeterWanted.load(ordering: .relaxed)
    let milkWanted = milkMeterWanted.load(ordering: .relaxed)
    if !edgeWanted && !milkWanted {
        if ctx.pointee.meterRunning {
            ctx.pointee.meter.reset()      // half-collected samples are stale by the time it is wanted again
            ctx.pointee.meterRunning = false
        }
        return
    }
    ctx.pointee.meterRunning = true
    let list = UnsafeMutableAudioBufferListPointer(bufferList)
    let channels = min(list.count, eqMaxChannels)
    if channels < 1 { return }
    var count = frameCount
    var channel = 0
    while channel < channels {
        guard let data = list[channel].mData else { return }
        count = min(count, Int(list[channel].mDataByteSize) / MemoryLayout<Float>.size)
        ctx.pointee.channelPointers[channel] = data.assumingMemoryBound(to: Float.self)
        channel += 1
    }
    if ctx.pointee.meter.feed(channels: UnsafePointer(ctx.pointee.channelPointers), channelCount: channels,
                              frames: count, levels: ctx.pointee.meterLevels) {
        edgeLevelsWord.store(EdgeLevelsPacking.pack(ctx.pointee.meterLevels), ordering: .relaxed)
        edgeLevelsTick.wrappingAdd(1, ordering: .relaxed)
        // Milk: the three energies of the same window (only while a Milk view is on screen).
        if milkWanted { milkPublishEnergies(ctx.pointee.meter.energies) }
    }
    // Milk: the last 512 frames of each side (channel 1 is the right side; a mono song gives the same twice).
    if milkWanted {
        let leftSide = UnsafePointer(ctx.pointee.channelPointers[0])
        let rightSide = UnsafePointer(ctx.pointee.channelPointers[channels > 1 ? 1 : 0])
        milkPublishWave(left: leftSide, right: rightSide, frames: count)
    }
}

// Fades the first ~20 ms after prepare in from silence (pure maths: SmoothTransition). Nothing allocates.
// Crossfeed (Batch 9b): stereo items only; passes untouched while off (CrossfeedState's rules).
private func crossfeedStage(_ ctx: UnsafeMutablePointer<EQTapContext>, _ bufferList: UnsafeMutablePointer<AudioBufferList>,
                            frameCount: Int) {
    guard ctx.pointee.channels == 2, frameCount > 0 else { return }
    let target = Float(bitPattern: crossfeedAmountBits.load(ordering: .relaxed))
    if target == 0 && ctx.pointee.crossfeed.amount == 0 { return }
    let list = UnsafeMutableAudioBufferListPointer(bufferList)
    guard list.count >= 2, let left = list[0].mData, let right = list[1].mData else { return }
    let count = min(frameCount, Int(list[0].mDataByteSize) / MemoryLayout<Float>.size,
                    Int(list[1].mDataByteSize) / MemoryLayout<Float>.size)
    ctx.pointee.crossfeed.process(left: left.assumingMemoryBound(to: Float.self),
                                  right: right.assumingMemoryBound(to: Float.self), count: count, target: target)
}

private func fadeInStage(_ ctx: UnsafeMutablePointer<EQTapContext>, _ bufferList: UnsafeMutablePointer<AudioBufferList>,
                         frameCount: Int) {
    let total = ctx.pointee.fadeTotal
    let done = ctx.pointee.fadeDone
    if done >= total { return }
    let list = UnsafeMutableAudioBufferListPointer(bufferList)
    var channel = 0
    while channel < list.count && channel < eqMaxChannels {
        let buffer = list[channel]
        if let data = buffer.mData {
            let count = min(frameCount, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
            SmoothTransition.applyFadeIn(samples: data.assumingMemoryBound(to: Float.self), count: count,
                                         startFrame: done, total: total)
        }
        channel += 1
    }
    ctx.pointee.fadeDone = done + frameCount
}

// Soft pause and play: moves this tap's volume factor towards the player's target (pure maths: SoftFade).
// At full volume with nothing to do it costs two atomic reads.
private func softFadeStage(_ ctx: UnsafeMutablePointer<EQTapContext>, _ bufferList: UnsafeMutablePointer<AudioBufferList>,
                           frameCount: Int) {
    let epoch = softEpoch.load(ordering: .acquiring)
    if epoch != ctx.pointee.softEpochSeen {
        ctx.pointee.softEpochSeen = epoch
        ctx.pointee.softGain = Float(bitPattern: softStartBits.load(ordering: .relaxed))
    }
    let target = Float(bitPattern: softTargetBits.load(ordering: .relaxed))
    let start = ctx.pointee.softGain
    if start == 1 && target == 1 { return }
    let seconds = Double(Float(bitPattern: softSecondsBits.load(ordering: .relaxed)))
    let step = SoftFade.step(seconds: seconds, sampleRate: ctx.pointee.sampleRate)
    let list = UnsafeMutableAudioBufferListPointer(bufferList)
    var channel = 0
    while channel < list.count && channel < eqMaxChannels {
        let buffer = list[channel]
        if let data = buffer.mData {
            let count = min(frameCount, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
            SoftFade.apply(samples: data.assumingMemoryBound(to: Float.self), count: count,
                           start: start, target: target, step: step)
        }
        channel += 1
    }
    ctx.pointee.softGain = SoftFade.gain(start: start, target: target, step: step, after: frameCount)
}

// The audio thread. Nothing in here may allocate, wait, log or touch a class.
private let eqTapProcess: MTAudioProcessingTapProcessCallback = { tap, frames, _, bufferList, framesOut, flagsOut in
    var range = CMTimeRange()
    let status = MTAudioProcessingTapGetSourceAudio(tap, frames, bufferList, flagsOut, &range, framesOut)
    if status != noErr {
        // No source audio came: report no frames rather than leave the buffer half filled.
        framesOut.pointee = 0
        return
    }
    let ctx = MTAudioProcessingTapGetStorage(tap).assumingMemoryBound(to: EQTapContext.self)
    if !ctx.pointee.active { return }
    voiceStage(ctx, bufferList, frameCount: Int(framesOut.pointee), range: range)
    let leaning = stemStage(ctx, bufferList, frameCount: Int(framesOut.pointee), range: range)
    crossfeedStage(ctx, bufferList, frameCount: Int(framesOut.pointee))
    eqRefresh(ctx, wait: false)
    let slots = EQMath.maxSections
    let frameCount = Int(framesOut.pointee)
    let flat = EQMath.isFlat(current: ctx.pointee.current, slots: slots, rampLeft: ctx.pointee.rampLeft)
    if flat && ctx.pointee.even.isUnity && !leaning {
        // Flat settings and no even-volume change: the audio passes untouched (and the filter memory is cleared).
        ctx.pointee.state.update(repeating: 0, count: eqMaxChannels * slots * 2)
        ctx.pointee.limiterGain.pointee = 1
    } else {
        if flat { ctx.pointee.state.update(repeating: 0, count: eqMaxChannels * slots * 2) }
        let list = UnsafeMutableAudioBufferListPointer(bufferList)
        var channel = 0
        var limitCount = frameCount
        var limitChannels = 0
        while channel < list.count && channel < eqMaxChannels {
            let buffer = list[channel]
            if let data = buffer.mData {
                let count = min(frameCount, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
                let floats = data.assumingMemoryBound(to: Float.self)
                limitCount = min(limitCount, count)
                ctx.pointee.channelPointers[limitChannels] = floats
                limitChannels += 1
                if !flat {
                    EQMath.processChannelRamped(samples: floats, count: count,
                                                current: ctx.pointee.current, step: ctx.pointee.step,
                                                rampLeft: ctx.pointee.rampLeft,
                                                state: ctx.pointee.state + channel * slots * 2, slots: slots)
                    // Fail open: a broken filter must never mute the song. Bad numbers become silence for
                    // that buffer, the filter memory is cleared, and after 3 bad buffers the EQ stops for this song.
                    if EQSafety.scrub(floats, count: count) > 0 {
                        ctx.pointee.state.update(repeating: 0, count: eqMaxChannels * slots * 2)
                        ctx.pointee.badBuffers += 1
                        if ctx.pointee.badBuffers >= 3 { ctx.pointee.active = false }
                    }
                }
            }
            channel += 1
        }
        // Even volume: after the filters, before the limiter (so a boost can never clip).
        if limitChannels > 0 {
            ctx.pointee.even.apply(channels: UnsafePointer(ctx.pointee.channelPointers),
                                   channelCount: limitChannels, count: limitCount)
            // Peak limiter over all channels together, then the soft limiter as a last backstop.
            EQMath.limit(channels: UnsafePointer(ctx.pointee.channelPointers), channelCount: limitChannels,
                         count: limitCount, gain: ctx.pointee.limiterGain, release: ctx.pointee.limiterRelease)
        }
        if !flat {
            ctx.pointee.rampLeft = EQMath.advanceRamp(current: ctx.pointee.current, step: ctx.pointee.step,
                                                      target: ctx.pointee.target, slots: slots,
                                                      rampLeft: ctx.pointee.rampLeft, frames: frameCount)
        }
    }
    fadeInStage(ctx, bufferList, frameCount: frameCount)
    softFadeStage(ctx, bufferList, frameCount: frameCount)
    // The edge visualizer measures what is left: the final audio, also when the EQ was flat.
    meterStage(ctx, bufferList, frameCount: frameCount)
}

enum EQTap {
    // An audio mix that runs the voice stage and the equalizer on this track, or nil if the tap could
    // not be made. `token` is the item's number (PlayerModel's), so only the right item gets the voice.
    // `continuesPreviousAudio`: this item carries on from the song before (an AutoMix blend), so no fade-in.
    static func makeMix(for track: AVAssetTrack, token: Int, continuesPreviousAudio: Bool = false,
                        evenDB: Double = 0, evenFromDB: Double? = nil) -> AVAudioMix? {
        // The small box the tap reads in its init callback (and frees there): token, continues,
        // even dB, has-from, from dB. The dB values travel as Float bit patterns.
        let box = UnsafeMutablePointer<Int>.allocate(capacity: 5)
        box.initialize(to: token)
        (box + 1).initialize(to: continuesPreviousAudio ? 1 : 0)
        (box + 2).initialize(to: Int(Float(evenDB).bitPattern))
        (box + 3).initialize(to: evenFromDB != nil ? 1 : 0)
        (box + 4).initialize(to: Int(Float(evenFromDB ?? 0).bitPattern))
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: UnsafeMutableRawPointer(box),
            init: eqTapInit,
            finalize: eqTapFinalize,
            prepare: eqTapPrepare,
            unprepare: eqTapUnprepare,
            process: eqTapProcess)
        var tapRef: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks,
                                                kMTAudioProcessingTapCreationFlag_PreEffects, &tapRef)
        guard status == noErr, let tap = tapRef else {
            box.deallocate()   // the tap never took it
            return nil
        }
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        return mix
    }
}
