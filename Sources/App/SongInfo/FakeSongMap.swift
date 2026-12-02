import Foundation

// A fixed, made-up song map for the demo (-FakePlex) and the tests. Never touches the server.
enum FakeSongMap {
    static func make(duration: Double) -> SongMap {
        let length = max(duration, 1)
        // Sections every 32 seconds from 0.
        var sections: [Double] = []
        var start = 0.0
        while start < length {
            sections.append(start)
            start += 32
        }
        // Singing stretches, cut to the song's length.
        let wanted: [[Double]] = [[14, 60], [76, 130]]
        let singing: [[Double]] = wanted.compactMap { stretch in
            let from = min(stretch[0], length)
            let to = min(stretch[1], length)
            return to > from ? [from, to] : nil
        }
        // One energy value per bar (a bar is 2 seconds): a slow wave plus a faster ripple, kept in 0.1...0.95.
        let bars = max(Int((length / 2).rounded(.up)), 1)
        let energy: [Double] = (0..<bars).map { bar in
            let t = Double(bar)
            let value = 0.55 + 0.30 * sin(t / 9.0) + 0.10 * sin(t / 2.3)
            return min(max(value, 0.1), 0.95)
        }
        return SongMap(version: 1, duration: length,
                       tempo: SongMap.Tempo(bpm: 120, steady: 0.9),
                       key: SongMap.Key(camelot: "8A", strength: 0.7),
                       introEnd: 12, outroStart: max(length - 20, 0),
                       sections: sections, singing: singing, energy: energy)
    }
}
