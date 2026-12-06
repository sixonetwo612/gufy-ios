import Foundation

// Makes blends by asking the Gufy server. The phone never mixes audio itself.
//
// Steps: name both songs by their hash, make sure the server has analysed them, ask for the
// blend, wait for it, then fetch the cut numbers and the raw audio and turn the audio into a WAV.
// Waiting uses the server's 20 second long-polls (no timers). Nothing here logs a hash or a name.
final class ServerBlendMaker: BlendMaker, @unchecked Sendable {
    private let client: GufyServerClient
    private let hashes: HashBook
    // When the server's engine is another version it names a blend its own way. Once learned,
    // that name is used straight away for the same pair. Guarded by `lock`.
    private let lock = NSLock()
    private var learnedNames: [String: String] = [:]
    // Songs already sent to the server for warming in this app run. Guarded by `lock`.
    private var warmed = WarmedSet()

    // Each long wait is at most this many rounds of 20 s (about 5 minutes), so it always ends.
    private let maxRounds = 15

    init(client: GufyServerClient, hashes: HashBook = HashBook()) {
        self.client = client
        self.hashes = hashes
    }

    // Asks the server to start analysing the songs now (once per song per app run). The server
    // answers at once; nothing waits for the analysis. Errors are ignored: make() asks again.
    func warm(_ songs: [BlendSong]) async {
        var hashesToAsk: [String] = []
        for song in songs {
            guard let hash = await songHash(of: song) else { continue }
            lock.lock()
            let isNew = warmed.insert(hash)
            lock.unlock()
            if isNew { hashesToAsk.append(hash) }
        }
        let rate = AutoMixEngine.preferredRates[0]
        let client = self.client
        await withTaskGroup(of: Void.self) { group in
            for hash in hashesToAsk {
                group.addTask { _ = try? await client.requestAnalysis(hash: hash, rate: rate, priority: "soon") }
            }
        }
        Log.shared.write("automix warm n=\(songs.count) sent=\(hashesToAsk.count)")
    }

    func make(out: BlendSong, in incoming: BlendSong, position: Double, options: AutoMixOptions) async throws -> MadeBlend {
        return try await make(out: out, in: incoming, position: position, earliest: nil, options: options)
    }

    func make(out: BlendSong, in incoming: BlendSong, position: Double, earliest: Double?, options: AutoMixOptions) async throws -> MadeBlend {
        // 1. The songs' names. Only a cached Original can be hashed (or one hashed earlier).
        guard let outHash = await songHash(of: out),
              let inHash = await songHash(of: incoming) else {
            throw BlendError.noOriginal
        }
        try Task.checkCancellation()

        // 2. The sample rate and the analysis of both songs.
        let rate = try await readyRate(outHash: outHash, inHash: inHash)
        try Task.checkCancellation()

        // 3. Ask for the blend and wait until it is made.
        let ownKey = AutoMixKey.make(outHash: outHash, inHash: inHash, rate: rate, options: options)
        var key = learned(for: ownKey) ?? ownKey
        var ask = AutoMixAsk(key: key, rate: rate,
                             earliest: earliest ?? AutoMixRules.earliest(position: position, outgoingDuration: out.duration),
                             position: position, inDuration: incoming.duration > 0 ? incoming.duration : nil,
                             options: options)
        var retriedName = false
        var restarted = false
        var rounds = 0
        var state = try await client.startRender(ask)
        while true {
            try Task.checkCancellation()
            switch state.kind {
            case .ready:
                return try await fetch(key: key, rate: rate, out: out, incoming: incoming)
            case .queued, .working:
                rounds += 1
                if rounds > maxRounds { throw BlendError.tookTooLong }
                state = try await client.waitRender(key: key, timeout: 20)
            case .missing:
                // The server forgot it: ask again once.
                if restarted { throw BlendError.renderFailed }
                restarted = true
                state = try await client.startRender(ask)
            case .failed, .unavailable, .other:
                // An engine of another version names the blend differently: ask once more its way.
                if !retriedName, let reason = state.reason,
                   let theirs = AutoMixKey.serverName(fromReason: reason, outHash: outHash, inHash: inHash),
                   theirs != key {
                    retriedName = true
                    remember(theirs, for: ownKey)
                    key = theirs
                    ask.key = theirs
                    state = try await client.startRender(ask)
                } else {
                    Log.shared.write("automix render refused retried=\(retriedName)")
                    throw BlendError.renderFailed
                }
            }
        }
    }

    // MARK: the songs' names

    // The song's hash: remembered, else from its cached Original, else asked of the server by
    // the song's Plex file path. Nil when none of these works.
    private func songHash(of song: BlendSong) async -> String? {
        var lookup: ServerHashLookup? = nil
        if let find = song.filePath {
            let client = self.client
            lookup = ServerHashLookup(path: find, ask: { path in
                do {
                    let found = try await client.featureHashes(files: [path])
                    if let match = found.first(where: { $0.file == path }) ?? found.first, !match.hash.isEmpty {
                        return .found(match.hash)
                    }
                    return .unknown
                } catch GufyError.notAllowed {
                    return .unknown
                } catch {
                    return .failed
                }
            })
        }
        return await hashes.hash(identity: song.identity, file: song.file, isOriginal: song.isOriginal, server: lookup)
    }

    // MARK: analysis

    // Picks the rate (48000 if both songs are ready at it, else 44100 if both are) and, when
    // neither works, asks for analysis at 48000 "now" and waits for it.
    private func readyRate(outHash: String, inHash: String) async throws -> Int {
        for rate in AutoMixEngine.preferredRates {
            let known = try await client.analysisLookup(hashes: [outHash, inHash], rate: rate)
            if isReady(outHash, in: known) && isReady(inHash, in: known) { return rate }
        }
        let rate = AutoMixEngine.preferredRates[0]
        // Both songs are asked for and waited on at the same time (a song already ready at this
        // rate is skipped), so two new songs take one analysis time, not two.
        let first = try await client.analysisLookup(hashes: [outHash, inHash], rate: rate)
        let todo = [outHash, inHash].filter { !isReady($0, in: first) }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for hash in todo {
                group.addTask { try await self.waitUntilReady(hash: hash, rate: rate) }
            }
            try await group.waitForAll()
        }
        return rate
    }

    // Asks for one song's analysis and long-polls until it is ready (or fails / takes too long).
    private func waitUntilReady(hash: String, rate: Int) async throws {
        var known = try await client.requestAnalysis(hash: hash, rate: rate)
        var rounds = 0
        while !known.ready {
            if known.needsUpload { throw BlendError.notOnServer }
            if !known.isBusy { throw BlendError.analysisFailed }
            rounds += 1
            if rounds > maxRounds { throw BlendError.tookTooLong }
            try Task.checkCancellation()
            known = try await client.waitAnalysis(hash: hash, rate: rate, timeout: 20)
        }
    }

    private func isReady(_ hash: String, in known: [AnalysisKnown]) -> Bool {
        return known.contains { $0.hash == hash && $0.ready }
    }

    // MARK: the finished blend

    private func fetch(key: String, rate: Int, out: BlendSong, incoming: BlendSong) async throws -> MadeBlend {
        let entryBytes = try await client.renderEntry(key: key)
        var audio: Data
        do {
            audio = try await client.renderAudio(key: key)
        } catch GufyError.server(404) {
            // Not written yet: wait for the server to say it is ready, then once more.
            _ = try await client.waitRender(key: key, timeout: 20)
            audio = try await client.renderAudio(key: key)
        }
        // Unpacking, cutting, building the WAV and writing the file run in the background at low
        // priority, never on the main thread, so the song that is playing is not disturbed.
        let started = Date()
        let pcm = audio
        let outDuration = out.duration
        let inDuration = incoming.duration
        let made: MadeBlend = try await OffMain.run {
            let entry = try AutoMixEntry.decode(gzipped: entryBytes)
            let frames = pcm.count / 8
            guard let splice = BlendSplice.make(entry: entry, renderFrames: frames, rate: rate,
                                                outgoingDuration: outDuration > 0 ? outDuration : nil,
                                                incomingDuration: inDuration > 0 ? inDuration : nil) else {
                throw BlendError.unplayable
            }
            let wav = BlendWAV.make(pcm: pcm, rate: rate, fromFrame: splice.fromFrame, toFrame: splice.toFrame)
            let file = try BlendFiles.write(wav)
            let edges = BlendEdges.make(pcm: pcm, rate: rate, entry: entry, splice: splice)
            return MadeBlend(splice: splice, file: file, edges: edges)
        }
        Log.shared.write("automix post-process ms=\(Int(Date().timeIntervalSince(started) * 1000))")
        return made
    }

    // MARK: learned names

    private func learned(for key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return learnedNames[key]
    }

    private func remember(_ name: String, for key: String) {
        lock.lock()
        defer { lock.unlock() }
        learnedNames[key] = name
    }
}

// Remembers which songs were already sent for warming, so each is sent once per app run.
struct WarmedSet {
    private var seen = Set<String>()
    // True the first time a hash is added, false after that.
    mutating func insert(_ hash: String) -> Bool {
        return seen.insert(hash).inserted
    }
}
