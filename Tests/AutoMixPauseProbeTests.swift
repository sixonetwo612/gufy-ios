import XCTest
import UIKit
import AVFoundation
import MediaToolbox
@testable import GufyPlayer

// MEASUREMENT ONLY. This file finds out where AutoMix music pauses come from. It asserts almost nothing
// (only that playback ran), so the numbers always come out. Every result line starts with "AMPAUSE".
//
// All sound is a made-up 440 Hz tone (no real songs). The tone is continuous in "play time" G across
// every join (song, blend, rest of song), so a clean join has no jump in the samples; a dropped or
// repeated chunk shows up as a jump, and a hole as a run of silence.
//
// What is measured, per scenario and per window (a stretch of play time around the moment of interest):
//   pause   : the biggest rise of (host clock minus play position), in ms. A real pause makes it jump up.
//   stall   : the biggest single-sample-pair lag, ms (noisy: includes sampler jitter).
//   ahead   : the biggest single-sample-pair lead, ms (play position jumping forward).
//   stat    : number of timeControlStatus changes. stalls: AVPlayerItemPlaybackStalled count.
//   prep/unp: tap prepare / unprepare calls.  gap: biggest extra time between tap callbacks, ms.
//   step    : biggest sample-to-sample step (x1000, a 440 Hz tone at 0.5 gives about 31). jumps: steps over 80.
//   sil     : longest run of near-silent samples, ms.  cbs: tap callbacks seen.

// MARK: - the clock

private func nowSec() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }

// MARK: - the measuring tap

// What each tap carries: the shared probe, which item it is, and the format it was prepared with.
private final class TapBox {
    let probe: TapProbe
    let tag: Int32
    var rate: Float = 44100
    var channels = 2
    var interleaved = false
    var isFloat = true
    init(probe: TapProbe, tag: Int32) { self.probe = probe; self.tag = tag }
}

// Collects what the audio thread sees. Written for measuring, not for being strict about threads.
private final class TapProbe {
    struct Rec {
        var t: Double = 0        // host time of the callback
        var ta: Double = 0       // audio time delivered so far (play time G, once the tone has started)
        var frames: Int32 = 0
        var tag: Int32 = 0
        var rate: Float = 0
        var maxStep: Float = 0
        var jumps: Int32 = 0
        var silent: Int32 = 0    // longest silent run touching this callback (frames)
        var psi: Float = 0       // phase of the 440 Hz tone against the tap's own running audio time, degrees (phaseOn only)
        var amp: Float = 0       // tone strength in this callback (0.5 = full), phaseOn only
    }
    struct Ev { var t: Double; var kind: String; var rate: Double; var tag: Int32; var ta: Double }

    let cap = 30000
    let recs: UnsafeMutablePointer<Rec>
    var count = 0
    var recording = false
    // Optional gain ramp done inside the tap: from play time `fadeAt` the sound fades to zero over `fadeLen` seconds.
    var phaseOn = false
    var fadeAt: Double = -1
    var fadeLen: Double = 0.03
    private var last: Float = 0
    private var started = false
    private var silentRun: Int32 = 0
    private var cumulative: Double = 0
    var nonFloat = 0
    private let lock = NSLock()
    private var events: [Ev] = []

    init() {
        recs = UnsafeMutablePointer<Rec>.allocate(capacity: cap)
        recs.initialize(repeating: Rec(), count: cap)
    }
    deinit { recs.deallocate() }

    func log(_ kind: String, rate: Double, tag: Int32) {
        lock.lock(); events.append(Ev(t: nowSec(), kind: kind, rate: rate, tag: tag, ta: cumulative)); lock.unlock()
    }
    func allEvents() -> [Ev] { lock.lock(); defer { lock.unlock() }; return events }
    func allRecs() -> [Rec] { Array(UnsafeBufferPointer(start: recs, count: min(count, cap))) }

    // Called on the audio thread with the buffer of one callback.
    func consume(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int, box: TapBox) {
        let t = nowSec()
        guard recording, frames > 0, count < cap else { return }
        let abl = UnsafeMutableAudioBufferListPointer(list)
        guard abl.count > 0, let data = abl[0].mData, box.isFloat else { nonFloat += 1; return }
        let p = data.assumingMemoryBound(to: Float.self)
        let stride = box.interleaved ? max(1, box.channels) : 1
        let rate = Double(box.rate)
        if fadeAt >= 0 {
            let chans = box.interleaved ? max(1, box.channels) : 1
            for b in 0..<abl.count {
                guard let raw = abl[b].mData else { continue }
                let q = raw.assumingMemoryBound(to: Float.self)
                for n in 0..<frames {
                    let c = cumulative + Double(n) / rate
                    if c <= fadeAt { continue }
                    let g = Float(max(0, 1 - (c - fadeAt) / fadeLen))
                    for ch in 0..<chans { q[n * chans + ch] *= g }
                }
            }
        }
        var rec = Rec()
        rec.t = t; rec.frames = Int32(frames); rec.tag = box.tag; rec.rate = box.rate; rec.ta = cumulative
        if phaseOn, started, frames >= 64 {
            // If the audio is delivered without any hole or repeat, psi stays near 0. A silent chunk that is
            // INSERTED (everything after it comes later) shifts psi; one that REPLACES audio leaves psi at 0.
            var sa = 0.0, sb = 0.0
            let ta0 = cumulative
            for n in 0..<frames {
                let ph = 2 * Double.pi * 440 * (ta0 + Double(n) / rate)
                let x = Double(p[n * stride])
                sa += x * sin(ph); sb += x * cos(ph)
            }
            rec.psi = Float(atan2(sb, sa) * 180 / Double.pi)
            rec.amp = Float(hypot(sa, sb) / Double(frames) * 2)
        }
        var i = 0
        while i < frames {
            let x = p[i * stride]
            i += 1
            if !started {
                if abs(x) > 0.1 { started = true; last = x } else { continue }
            } else {
                let step = abs(x - last)
                if step > rec.maxStep { rec.maxStep = step }
                if step > 0.08 { rec.jumps += 1 }
                last = x
            }
            if abs(x) < 0.002 {
                silentRun += 1
                if silentRun > rec.silent { rec.silent = silentRun }
            } else {
                silentRun = 0
            }
            cumulative += 1.0 / rate
        }
        if !started { rec.ta = -1 }
        recs[count] = rec
        count += 1
    }
}

private let probeInit: MTAudioProcessingTapInitCallback = { _, clientInfo, storageOut in
    storageOut.pointee = clientInfo
}
private let probeFinalize: MTAudioProcessingTapFinalizeCallback = { tap in
    Unmanaged<TapBox>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
}
private let probePrepare: MTAudioProcessingTapPrepareCallback = { tap, _, format in
    let box = Unmanaged<TapBox>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    let f = format.pointee
    box.rate = Float(f.mSampleRate)
    box.channels = Int(f.mChannelsPerFrame)
    box.interleaved = (f.mFormatFlags & kAudioFormatFlagIsNonInterleaved) == 0
    box.isFloat = f.mFormatID == kAudioFormatLinearPCM && (f.mFormatFlags & kAudioFormatFlagIsFloat) != 0 && f.mBitsPerChannel == 32
    box.probe.log("P", rate: f.mSampleRate, tag: box.tag)
}
private let probeUnprepare: MTAudioProcessingTapUnprepareCallback = { tap in
    let box = Unmanaged<TapBox>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    box.probe.log("U", rate: Double(box.rate), tag: box.tag)
}
private let probeProcess: MTAudioProcessingTapProcessCallback = { tap, frames, _, list, framesOut, flagsOut in
    let status = MTAudioProcessingTapGetSourceAudio(tap, frames, list, flagsOut, nil, framesOut)
    if status != noErr { framesOut.pointee = 0; return }
    let box = Unmanaged<TapBox>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    box.probe.consume(list, frames: Int(framesOut.pointee), box: box)
}

private func probeMix(track: AVAssetTrack, probe: TapProbe, tag: Int) -> AVAudioMix? {
    let box = TapBox(probe: probe, tag: Int32(tag))
    var callbacks = MTAudioProcessingTapCallbacks(
        version: kMTAudioProcessingTapCallbacksVersion_0,
        clientInfo: Unmanaged.passRetained(box).toOpaque(),
        init: probeInit, finalize: probeFinalize, prepare: probePrepare,
        unprepare: probeUnprepare, process: probeProcess)
    var tapRef: MTAudioProcessingTap?
    guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks,
                                     kMTAudioProcessingTapCreationFlag_PreEffects, &tapRef) == noErr,
          let tap = tapRef else { return nil }
    let parameters = AVMutableAudioMixInputParameters(track: track)
    parameters.audioTapProcessor = tap
    let mix = AVMutableAudioMix()
    mix.inputParameters = [parameters]
    return mix
}

// MARK: - the play-position sampler

private struct PosSample { var t: Double; var id: UInt; var ct: Double; var rate: Float }

// Reads the player every 5 ms from a background queue.
private final class Sampler: @unchecked Sendable {
    private let queue = DispatchQueue(label: "ampause.sampler", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var samples: [PosSample] = []
    private let lock = NSLock()
    private var latestCT = 0.0
    private let player: AVQueuePlayer

    init(player: AVQueuePlayer) { self.player = player }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(5), leeway: .microseconds(200))
        timer.setEventHandler { [weak self] in self?.tick() }
        self.timer = timer
        timer.resume()
    }
    private func tick() {
        let t = nowSec()
        guard let item = player.currentItem else { return }
        let ct = player.currentTime()
        guard player.currentItem === item, ct.isValid, !ct.isIndefinite else { return }
        let sample = PosSample(t: t, id: UInt(bitPattern: ObjectIdentifier(item).hashValue), ct: ct.seconds, rate: player.rate)
        lock.lock(); samples.append(sample); latestCT = ct.seconds; lock.unlock()
    }
    func stop() -> [PosSample] {
        timer?.cancel(); timer = nil
        queue.sync {}
        lock.lock(); defer { lock.unlock() }
        return samples
    }
    var latest: Double { lock.lock(); defer { lock.unlock() }; return latestCT }
}

// Status changes and stalls, with host times.
private final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var status: [(t: Double, text: String)] = []
    private(set) var stalls: [Double] = []
    func addStatus(_ text: String) { lock.lock(); status.append((nowSec(), text)); lock.unlock() }
    func addStall() { lock.lock(); stalls.append(nowSec()); lock.unlock() }
    func copy() -> (status: [(t: Double, text: String)], stalls: [Double]) {
        lock.lock(); defer { lock.unlock() }; return (status, stalls)
    }
}

// MARK: - tone files

private enum Tone {
    // Which format the "song" files really used (said once in the log).
    nonisolated(unsafe) static var songFormat = "unknown"

    static func sample(_ time: Double) -> Float { Float(0.5 * sin(2 * Double.pi * 440 * time)) }

    // A stereo song file: 44.1 kHz, 24-bit FLAC if this machine can write it, else ALAC, else WAV.
    static func writeSong(to folder: URL, name: String, seconds: Double, offset: Double) throws -> URL {
        let rate = 44100.0
        let attempts: [(ext: String, label: String, settings: [String: Any])] = [
            ("flac", "FLAC 44.1k 24-bit", [AVFormatIDKey: kAudioFormatFLAC, AVSampleRateKey: rate,
                                           AVNumberOfChannelsKey: 2, AVEncoderBitDepthHintKey: 24]),
            ("m4a", "ALAC 44.1k 24-bit", [AVFormatIDKey: kAudioFormatAppleLossless, AVSampleRateKey: rate,
                                          AVNumberOfChannelsKey: 2, AVEncoderBitDepthHintKey: 24]),
            ("wav", "WAV 44.1k 24-bit int", [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate,
                                             AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 24,
                                             AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false])
        ]
        var lastError: Error?
        for attempt in attempts {
            let url = folder.appendingPathComponent("\(name).\(attempt.ext)")
            do {
                try write(url: url, settings: attempt.settings, rate: rate, seconds: seconds, offset: offset)
                // Make sure it can be read back as a playable audio file.
                let check = try AVAudioFile(forReading: url)
                guard check.length > 0 else { continue }
                songFormat = attempt.label
                return url
            } catch {
                lastError = error
                try? FileManager.default.removeItem(at: url)
            }
        }
        throw lastError ?? CocoaError(.fileWriteUnknown)
    }

    private static func write(url: URL, settings: [String: Any], rate: Double, seconds: Double, offset: Double) throws {
        let file = try AVAudioFile(forWriting: url, settings: settings,
                                   commonFormat: .pcmFormatFloat32, interleaved: false)
        let chunk = 4410
        let total = Int(seconds * rate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(chunk)) else {
            throw CocoaError(.fileWriteUnknown)
        }
        var n = 0
        while n < total {
            let count = min(chunk, total - n)
            buffer.frameLength = AVAudioFrameCount(count)
            for i in 0..<count {
                let v = sample(offset + Double(n + i) / rate)
                buffer.floatChannelData![0][i] = v
                buffer.floatChannelData![1][i] = v
            }
            try file.write(from: buffer)
            n += count
        }
    }

    // A blend file like the app's: stereo 32-bit float WAV, made with the app's own BlendWAV.
    static func writeBlend(to folder: URL, name: String, rate: Int, seconds: Double, offset: Double) throws -> URL {
        let frames = Int(seconds * Double(rate))
        var floats = [Float]()
        floats.reserveCapacity(frames * 2)
        for n in 0..<frames {
            let v = sample(offset + Double(n) / Double(rate))
            floats.append(v); floats.append(v)
        }
        let pcm = floats.withUnsafeBufferPointer { Data(buffer: $0) }
        let wav = BlendWAV.make(pcm: pcm, rate: rate, fromFrame: 0, toFrame: frames)
        let url = folder.appendingPathComponent("\(name).wav")
        try wav.write(to: url)
        return url
    }
}

// MARK: - one run

private struct Kit {
    var songA: URL            // the playing song
    var songB: URL            // the incoming song (also the "preloaded" plain next song)
    var blend: URL
    var splice: BlendSplice
    var blendSeconds: Double
    var stopAt: Double        // where the playing song stops (its own time)
    var lenA: Double
}

private struct Window { var name: String; var lo: Double; var hi: Double; var wholeRun = false }

// Everything measured in one run (one repeat of one scenario).
private struct RunData {
    var samples: [PosSample]
    var offsets: [UInt: Double]
    var recs: [TapProbe.Rec]
    var tapEvents: [TapProbe.Ev]
    var status: [(t: Double, text: String)]
    var stalls: [Double]
    var t0: Double
    var actionT: Double?
    var nonFloat: Int
}

@MainActor
private final class Run {
    let player = AVQueuePlayer()
    let probe = TapProbe()
    let log = EventLog()
    let useRealTap: Bool
    lazy var sampler = Sampler(player: player)
    var offsets: [UInt: Double] = [:]
    var keep: [AVPlayerItem] = []
    var actionT: Double?
    var t0 = 0.0
    private var observers: [NSObjectProtocol] = []
    private var statusObserver: NSKeyValueObservation?
    private var tagCounter = 0

    init(realTap: Bool) { useRealTap = realTap }

    // Like the app: audio session first, then an item whose audio mix (tap) is attached BEFORE it is queued.
    func prepared(_ asset: AVAsset, offset: Double, continues: Bool = false) async -> AVPlayerItem {
        let item = AVPlayerItem(asset: asset)
        tagCounter += 1
        let tag = tagCounter
        if let track = try? await asset.loadTracks(withMediaType: .audio).first {
            item.audioMix = useRealTap ? EQTap.makeMix(for: track, token: tag, continuesPreviousAudio: continues)
                                       : probeMix(track: track, probe: probe, tag: tag)
        }
        register(item, offset: offset)
        return item
    }
    func register(_ item: AVPlayerItem, offset: Double) {
        offsets[UInt(bitPattern: ObjectIdentifier(item).hashValue)] = offset
        keep.append(item)
    }

    func begin(items: [AVPlayerItem]) {
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        for item in items { player.insert(item, after: nil) }
        let log = self.log
        statusObserver = player.observe(\.timeControlStatus, options: [.new]) { p, _ in
            let s: String
            switch p.timeControlStatus {
            case .paused: s = "paused"
            case .playing: s = "playing"
            default: s = "waiting"
            }
            log.addStatus(s)
        }
        observers.append(NotificationCenter.default.addObserver(forName: .AVPlayerItemPlaybackStalled, object: nil, queue: nil) { _ in
            log.addStall()
        })
        probe.recording = true
        sampler.start()
        t0 = nowSec()
        player.play()
    }

    // Waits until the play position of the current item reaches `seconds` (item time). False on time-out.
    func waitItemTime(_ seconds: Double, item: AVPlayerItem? = nil, timeout: Double = 20) async -> Bool {
        let deadline = nowSec() + timeout
        while nowSec() < deadline {
            if player.currentItem != nil, (item == nil || player.currentItem === item), player.currentTime().seconds >= seconds { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return false
    }

    func finish() -> RunData {
        player.pause()
        probe.recording = false
        let samples = sampler.stop()
        for o in observers { NotificationCenter.default.removeObserver(o) }
        statusObserver = nil
        let copy = log.copy()
        let data = RunData(samples: samples, offsets: offsets, recs: probe.allRecs(), tapEvents: probe.allEvents(),
                           status: copy.status, stalls: copy.stalls, t0: t0, actionT: actionT, nonFloat: probe.nonFloat)
        player.removeAllItems()
        return data
    }
}

// MARK: - the numbers

private func median(_ v: [Double]) -> Double {
    let s = v.filter { !$0.isNaN }.sorted()
    return s.isEmpty ? .nan : s[s.count / 2]
}

nonisolated(unsafe) private var lastTrace = ""

// A compact picture of one run: every 200 ms, "playTime:lagMs" (lag = host clock minus play position, relative
// to the first sample; a pause makes it step up), then the status changes, stalls and tap prepare/unprepare
// with their times in ms since play() was called.
private func makeTrace(_ d: RunData, pts: [(t: Double, g: Double)]) -> String {
    guard let first = pts.first else { return "no samples" }
    let base = first.t - first.g
    var parts: [String] = []
    var next = first.t
    for p in pts where p.t >= next {
        parts.append(String(format: "%.2f:%d", p.g, Int(((p.t - p.g) - base) * 1000)))
        next = p.t + 0.2
    }
    func ms(_ t: Double) -> Int { Int((t - d.t0) * 1000) }
    let st = d.status.map { "\($0.text)@\(ms($0.t))" }.joined(separator: ",")
    let tp = d.tapEvents.map { "\($0.kind)\(Int($0.rate))t\($0.tag)@\(ms($0.t))" }.joined(separator: ",")
    let sl = d.stalls.map { "@\(ms($0))" }.joined(separator: ",")
    let act = d.actionT.map { "act@\(ms($0))" } ?? "act@-"
    return "lag[g:ms] " + parts.joined(separator: " ") + " | status " + st + " | tap " + tp + " | stalled " + sl + " | " + act
}

private func analyze(_ d: RunData, windows: [Window]) -> [String: [String: Double]] {
    // (host time, play time G) points.
    let pts: [(t: Double, g: Double)] = d.samples.compactMap { s in d.offsets[s.id].map { (s.t, $0 + s.ct) } }
    func hostAt(_ g: Double) -> Double? { pts.first(where: { $0.g >= g })?.t }
    var out: [String: [String: Double]] = [:]
    lastTrace = makeTrace(d, pts: pts)
    for w in windows {
        var m: [String: Double] = [:]
        let tLo = w.wholeRun ? d.t0 : hostAt(w.lo)
        let tHi = w.wholeRun ? Double.infinity : (hostAt(w.hi) ?? pts.last?.t)
        guard let lo = tLo, let hi = tHi else { out[w.name] = ["valid": 0]; continue }
        m["valid"] = 1
        // Sampler: pairs inside the window.
        let inside = pts.filter { $0.t >= lo && $0.t <= hi }
        var stall = 0.0, ahead = 0.0
        if inside.count > 1 {
            for i in 1..<inside.count {
                let dh = inside[i].t - inside[i - 1].t
                let dg = inside[i].g - inside[i - 1].g
                stall = max(stall, dh - dg)
                ahead = max(ahead, dg - dh)
            }
        }
        // Lag = host - play position. A pause lifts it for good. Median of 5 to ignore one-off jitter.
        let lag = inside.map { $0.t - $0.g }
        var smooth: [Double] = []
        if lag.count >= 5 {
            for i in 2..<(lag.count - 2) { smooth.append(median(Array(lag[(i - 2)...(i + 2)]))) }
        }
        var pause = 0.0
        if var floorV = smooth.first {
            for v in smooth { floorV = min(floorV, v); pause = max(pause, v - floorV) }
        }
        m["pause"] = pause * 1000
        m["stall"] = stall * 1000
        m["ahead"] = ahead * 1000
        m["stat"] = Double(d.status.filter { $0.t >= lo && $0.t <= hi }.count)
        m["stalls"] = Double(d.stalls.filter { $0 >= lo && $0 <= hi }.count)
        let ev = d.tapEvents.filter { $0.t >= lo && $0.t <= hi }
        m["prep"] = Double(ev.filter { $0.kind == "P" }.count)
        m["unp"] = Double(ev.filter { $0.kind == "U" }.count)
        // Tap: callbacks whose delivered audio time is inside the window (play time G).
        let picked = d.recs.enumerated().filter { w.wholeRun ? $0.element.ta >= 0 : ($0.element.ta >= w.lo && $0.element.ta <= w.hi) }
        var gap = 0.0, step: Float = 0, jumps = 0, sil = 0.0
        for n in picked.indices {
            let r = picked[n].element
            step = max(step, r.maxStep)
            jumps += Int(r.jumps)
            if r.rate > 0 { sil = max(sil, Double(r.silent) / Double(r.rate)) }
            if n > 0, picked[n - 1].offset + 1 == picked[n].offset, picked[n - 1].element.rate > 0 {
                let prev = picked[n - 1].element
                let excess = (r.t - prev.t) - Double(prev.frames) / Double(prev.rate)
                gap = max(gap, excess)
            }
        }
        m["cbs"] = Double(picked.count)
        m["gap"] = gap * 1000
        m["step"] = Double(step) * 1000
        m["jumps"] = Double(jumps)
        m["sil"] = sil * 1000
        out[w.name] = m
    }
    return out
}

// MARK: - the tests

@MainActor
final class AutoMixPauseProbeTests: XCTestCase {
    private let repeats = 6
    private let outPath = "/tmp/ampauses.txt"
    private var folder: URL!
    private var kits: [Int: Kit] = [:]
    // Results per scenario: repeats of (window -> metrics).
    private var results: [String: [[String: [String: Double]]]] = [:]
    private var order: [String] = []
    private var ranOK = true

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("ampause-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(atPath: outPath)
    }
    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: output

    private func say(_ line: String) {
        let text = "AMPAUSE " + line
        print(text)
        if let handle = FileHandle(forWritingAtPath: outPath) {
            handle.seekToEndOfFile(); handle.write(Data((text + "\n").utf8)); try? handle.close()
        } else {
            try? Data((text + "\n").utf8).write(to: URL(fileURLWithPath: outPath))
        }
    }

    private func fmt(_ v: Double) -> String { v.isNaN ? "-" : String(format: "%.1f", v) }

    private func record(_ name: String, _ run: Int, _ r: [String: [String: Double]]) {
        let trace = lastTrace
        if results[name] == nil { results[name] = []; order.append(name) }
        say("TRACE \(name) rep=\(run) \(trace)")
        results[name]!.append(r)
        for (win, m) in r.sorted(by: { $0.key < $1.key }) {
            let keys = m.keys.filter { $0 != "valid" }.sorted()
            let body = m["valid"] == 1 ? keys.map { "\($0)=\(fmt(m[$0] ?? .nan))" }.joined(separator: " ") : "window not reached"
            say("RAW \(name) rep=\(run) win=\(win) \(body)")
        }
    }

    private func summarize(_ name: String) {
        guard let reps = results[name], !reps.isEmpty else { return }
        let wins = Set(reps.flatMap { $0.keys }).sorted()
        for win in wins {
            let rows = reps.compactMap { $0[win] }.filter { $0["valid"] == 1 }
            let keys = Set(rows.flatMap { $0.keys }).filter { $0 != "valid" }.sorted()
            var parts: [String] = []
            for k in keys {
                let v = rows.compactMap { $0[k] }.filter { !$0.isNaN }.sorted()
                if v.isEmpty { parts.append("\(k)=-"); continue }
                parts.append("\(k)=\(fmt(v[0]))/\(fmt(v[v.count / 2]))/\(fmt(v[v.count - 1]))")
            }
            say("SUM \(name) win=\(win) n=\(rows.count)/\(reps.count) (min/med/max) " + parts.joined(separator: " "))
        }
    }

    // MARK: files

    private func kit(blendRate: Int) throws -> Kit {
        if let k = kits[blendRate] { return k }
        let stopAt = 6.0, blendSeconds = 4.0, incomingFrom = 5.0, lenA = 14.0
        let offsetB = stopAt + blendSeconds - incomingFrom
        let a = try Tone.writeSong(to: folder, name: "a\(blendRate)", seconds: lenA, offset: 0)
        let b = try Tone.writeSong(to: folder, name: "b\(blendRate)", seconds: 20, offset: offsetB)
        let blend = try Tone.writeBlend(to: folder, name: "blend\(blendRate)", rate: blendRate, seconds: blendSeconds, offset: stopAt)
        let splice = BlendSplice(outgoingEnd: stopAt, fromFrame: 0, toFrame: Int(blendSeconds * Double(blendRate)),
                                 incomingFrom: incomingFrom, rate: blendRate)
        let k = Kit(songA: a, songB: b, blend: blend, splice: splice, blendSeconds: blendSeconds, stopAt: stopAt, lenA: lenA)
        kits[blendRate] = k
        return k
    }

    // MARK: scenarios

    // A: one song, nothing changed. B0: build the blend item and its tap while the song plays, but never queue it.
    // B1: only insert the blend item and remove the preloaded one. B2: only set forwardPlaybackEndTime.
    // B3: the full applyBlend order. All of B start with [song, preloaded plain song] in the player.
    private func runB(_ mode: String, kit k: Kit, real: Bool) async -> [String: [String: Double]] {
        let run = Run(realTap: real)
        let songA = await run.prepared(AVURLAsset(url: k.songA), offset: 0)
        var items = [songA]
        var preloaded: AVPlayerItem?
        if mode != "A" {
            preloaded = await run.prepared(AVURLAsset(url: k.songB), offset: k.stopAt + k.blendSeconds - k.splice.incomingFrom + 0)
            items.append(preloaded!)
        }
        // B1 and B2 build their item before playing so only the queue edit is measured.
        var preBuilt: AVPlayerItem?
        if mode == "B1" {
            let composition = try? await BlendComposition.make(blend: k.blend, incoming: k.songB, splice: k.splice)
            if let composition = composition {
                preBuilt = await run.prepared(composition, offset: k.stopAt, continues: true)
            }
        }
        run.begin(items: items)
        var windows = [Window(name: "all", lo: 1.0, hi: 99, wholeRun: false), Window(name: "run", lo: 0, hi: 0, wholeRun: true)]
        var endAt = 7.0
        var blendRef: AVPlayerItem?
        do {
            _ = await run.waitItemTime(2.0, item: songA)
            run.actionT = nowSec()
            switch mode {
            case "B0", "B3":
                // Build the way applyBlend does it, while the song plays.
                let composition = try? await BlendComposition.make(blend: k.blend, incoming: k.songB, splice: k.splice)
                let playable = try? await composition?.load(.isPlayable)
                if let composition = composition, playable == true {
                    let blendItem = await run.prepared(composition, offset: k.stopAt, continues: true)
                    blendRef = blendItem
                    if mode == "B3" {
                        let stopAtItem = k.splice.outgoingEnd - 0
                        let plainExtras = Array(run.player.items().dropFirst())
                        run.player.insert(blendItem, after: songA)
                        for extra in plainExtras { run.player.remove(extra) }
                        songA.forwardPlaybackEndTime = CMTime(seconds: stopAtItem, preferredTimescale: SmoothTransition.exactTimescale)
                    }
                }
            case "B1":
                if let blendItem = preBuilt {
                    let plainExtras = Array(run.player.items().dropFirst())
                    run.player.insert(blendItem, after: songA)
                    for extra in plainExtras { run.player.remove(extra) }
                }
            case "B2":
                songA.forwardPlaybackEndTime = CMTime(seconds: k.stopAt, preferredTimescale: SmoothTransition.exactTimescale)
            default: break
            }
            if mode == "B3" { endAt = k.blendSeconds + 2.5 }
        }
        _ = await run.waitItemTime(endAt, item: mode == "B3" ? blendRef : songA, timeout: 30)
        let data = run.finish()
        do {
            let gAct = data.actionT.flatMap { t in
                data.samples.last(where: { $0.t <= t }).flatMap { s in data.offsets[s.id].map { $0 + s.ct } }
            } ?? 2.0
            windows.append(Window(name: "apply", lo: gAct - 0.3, hi: gAct + 1.5))
            if mode != "B3" { windows.append(Window(name: "late", lo: 5.25, hi: 6.75)) }
            if mode == "B3" {
                windows.append(Window(name: "switch", lo: k.stopAt - 0.75, hi: k.stopAt + 0.75))
                windows.append(Window(name: "join", lo: k.stopAt + k.blendSeconds - 0.75, hi: k.stopAt + k.blendSeconds + 0.75))
            }
        }
        // For B3 the "all" window must cover the whole run, for the others it is the song only.
        for i in windows.indices where windows[i].name == "all" { windows[i].hi = 99 }
        return analyze(data, windows: windows)
    }

    // C: song to blend item (no edits while playing). D: the join inside the blend item. E: two plain songs.
    private func runC(_ k: Kit, real: Bool = false) async -> [String: [String: Double]] {
        let run = Run(realTap: real)
        let songA = await run.prepared(AVURLAsset(url: k.songA), offset: 0)
        guard let composition = try? await BlendComposition.make(blend: k.blend, incoming: k.songB, splice: k.splice) else { return ["all": ["valid": 0]] }
        let blendItem = await run.prepared(composition, offset: k.stopAt, continues: true)
        songA.forwardPlaybackEndTime = CMTime(seconds: k.stopAt, preferredTimescale: SmoothTransition.exactTimescale)
        run.begin(items: [songA, blendItem])
        _ = await run.waitItemTime(2.4, item: blendItem, timeout: 30)
        let data = run.finish()
        return analyze(data, windows: [Window(name: "all", lo: 1.0, hi: 99),
                                       Window(name: "switch", lo: k.stopAt - 0.75, hi: k.stopAt + 0.75)])
    }

    private func runD(_ k: Kit) async -> [String: [String: Double]] {
        let run = Run(realTap: false)
        guard let composition = try? await BlendComposition.make(blend: k.blend, incoming: k.songB, splice: k.splice) else { return ["all": ["valid": 0]] }
        let item = await run.prepared(composition, offset: 0, continues: true)
        run.begin(items: [item])
        _ = await run.waitItemTime(k.blendSeconds + 3.0, item: item, timeout: 30)
        let data = run.finish()
        return analyze(data, windows: [Window(name: "all", lo: 1.0, hi: 99),
                                       Window(name: "join", lo: k.blendSeconds - 0.75, hi: k.blendSeconds + 0.75)])
    }

    private func runE() async -> [String: [String: Double]] {
        let run = Run(realTap: false)
        do {
            let a = try Tone.writeSong(to: folder, name: "e-a", seconds: 6, offset: 0)
            let b = try Tone.writeSong(to: folder, name: "e-b", seconds: 10, offset: 6)
            let itemA = await run.prepared(AVURLAsset(url: a), offset: 0)
            let itemB = await run.prepared(AVURLAsset(url: b), offset: 6)
            run.begin(items: [itemA, itemB])
            _ = await run.waitItemTime(2.4, item: itemB, timeout: 30)
            let data = run.finish()
            return analyze(data, windows: [Window(name: "all", lo: 1.0, hi: 99),
                                           Window(name: "switch", lo: 5.25, hi: 6.75)])
        } catch {
            return ["all": ["valid": 0]]
        }
    }

    // MARK: the one test

    func testAutoMixPauseProbe() async throws {
        let k48 = try kit(blendRate: 48000)
        let k44 = try kit(blendRate: 44100)
        say("INFO song format = \(Tone.songFormat); blends = float WAV via BlendWAV at 48000 and 44100; repeats = \(repeats)")
        say("INFO device = \(UIDevice.current.systemName) \(UIDevice.current.systemVersion) model=\(UIDevice.current.model)")

        for rep in 1...repeats {
            // Order is mixed per repeat so slow drift on the machine does not line up with one scenario.
            record("A-control", rep, await runB("A", kit: k48, real: false))
            record("A-control-realtap", rep, await runB("A", kit: k48, real: true))
            record("B0-build-only", rep, await runB("B0", kit: k48, real: false))
            record("B1-insert-remove", rep, await runB("B1", kit: k48, real: false))
            record("B2-endtime-only", rep, await runB("B2", kit: k48, real: false))
            record("B3-full-applyBlend-48k", rep, await runB("B3", kit: k48, real: false))
            record("B3-full-applyBlend-44k", rep, await runB("B3", kit: k44, real: false))
            record("B3-full-applyBlend-48k-realtap", rep, await runB("B3", kit: k48, real: true))
            record("C-song-to-blend-48k", rep, await runC(k48))
            record("C-song-to-blend-44k", rep, await runC(k44))
            record("D-join-48k", rep, await runD(k48))
            record("D-join-44k", rep, await runD(k44))
            record("E-plain-gapless", rep, await runE())
        }
        say("INFO ---- summaries ----")
        for name in order { summarize(name) }

        // The only assertion: playback ran (the run clock moved at all in the control).
        let controlRan = (results["A-control"] ?? []).contains { $0["all"]?["valid"] == 1 }
        if !controlRan { say("INFO NO USABLE AUDIO CLOCK: the control never reached play time 1 s; numbers are meaningless") }
        XCTAssertTrue(controlRan, "playback never ran in the control scenario")
    }
}

// MARK: - second-player probe (F), and two one-player alternatives (F2, F3)
//
// F : player A plays the song and is never edited (no end time, no queue changes). Player B is a separate
//     AVQueuePlayer that gets the blend item early, is prerolled, and is started with setRate(atHostTime:) at the
//     host time when A reaches the stop point. A is then faded out and paused, B keeps going. Later the
//     hand-over is repeated the other way (B to a new item on A). "tap" fade = a gain ramp inside A's tap by play
//     time; "vol" fade = AVPlayer.volume steps. Both songs and blends use the same 440 Hz tone: each player has its
//     own tap and its own probe, so the two are told apart by probe, not by pitch.
// F2: one player; forwardPlaybackEndTime is set to a placeholder BEFORE play, then changed once mid-play.
// F3: one player; no end time; a boundary observer at the stop point calls advanceToNextItem().

private final class OnceBox: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func take() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
}

private func itemID(_ item: AVPlayerItem) -> UInt { UInt(bitPattern: ObjectIdentifier(item).hashValue) }

// Host time (seconds, same clock as nowSec) at which `item` will be at `itemTime`. Uses the item's timebase,
// and falls back to "now + remaining" if that is missing or looks wrong. `diff` = timebase answer minus fallback, ms.
@MainActor
private func hostTimeAt(_ itemTime: Double, item: AVPlayerItem, player: AVPlayer) -> (h: Double, diff: Double) {
    let fallback = nowSec() + (itemTime - player.currentTime().seconds)
    if let tb = item.timebase {
        let t = CMSyncConvertTime(CMTime(seconds: itemTime, preferredTimescale: 600), from: tb, to: CMClockGetHostTimeClock())
        if t.isValid, !t.isIndefinite, abs(t.seconds - fallback) < 0.5 { return (t.seconds, (t.seconds - fallback) * 1000) }
        return (fallback, t.isValid ? (t.seconds - fallback) * 1000 : .nan)
    }
    return (fallback, .nan)
}

// Host time of the tap's view of play time `x` (the callback that carries it).
private func tapTime(_ recs: [TapProbe.Rec], ta x: Double) -> Double? {
    guard let r = recs.last(where: { $0.ta >= 0 && $0.ta <= x }) else { return nil }
    return r.t + (x - r.ta)
}

private func waitUntil(timeout: Double, _ cond: () -> Bool) async -> Bool {
    let end = nowSec() + timeout
    while nowSec() < end {
        if cond() { return true }
        try? await Task.sleep(nanoseconds: 4_000_000)
    }
    return cond()
}

@MainActor
private func prerollWithTimeout(_ p: AVPlayer, seconds: Double) async -> Bool {
    await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
        let once = OnceBox()
        p.preroll(atRate: 1.0) { ok in if once.take() { cont.resume(returning: ok) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { if once.take() { cont.resume(returning: false) } }
    }
}

private func duoItem(_ asset: AVAsset, probe: TapProbe, tag: Int) async -> AVPlayerItem {
    let item = AVPlayerItem(asset: asset)
    if let track = try? await asset.loadTracks(withMediaType: .audio).first {
        item.audioMix = probeMix(track: track, probe: probe, tag: tag)
    }
    return item
}

private func shiftedRecs(_ r: [TapProbe.Rec], by s: Double) -> [TapProbe.Rec] {
    r.map { var x = $0; if x.ta >= 0 { x.ta += s }; return x }
}

private func ms(_ v: Double?) -> Double { v.map { $0 * 1000 } ?? .nan }

extension AutoMixPauseProbeTests {
    // Builds a blend item on `player` (empty queue), waits for it, prerolls it. Returns the item.
    private func loadAndPreroll(_ k: Kit, player: AVQueuePlayer, probe: TapProbe, tag: Int) async -> AVPlayerItem? {
        guard let composition = try? await BlendComposition.make(blend: k.blend, incoming: k.songB, splice: k.splice) else { return nil }
        let item = await duoItem(composition, probe: probe, tag: tag)
        player.automaticallyWaitsToMinimizeStalling = false
        player.insert(item, after: nil)
        guard await waitUntil(timeout: 10, { item.status == .readyToPlay }) else { return nil }
        _ = await prerollWithTimeout(player, seconds: 10)
        return item
    }

    private func fadeVolume(_ p: AVPlayer) async {
        for i in 1...6 {
            p.volume = Float(1 - Double(i) / 6)
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    fileprivate func runF(_ k: Kit, fade: String) async -> [String: [String: Double]] {
        let stop = k.stopAt, s2 = 8.0, off2 = stop + s2
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        let a = AVQueuePlayer(), b = AVQueuePlayer()
        let probeA = TapProbe(), probeB = TapProbe(), probeA2 = TapProbe()
        for p in [probeA, probeB, probeA2] { p.recording = true }
        if fade == "tap" { probeA.fadeAt = stop; probeB.fadeAt = s2 }
        let sA = Sampler(player: a), sB = Sampler(player: b)
        var offsets: [UInt: Double] = [:]

        let songA = await duoItem(AVURLAsset(url: k.songA), probe: probeA, tag: 1)
        offsets[itemID(songA)] = 0
        a.insert(songA, after: nil)
        sA.start(); sB.start()
        let t0 = nowSec()
        a.play()

        var h1 = Double.nan, h2 = Double.nan, diff1 = Double.nan, diff2 = Double.nan
        var trig1 = Double.nan, trig2 = Double.nan
        var itemB: AVPlayerItem?, itemA2: AVPlayerItem?
        var idA2: UInt = 0

        // 1. A plays; at 1 s of A, B is created, gets its item, prerolls.
        _ = await waitUntil(timeout: 20, { a.currentTime().seconds >= 1.0 })
        itemB = await loadAndPreroll(k, player: b, probe: probeB, tag: 2)
        if let itemB = itemB {
            offsets[itemID(itemB)] = stop
            // 2. One second before the stop point, work out the host time and schedule B.
            _ = await waitUntil(timeout: 20, { a.currentTime().seconds >= stop - 1.0 })
            let r = hostTimeAt(stop, item: songA, player: a)
            h1 = r.h; diff1 = r.diff
            b.setRate(1.0, time: .zero, atHostTime: CMTime(seconds: h1, preferredTimescale: 1_000_000_000))
            // 3. A reaches the stop point: fade it out and pause it.
            _ = await waitUntil(timeout: 20, { a.currentTime().seconds >= stop })
            trig1 = nowSec()
            if fade == "vol" {
                await fadeVolume(a)
            } else {
                _ = await waitUntil(timeout: 5, { a.currentTime().seconds >= stop + 0.06 })
            }
            a.pause()
            // 4. A's items go away once B has played a little.
            _ = await waitUntil(timeout: 10, { b.currentTime().seconds >= 0.7 })
            a.removeAllItems()
            a.volume = 1
            // 5. The way back: at 3 s of B build the next blend item on A.
            _ = await waitUntil(timeout: 10, { b.currentTime().seconds >= 3.0 })
            itemA2 = await loadAndPreroll(k, player: a, probe: probeA2, tag: 3)
            if let itemA2 = itemA2 {
                idA2 = itemID(itemA2)
                offsets[idA2] = off2
                _ = await waitUntil(timeout: 20, { b.currentTime().seconds >= s2 - 1.0 })
                let r2 = hostTimeAt(s2, item: itemB, player: b)
                h2 = r2.h; diff2 = r2.diff
                a.setRate(1.0, time: .zero, atHostTime: CMTime(seconds: h2, preferredTimescale: 1_000_000_000))
                _ = await waitUntil(timeout: 20, { b.currentTime().seconds >= s2 })
                trig2 = nowSec()
                if fade == "vol" {
                    await fadeVolume(b)
                } else {
                    _ = await waitUntil(timeout: 5, { b.currentTime().seconds >= s2 + 0.06 })
                }
                b.pause()
                _ = await waitUntil(timeout: 10, { a.currentTime().seconds >= 2.2 })
            }
        }
        a.pause(); b.pause()
        let samplesA = sA.stop(), samplesB = sB.stop()
        let recsA = probeA.allRecs(), recsB = probeB.allRecs(), recsA2 = probeA2.allRecs()
        let idB = itemB.map { itemID($0) } ?? 0
        a.removeAllItems(); b.removeAllItems()

        // Data per player, windows by play time G (A: G = song time, B: G = stop + blend time, A2: G = off2 + time).
        let dA = RunData(samples: samplesA, offsets: offsets, recs: recsA + shiftedRecs(recsA2, by: off2),
                         tapEvents: probeA.allEvents() + probeA2.allEvents(), status: [], stalls: [], t0: t0, actionT: nil, nonFloat: 0)
        var out = analyze(dA, windows: [Window(name: "A-pre", lo: 0.9, hi: stop - 0.05),
                                        Window(name: "A2-first2s", lo: off2 + 0.02, hi: off2 + 2.0)])
        let traceA = lastTrace
        let dB = RunData(samples: samplesB, offsets: offsets, recs: shiftedRecs(recsB, by: stop),
                         tapEvents: probeB.allEvents(), status: [], stalls: [], t0: t0, actionT: nil, nonFloat: 0)
        let outB = analyze(dB, windows: [Window(name: "B-first2s", lo: stop + 0.02, hi: stop + 2.0),
                                         Window(name: "B-pauseA", lo: stop + 0.02, hi: stop + 0.5),
                                         Window(name: "B-removeA", lo: stop + 0.6, hi: stop + 1.4),
                                         Window(name: "B-pre2", lo: stop + 2.0, hi: off2 - 0.1)])
        for (key, v) in outB { out[key] = v }
        lastTrace = "[A] " + traceA + " [B] " + lastTrace

        // Hand-over numbers. First time (host seconds) a sampler saw the play position at `ct`.
        func reached(_ samples: [PosSample], id: UInt, ct: Double) -> Double? {
            samples.first(where: { $0.id == id && $0.ct >= ct && $0.rate > 0 })?.t
        }
        // 1: A to B.
        var x1: [String: Double] = ["valid": h1.isNaN ? 0 : 1]
        let aStopT = reached(samplesA, id: itemID(songA), ct: stop)
        let aFadeEndT = reached(samplesA, id: itemID(songA), ct: stop + 0.03)
        let bStartT = reached(samplesB, id: idB, ct: 0.05).map { $0 - 0.05 }
        x1["errB"] = ms(bStartT.map { $0 - h1 })                      // B started this long after the planned time (ms)
        x1["errA"] = ms(aStopT.map { $0 - h1 })                       // A actually reached the stop point this long after the plan
        let aEnd: Double? = fade == "vol" ? (trig1.isNaN ? nil : trig1 + 0.03) : aFadeEndT
        x1["gapNone"] = ms(bStartT.flatMap { b in aEnd.map { b - $0 } }) // B start minus A fade end; negative = overlap
        x1["fadeLat"] = fade == "vol" ? ms(trig1 - h1) : .nan          // volume fade began this long after the plan
        x1["leadA"] = ms(tapTime(recsA, ta: stop).flatMap { t in aStopT.map { t - $0 } }) // A tap ahead of A's output position
        x1["leadB"] = ms(recsB.first(where: { $0.ta >= 0 }).flatMap { r in bStartT.map { r.t - $0 } }) // B tap's first data vs B start
        x1["convDiff"] = diff1
        out["xfer1"] = x1
        // 2: B to A2.
        var x2: [String: Double] = ["valid": h2.isNaN ? 0 : 1]
        let bStopT = reached(samplesB, id: idB, ct: s2)
        let bFadeEndT = reached(samplesB, id: idB, ct: s2 + 0.03)
        let a2StartT = reached(samplesA, id: idA2, ct: 0.05).map { $0 - 0.05 }
        x2["errB"] = ms(a2StartT.map { $0 - h2 })
        x2["errA"] = ms(bStopT.map { $0 - h2 })
        let bEnd: Double? = fade == "vol" ? (trig2.isNaN ? nil : trig2 + 0.03) : bFadeEndT
        x2["gapNone"] = ms(a2StartT.flatMap { a in bEnd.map { a - $0 } })
        x2["fadeLat"] = fade == "vol" ? ms(trig2 - h2) : .nan
        x2["convDiff"] = diff2
        out["xfer2"] = x2
        return out
    }

    // F2: end time set to a placeholder before play, then changed once mid-play.
    fileprivate func runF2(_ k: Kit) async -> [String: [String: Double]] {
        let run = Run(realTap: false)
        let songA = await run.prepared(AVURLAsset(url: k.songA), offset: 0)
        guard let composition = try? await BlendComposition.make(blend: k.blend, incoming: k.songB, splice: k.splice) else { return ["all": ["valid": 0]] }
        let blendItem = await run.prepared(composition, offset: k.stopAt, continues: true)
        songA.forwardPlaybackEndTime = CMTime(seconds: k.stopAt + 1.5, preferredTimescale: SmoothTransition.exactTimescale)
        run.begin(items: [songA, blendItem])
        _ = await run.waitItemTime(2.0, item: songA)
        run.actionT = nowSec()
        songA.forwardPlaybackEndTime = CMTime(seconds: k.stopAt, preferredTimescale: SmoothTransition.exactTimescale)
        _ = await run.waitItemTime(2.4, item: blendItem, timeout: 30)
        let data = run.finish()
        let gAct = data.actionT.flatMap { t in
            data.samples.last(where: { $0.t <= t }).flatMap { s in data.offsets[s.id].map { $0 + s.ct } }
        } ?? 2.0
        return analyze(data, windows: [Window(name: "all", lo: 1.0, hi: 99),
                                       Window(name: "apply", lo: gAct - 0.3, hi: gAct + 1.5),
                                       Window(name: "switch", lo: k.stopAt - 0.75, hi: k.stopAt + 0.75)])
    }

    // F3: no end time; a boundary observer at the stop point calls advanceToNextItem().
    fileprivate func runF3(_ k: Kit) async -> [String: [String: Double]] {
        let run = Run(realTap: false)
        let songA = await run.prepared(AVURLAsset(url: k.songA), offset: 0)
        guard let composition = try? await BlendComposition.make(blend: k.blend, incoming: k.songB, splice: k.splice) else { return ["all": ["valid": 0]] }
        let blendItem = await run.prepared(composition, offset: k.stopAt, continues: true)
        let player = run.player
        let token = player.addBoundaryTimeObserver(forTimes: [NSValue(time: CMTime(seconds: k.stopAt, preferredTimescale: 600))],
                                                   queue: .main) { player.advanceToNextItem() }
        run.begin(items: [songA, blendItem])
        _ = await run.waitItemTime(2.4, item: blendItem, timeout: 30)
        let data = run.finish()
        player.removeTimeObserver(token)
        return analyze(data, windows: [Window(name: "all", lo: 1.0, hi: 99),
                                       Window(name: "mid", lo: 1.0, hi: k.stopAt - 1.0),
                                       Window(name: "switch", lo: k.stopAt - 0.75, hi: k.stopAt + 0.75)])
    }

    func testSecondPlayerProbe() async throws {
        let k48 = try kit(blendRate: 48000)
        let k44 = try kit(blendRate: 44100)
        say("INFO second-player probe. song format = \(Tone.songFormat); repeats = \(repeats)")
        say("INFO device = \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
        for rep in 1...repeats {
            record("F-2ndplayer-tapfade-48k", rep, await runF(k48, fade: "tap"))
            record("F-2ndplayer-volfade-48k", rep, await runF(k48, fade: "vol"))
            record("F-2ndplayer-tapfade-44k", rep, await runF(k44, fade: "tap"))
            record("F-2ndplayer-volfade-44k", rep, await runF(k44, fade: "vol"))
            record("F2-endtime-before-then-change-48k", rep, await runF2(k48))
            record("F2-endtime-before-then-change-44k", rep, await runF2(k44))
            record("F3-boundary-advance-48k", rep, await runF3(k48))
            record("F3-boundary-advance-44k", rep, await runF3(k44))
        }
        say("INFO ---- summaries ----")
        for name in order { summarize(name) }
        let ran = (results["F-2ndplayer-tapfade-48k"] ?? []).contains { $0["A-pre"]?["valid"] == 1 }
        if !ran { say("INFO second player run never reached its first window") }
        XCTAssertTrue(ran, "second-player scenario did not run")
    }
}


// MARK: - join probe: D again with a full dump, and G (one flat file)

nonisolated(unsafe) private var lastAnom = ""

// What the tap saw around the join: every event with its audio time and host time, and every callback with its
// audio time (ta), host time, size, biggest step, jumps, silent frames, tone phase (psi) and strength (amp).
private func anomalyDump(_ d: RunData, lo: Double, hi: Double, joinHost: Double?) -> String {
    func rel(_ t: Double) -> Int { Int((t - d.t0) * 1000) }
    var s = "join@host=" + (joinHost.map { "\(rel($0))ms" } ?? "-")
    s += " | events(kind rate tag @audio-time @host-ms): "
    s += d.tapEvents.map { "\($0.kind)\(Int($0.rate))t\($0.tag)@ta\(String(format: "%.3f", $0.ta))@\(rel($0.t))" }.joined(separator: " ")
    s += " | callbacks total=\(d.recs.count); in-window or flagged (ta/host-ms/frames/step/jumps/silentFrames/psi/amp): "
    var parts: [String] = []
    for r in d.recs {
        let flagged = r.jumps > 0 || Double(r.silent) / Double(max(r.rate, 1)) > 0.05
        if (r.ta >= lo && r.ta <= hi) || flagged {
            parts.append((flagged ? "!" : "") + String(format: "%.3f/%d/%d/%d/%d/%d/%d/%.2f", r.ta, rel(r.t), r.frames,
                                Int(r.maxStep * 1000), r.jumps, r.silent, Int(r.psi), r.amp))
        }
    }
    return s + parts.joined(separator: " ")
}

// Writes the blend plus the rest of the incoming song (from `incomingFrom`) into one float WAV at one sample rate.
private enum FlatFile {
    static func make(blend: URL, incoming: URL, incomingFrom: Double, blendSeconds: Double, rate: Int, to out: URL) throws {
        let outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(rate), channels: 2, interleaved: false)!
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Double(rate),
                                       AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 32,
                                       AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false]
        let file = try AVAudioFile(forWriting: out, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        // 1. the blend
        let blendFile = try AVAudioFile(forReading: blend)
        var left = min(blendFile.length, AVAudioFramePosition(blendSeconds * Double(rate)))
        let chunk: AVAudioFrameCount = 16384
        if let buf = AVAudioPCMBuffer(pcmFormat: blendFile.processingFormat, frameCapacity: chunk) {
            while left > 0 {
                try blendFile.read(into: buf, frameCount: AVAudioFrameCount(min(AVAudioFramePosition(chunk), left)))
                if buf.frameLength == 0 { break }
                try file.write(from: buf)
                left -= AVAudioFramePosition(buf.frameLength)
            }
        }
        // 2. the rest of the incoming song, resampled to the blend rate when it differs
        let song = try AVAudioFile(forReading: incoming)
        song.framePosition = AVAudioFramePosition(incomingFrom * song.processingFormat.sampleRate)
        let inFormat = song.processingFormat
        guard let inBuf = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: 8192) else { throw CocoaError(.fileWriteUnknown) }
        if inFormat.sampleRate == Double(rate) && inFormat.channelCount == 2 {
            while true {
                try song.read(into: inBuf, frameCount: 8192)
                if inBuf.frameLength == 0 { break }
                try file.write(from: inBuf)
            }
            return
        }
        guard let converter = AVAudioConverter(from: inFormat, to: outFormat),
              let outBuf = AVAudioPCMBuffer(pcmFormat: outFormat,
                                            frameCapacity: AVAudioFrameCount(8192 * Double(rate) / inFormat.sampleRate + 256)) else {
            throw CocoaError(.fileWriteUnknown)
        }
        var finished = false
        while !finished {
            var err: NSError?
            let status = converter.convert(to: outBuf, error: &err) { _, inStatus in
                inBuf.frameLength = 0
                do { try song.read(into: inBuf, frameCount: 8192) } catch { inStatus.pointee = .endOfStream; return nil }
                if inBuf.frameLength == 0 { inStatus.pointee = .endOfStream; return nil }
                inStatus.pointee = .haveData
                return inBuf
            }
            if outBuf.frameLength > 0 { try file.write(from: outBuf) }
            if let e = err { throw e }
            if status == .endOfStream || status == .error { finished = true }
        }
    }
}

extension AutoMixPauseProbeTests {
    private func joinWindows(_ k: Kit) -> [Window] {
        [Window(name: "all", lo: 1.0, hi: 99), Window(name: "join", lo: k.blendSeconds - 0.75, hi: k.blendSeconds + 0.75)]
    }

    private func finishJoin(_ run: Run, _ k: Kit) -> [String: [String: Double]] {
        let data = run.finish()
        let pts = data.samples
        let joinHost = pts.first(where: { $0.ct >= k.blendSeconds && $0.rate > 0 })?.t
        lastAnom = anomalyDump(data, lo: k.blendSeconds - 0.6, hi: k.blendSeconds + 0.6, joinHost: joinHost)
        return analyze(data, windows: joinWindows(k))
    }

    // D again: the two-segment composition, with the full dump.
    fileprivate func runD2(_ k: Kit) async -> [String: [String: Double]] {
        let run = Run(realTap: false)
        run.probe.phaseOn = true
        guard let composition = try? await BlendComposition.make(blend: k.blend, incoming: k.songB, splice: k.splice) else { return ["all": ["valid": 0]] }
        let item = await run.prepared(composition, offset: 0, continues: true)
        run.begin(items: [item])
        _ = await run.waitItemTime(k.blendSeconds + 3.0, item: item, timeout: 30)
        return finishJoin(run, k)
    }

    // G: the same content as one flat file at one sample rate, played as one plain item.
    fileprivate func runG(_ k: Kit) async -> [String: [String: Double]] {
        let url = folder.appendingPathComponent("flat-\(k.splice.rate)-\(UUID().uuidString).wav")
        let w0 = nowSec()
        do {
            try FlatFile.make(blend: k.blend, incoming: k.songB, incomingFrom: k.splice.incomingFrom,
                              blendSeconds: k.blendSeconds, rate: k.splice.rate, to: url)
        } catch {
            say("INFO flat file failed: \(error)")
            return ["all": ["valid": 0]]
        }
        say("FLATWRITE 20s song, rate \(k.splice.rate): \(Int((nowSec() - w0) * 1000)) ms")
        let run = Run(realTap: false)
        run.probe.phaseOn = true
        let item = await run.prepared(AVURLAsset(url: url), offset: 0, continues: true)
        run.begin(items: [item])
        _ = await run.waitItemTime(k.blendSeconds + 3.0, item: item, timeout: 30)
        return finishJoin(run, k)
    }

    func testJoinProbe() async throws {
        let k48 = try kit(blendRate: 48000)
        let k44 = try kit(blendRate: 44100)
        say("INFO join probe. song format = \(Tone.songFormat); repeats = \(repeats)")
        // How long does writing the flat file take for a 4-minute song? (CI Mac, not an iPhone.)
        if let long = try? Tone.writeSong(to: folder, name: "long", seconds: 240, offset: 5) {
            for rate in [48000, 44100] {
                for n in 1...3 {
                    let out = folder.appendingPathComponent("flat-long-\(rate)-\(n).wav")
                    let w0 = nowSec()
                    do {
                        try FlatFile.make(blend: (rate == 48000 ? k48 : k44).blend, incoming: long, incomingFrom: 5,
                                          blendSeconds: 4, rate: rate, to: out)
                        say("FLATWRITE 240s song, rate \(rate), try \(n): \(Int((nowSec() - w0) * 1000)) ms")
                    } catch { say("INFO flat 240s failed: \(error)") }
                    try? FileManager.default.removeItem(at: out)
                }
            }
            try? FileManager.default.removeItem(at: long)
        }
        for rep in 1...repeats {
            record("D2-join-composition-48k", rep, await runD2(k48)); say("ANOM D2-48k rep=\(rep) \(lastAnom)")
            record("D2-join-composition-44k", rep, await runD2(k44)); say("ANOM D2-44k rep=\(rep) \(lastAnom)")
            record("G-flat-file-48k", rep, await runG(k48)); say("ANOM G-48k rep=\(rep) \(lastAnom)")
            record("G-flat-file-44k", rep, await runG(k44)); say("ANOM G-44k rep=\(rep) \(lastAnom)")
        }
        say("INFO ---- summaries ----")
        for name in order { summarize(name) }
        let ran = (results["D2-join-composition-48k"] ?? []).contains { $0["all"]?["valid"] == 1 }
        XCTAssertTrue(ran, "join probe did not run")
    }
}
