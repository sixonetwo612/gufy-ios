import AVFoundation
import UIKit

// A rendered file to hand to the share sheet.
struct SharedTakeFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

// Tells the model when a listen-back reaches its end.
private final class ListenDelegate: NSObject, AVAudioPlayerDelegate {
    let onFinish: () -> Void
    init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { onFinish() }
}

// Batch 9e (Sing and record): mic recording over the playing song, the takes list, listen back and
// share. Only the voice is recorded; the song is mixed back in when a take is played or shared.
// Rule: AudioSessionPolicy.recording is false again on every way out of recording.
@MainActor
final class SingRecordModel: ObservableObject {
    @Published var takes = TakeList()
    @Published var isRecording = false
    @Published var seconds = 0.0            // time recorded so far
    @Published var level: Float = 0         // 0...1 meter
    @Published var message: String?         // short notice under the button
    @Published var micDenied = false        // show the Settings link
    @Published var workingId: String?       // take being rendered
    @Published var listeningId: String?     // take being played back
    @Published var shareFile: SharedTakeFile?

    // "-FakeMic": no permission, no engine, no audio session; a silent 2 s file instead.
    let fake = ProcessInfo.processInfo.arguments.contains("-FakeMic")
    static let fakeSeconds = 2.0

    private let base: URL
    private let takesFolder: URL
    private weak var player: PlayerModel?
    private var startTrack: Track?
    private var songStart = 0.0
    private var offset = 0.0
    private var currentFile: URL?
    private var currentId = ""
    private var engine: AVAudioEngine?
    private var recorder: TakeRecorder?
    private var fakeStarted: Date?
    private var timer: Timer?
    private var listener: AVAudioPlayer?
    private var listenDelegate: ListenDelegate?
    private var resumeAfterListen = false
    private var rendered: [URL] = []
    // Goes up on close(): work that was waiting (permission, a mix) must not start after the sheet is gone.
    private var generation = 0

    // `folder` is only given by tests; the app uses Application Support/Gufy.
    init(folder: URL? = nil) {
        base = folder ?? TakeFiles.baseFolder()
        takesFolder = TakeFiles.takesFolder(in: base)
        load()
    }

    private var listFile: URL { base.appendingPathComponent("takes.json") }

    // A broken or missing file means an empty list.
    private func load() {
        if let data = try? Data(contentsOf: listFile), let saved = try? JSONDecoder().decode(TakeList.self, from: data) {
            takes = saved
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(takes) else { return }
        try? data.write(to: listFile, options: .atomic)
    }

    func voiceFile(of take: Take) -> URL {
        takesFolder.appendingPathComponent("\(take.id).m4a")
    }

    // MARK: Recording

    func toggle(player: PlayerModel) {
        if isRecording { stop() } else { Task { await start(player: player) } }
    }

    private func start(player: PlayerModel) async {
        guard !isRecording else { return }
        let gen = generation
        message = nil
        micDenied = false
        guard let track = player.currentTrack else {
            message = "Start a song first."
            return
        }
        stopListening()
        if !fake {
            let granted: Bool
            switch AVAudioApplication.shared.recordPermission {
            case .granted: granted = true
            case .denied: granted = false
            default: granted = await AVAudioApplication.requestRecordPermission()
            }
            guard granted else {
                micDenied = true
                message = "Gufy needs the microphone to record. You can turn it on in Settings."
                return
            }
            guard !isRecording, gen == generation else { return }
        }

        self.player = player
        startTrack = track
        currentId = UUID().uuidString
        let url = takesFolder.appendingPathComponent("\(currentId).m4a")
        currentFile = url
        songStart = player.elapsed()
        offset = 0
        seconds = 0
        level = 0

        if fake {
            do { try TakeFiles.writeSilence(to: url, seconds: SingRecordModel.fakeSeconds) } catch {
                message = "Recording could not start."
                return
            }
            fakeStarted = Date()
            isRecording = true
            startTimer()
            return
        }

        // Real microphone: switch the session, then tap the input.
        AudioSessionPolicy.recording = true
        AudioSessionPolicy.apply()
        do {
            let session = AVAudioSession.sharedInstance()
            offset = TakeMath.latencySeconds(input: session.inputLatency, output: session.outputLatency,
                                             ioBuffer: session.ioBufferDuration)
            let engine = AVAudioEngine()
            let format = engine.inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw TakeError.noInput }
            let recorder = try TakeRecorder(url: url, format: format)
            recorder.onFirstBuffer = { [weak self] in
                Task { @MainActor in self?.markFirstBuffer() }
            }
            recorder.install(on: engine.inputNode, format: format)
            engine.prepare()
            try engine.start()
            self.engine = engine
            self.recorder = recorder
            isRecording = true
            startTimer()
        } catch {
            engine?.inputNode.removeTap(onBus: 0)
            engine = nil
            recorder = nil
            try? FileManager.default.removeItem(at: url)
            currentFile = nil
            AudioSessionPolicy.recording = false
            AudioSessionPolicy.apply()
            message = "Recording could not start."
        }
    }

    private enum TakeError: Error { case noInput }

    // The song position at the first written buffer.
    private func markFirstBuffer() {
        guard isRecording, let player = player else { return }
        songStart = player.elapsed()
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        guard isRecording else { return }
        if let recorder = recorder {
            let now = recorder.snapshot()
            seconds = now.seconds
            level = min(1, now.level)
        } else if let started = fakeStarted {
            seconds = min(SingRecordModel.fakeSeconds, Date().timeIntervalSince(started))
            level = Float.random(in: 0.1...0.6)
        }
    }

    // Ends the recording and saves the take. Safe to call at any time.
    func stop() {
        timer?.invalidate()
        timer = nil
        var length = 0.0
        if let engine = engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        if let recorder = recorder { length = recorder.finish() }
        let wasRecording = isRecording
        if fake && wasRecording { length = SingRecordModel.fakeSeconds }
        engine = nil
        recorder = nil
        fakeStarted = nil
        isRecording = false
        level = 0
        if AudioSessionPolicy.recording {
            AudioSessionPolicy.recording = false
            AudioSessionPolicy.apply()
        }
        guard wasRecording, let url = currentFile, let track = startTrack else { return }
        currentFile = nil
        startTrack = nil
        guard length > 0.2 else {      // nothing worth keeping
            try? FileManager.default.removeItem(at: url)
            return
        }
        let take = Take(id: currentId, trackKey: track.key, title: track.title, artist: track.artist,
                        songStart: songStart, length: length, offset: offset,
                        created: Date().timeIntervalSince1970)
        let dropped = takes.add(take)
        for id in dropped { try? FileManager.default.removeItem(at: takesFolder.appendingPathComponent("\(id).m4a")) }
        save()
    }

    // MARK: Takes

    func delete(_ take: Take) {
        if listeningId == take.id { stopListening() }
        takes.remove(id: take.id)
        try? FileManager.default.removeItem(at: voiceFile(of: take))
        save()
    }

    // The song's file on this phone: downloaded first, then the cached one (nil = not here).
    private func songFile(for take: Take, player: PlayerModel) -> URL? {
        if let saved = player.downloads?.store.file(forTrack: take.trackKey) { return saved }
        if let track = player.currentTrack, track.key == take.trackKey { return player.readyFile(for: track) }
        return nil
    }

    // Mixes the take with its song in the background; `done` runs on the main actor.
    private func render(_ take: Take, player: PlayerModel, done: @escaping (URL) -> Void) {
        guard workingId == nil else { return }
        message = nil
        workingId = take.id
        let voice = voiceFile(of: take)
        let song = songFile(for: take, player: player)
        let gen = generation
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                try? TakeRenderer.render(take: take, voice: voice, song: song)
            }.value
            guard gen == generation else {
                if let result = result { try? FileManager.default.removeItem(at: result.url) }
                return
            }
            workingId = nil
            guard let result = result else {
                message = "The take could not be mixed."
                return
            }
            rendered.append(result.url)
            if !result.songUsed { message = "The song could not be read, so this is your voice alone." }
            done(result.url)
        }
    }

    // MARK: Listen back and share

    func listen(_ take: Take, player: PlayerModel) {
        if listeningId == take.id { stopListening(); return }
        guard !isRecording else { return }
        stopListening()
        render(take, player: player) { [weak self] url in
            self?.play(url, id: take.id, player: player)
        }
    }

    private func play(_ url: URL, id: String, player: PlayerModel) {
        guard let audio = try? AVAudioPlayer(contentsOf: url) else {
            message = "The take could not be played."
            return
        }
        resumeAfterListen = player.isPlaying
        if player.isPlaying { player.pause() }
        let delegate = ListenDelegate { [weak self] in
            Task { @MainActor in self?.stopListening() }
        }
        audio.delegate = delegate
        listenDelegate = delegate
        listener = audio
        self.player = player
        listeningId = id
        audio.play()
    }

    func stopListening() {
        guard listener != nil else { return }
        listener?.stop()
        listener = nil
        listenDelegate = nil
        listeningId = nil
        if resumeAfterListen { player?.play() }
        resumeAfterListen = false
    }

    func share(_ take: Take, player: PlayerModel) {
        render(take, player: player) { [weak self] url in
            self?.shareFile = SharedTakeFile(url: url)
        }
    }

    // Called when the sheet closes: stop everything and remove the temporary mixes.
    func close() {
        generation += 1
        workingId = nil
        stop()
        stopListening()
        for url in rendered { try? FileManager.default.removeItem(at: url) }
        rendered = []
    }
}
