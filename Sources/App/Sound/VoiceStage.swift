import Foundation
import os

// The real-time side of Karaoke: out = a * song + b * voice, per frame, with a and b ramping.
//   Normal      a = 1, b = 0
//   Karaoke     a = 1, b = -(1 - voiceLevel)     (takes the voice out, keeps `voiceLevel` of it)
//   Voice only  a = 0, b = 1
//
// Rules for the audio thread (as in EqualizerTap.swift): no allocation, no blocking locks, no
// logging, no Swift arrays, no class retain/release. Everything here works on raw memory.

// How far a and b have got toward their targets. Lives in the tap's own memory.
struct VoiceRamp {
    var a: Float = 1
    var b: Float = 0
    var targetA: Float = 1
    var targetB: Float = 0
    var stepA: Float = 0
    var stepB: Float = 0
    var remaining: Int = 0     // frames of ramp left

    // New targets: glide there over `VoiceStage.rampFrames` frames, in a straight line.
    mutating func retarget(a newA: Float, b newB: Float) {
        if newA == targetA && newB == targetB { return }
        targetA = newA
        targetB = newB
        stepA = (newA - a) / Float(VoiceStage.rampFrames)
        stepB = (newB - b) / Float(VoiceStage.rampFrames)
        remaining = VoiceStage.rampFrames
    }

    // After a seek or a new item: the song part is right at once, the voice part fades in.
    mutating func restart() {
        a = targetA
        b = 0
        stepA = 0
        stepB = targetB / Float(VoiceStage.rampFrames)
        remaining = targetB == 0 ? 0 : VoiceStage.rampFrames
    }
}

enum VoiceStage {
    static let rampFrames = 4800

    // The song frame a buffer starts on, from the player's time stamp. After a jump the stamp can lie between two
    // frames (the app's jumps are in 1/600 s, 73.5 frames at 44.1 kHz) and the sound then starts on the frame BEFORE
    // it: measured with a real player (Tests/TapPositionTests). One frame off already lets the voice's treble through
    // in Karaoke. The small extra is for stamps that are a hair under a whole frame.
    // Examples at 44100: 5.3216667 s (234685.5) is 234685; 2.7166667 s (119805.0) is 119805.
    @inline(__always)
    static func frame(seconds: Double, rate: Double) -> Int {
        Int((seconds * rate + 0.02).rounded(.down))
    }

    // A buffer's first frame is "continuous" when it follows the last one (give or take a couple of
    // frames of rounding in the time stamp). Then the old position is kept so the voice never jitters.
    static func resolveStart(reported: Int, expected: Int?) -> (start: Int, continuous: Bool) {
        if let expected = expected, abs(reported - expected) <= 2 { return (expected, true) }
        return (reported, false)
    }

    // The gains for a mode. `voiceLevel` only matters for Karaoke.
    static func gains(mode: KaraokeModel.Mode, voiceLevel: Double) -> (a: Float, b: Float) {
        switch mode {
        case .normal: return (1, 0)
        case .karaoke: return (1, -Float(1 - min(max(voiceLevel, 0), 1)))
        case .voiceOnly: return (0, 1)
        }
    }

    // Changes `song` (one pointer per channel, `frames` samples each) in place.
    //  voice:      interleaved 16-bit samples, `voiceFrames` frames of `voiceChannels` channels
    //  startFrame: the song frame of the buffer's first sample
    //  lag:        the voice for song frame f is voice frame f + lag
    //  notBefore:  song frames before this get no voice (an AutoMix blend is two songs)
    // The ramp moves one step per frame; the gain used for a frame is the one after its step, so the
    // 4800th frame has the target exactly.
    static func process(song: UnsafePointer<UnsafeMutablePointer<Float>>, songChannels: Int, frames: Int,
                        voice: UnsafePointer<Int16>, voiceFrames: Int, voiceChannels: Int,
                        startFrame: Int, notBefore: Int, lag: Int,
                        ramp: UnsafeMutablePointer<VoiceRamp>) {
        if songChannels < 1 || voiceChannels < 1 || frames < 1 { return }
        // Settled on "normal": nothing to do.
        if ramp.pointee.remaining == 0 && ramp.pointee.a == 1 && ramp.pointee.b == 0 { return }
        let scale: Float = 1.0 / 32767.0
        var frame = 0
        while frame < frames {
            if ramp.pointee.remaining > 0 {
                ramp.pointee.a += ramp.pointee.stepA
                ramp.pointee.b += ramp.pointee.stepB
                ramp.pointee.remaining -= 1
                if ramp.pointee.remaining == 0 {
                    ramp.pointee.a = ramp.pointee.targetA
                    ramp.pointee.b = ramp.pointee.targetB
                }
            }
            let a = ramp.pointee.a
            let b = ramp.pointee.b
            let songFrame = startFrame + frame
            let at = songFrame + lag
            let hasVoice = songFrame >= notBefore && at >= 0 && at < voiceFrames
            // After a blend the voice part comes in over 0.1 s instead of jumping on.
            let entry = SmoothTransition.voiceEntryGain(songFrame: songFrame, notBefore: notBefore, total: rampFrames)
            var channel = 0
            while channel < songChannels {
                var v: Float = 0
                if hasVoice {
                    if voiceChannels == songChannels {
                        v = Float(voice[at * voiceChannels + channel])
                    } else if voiceChannels == 1 {
                        v = Float(voice[at])
                    } else if songChannels == 1 {
                        var sum: Float = 0
                        var k = 0
                        while k < voiceChannels {
                            sum += Float(voice[at * voiceChannels + k])
                            k += 1
                        }
                        v = sum / Float(voiceChannels)
                    } else {
                        v = Float(voice[at * voiceChannels + min(channel, voiceChannels - 1)])
                    }
                }
                let s = song[channel]
                s[frame] = a * s[frame] + b * v * scale * entry
                channel += 1
            }
            frame += 1
        }
    }
}

// MARK: shared with the taps

// The voice state every tap reads. Plain values in raw memory.
struct VoiceSharedState {
    var token: Int = 0                         // the item that gets the voice (0 = none)
    var voice: UnsafeMutablePointer<Int16>?    // interleaved, owned by KaraokeModel
    var frames: Int = 0
    var channels: Int = 0
    var rate: Int = 0
    var lag: Int = 0
    var gainA: Float = 1
    var gainB: Float = 0
    var offsetSeconds: Double = 0              // song time = item time + this
    var notBeforeSeconds: Double = 0           // item time before which there is no voice (blends)
}

struct VoiceSharedPointers {
    var lock: UnsafeMutablePointer<os_unfair_lock>
    var state: UnsafeMutablePointer<VoiceSharedState>
}

// One for the whole app. The main thread changes it under the lock; the audio thread only try-locks
// (and holds the lock for the whole voice stage, so a voice buffer is never freed while read).
final class VoiceShared {
    static let shared = VoiceShared()
    let pointers: VoiceSharedPointers

    private init() {
        let lock = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
        let state = UnsafeMutablePointer<VoiceSharedState>.allocate(capacity: 1)
        state.initialize(to: VoiceSharedState())
        pointers = VoiceSharedPointers(lock: lock, state: state)
    }

    // Main thread: which item gets the voice and where its song time sits.
    func setItem(token: Int, offsetSeconds: Double, notBeforeSeconds: Double) {
        let p = pointers
        os_unfair_lock_lock(p.lock)
        p.state.pointee.token = token
        p.state.pointee.offsetSeconds = offsetSeconds
        p.state.pointee.notBeforeSeconds = notBeforeSeconds
        os_unfair_lock_unlock(p.lock)
    }

    // Main thread: the gains the taps ramp toward.
    func setGains(a: Float, b: Float) {
        let p = pointers
        os_unfair_lock_lock(p.lock)
        p.state.pointee.gainA = a
        p.state.pointee.gainB = b
        os_unfair_lock_unlock(p.lock)
    }

    // Main thread: swaps the voice. Returns the OLD buffer; free it only after this returns
    // (the audio thread cannot be inside the voice stage any more).
    func setVoice(_ voice: UnsafeMutablePointer<Int16>?, frames: Int, channels: Int, rate: Int, lag: Int)
        -> UnsafeMutablePointer<Int16>? {
        let p = pointers
        os_unfair_lock_lock(p.lock)
        let old = p.state.pointee.voice
        p.state.pointee.voice = voice
        p.state.pointee.frames = frames
        p.state.pointee.channels = channels
        p.state.pointee.rate = rate
        p.state.pointee.lag = lag
        os_unfair_lock_unlock(p.lock)
        return old
    }
}
