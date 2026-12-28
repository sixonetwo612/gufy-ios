import Foundation

// "Soundtrack this": a photo in, a mix from the library out. All of it on the phone; the photo is never sent or kept.
// PhotoSound (App) reads the pixels and Vision's scene labels, this file does the thinking.
//
// Rules that must always hold (pinned by PhotoMixTests):
// - The same photo, spot and library always give the same songs in the same order.
// - Every number in a PhotoLook and a PhotoTarget is 0...1, whatever the pixels are.
// - A mix holds at most `size` songs, at most `perArtist` by one artist, no song twice, none without measured sound.
// - Pure: no I/O, safe off the main thread.

// What the picture looks like, each 0...1.
struct PhotoLook: Equatable, Sendable {
    var light: Double    // 0 black, 1 white
    var colour: Double   // 0 grey, 1 fully saturated and bright
    var warmth: Double   // 0 blue, 0.5 neutral, 1 red
}

// What the music should sound like, each 0...1.
struct PhotoTarget: Equatable, Sendable {
    var energy: Double   // as SongTraits.energy
    var major: Double    // 0 minor, 1 major
    var treble: Double   // as SongTraits.brightness
    var scene: String?   // what Vision saw, in our words ("the sea"); nil when nothing in the table fits
}

enum PhotoMix {
    static let size = 25
    static let perArtist = 2
    static let minimum = 5             // fewer songs than this is "not enough", not a mix
    static let labelFloor = 0.3        // Vision labels less sure than this are ignored

    private struct Scene {
        let words: Set<String>
        let name: String
        let energy: Double
        let major: Double
    }

    // First match in this order wins for equally sure labels. Words are whole parts of Vision's names
    // ("sunset_sunrise" -> sunset, sunrise).
    private static let scenes: [Scene] = [
        Scene(words: ["fireworks", "concert", "nightclub", "disco", "party"], name: "a party", energy: 0.95, major: 0.7),
        Scene(words: ["sunset", "sunrise"], name: "a low sun", energy: 0.4, major: 0.65),
        Scene(words: ["beach", "ocean", "sea", "shore", "coast"], name: "the sea", energy: 0.55, major: 0.9),
        Scene(words: ["snow", "ice", "glacier", "blizzard"], name: "snow", energy: 0.25, major: 0.35),
        Scene(words: ["rain", "storm", "fog", "umbrella"], name: "bad weather", energy: 0.25, major: 0.1),
        Scene(words: ["moon", "star", "night"], name: "the night", energy: 0.35, major: 0.2),
        Scene(words: ["car", "road", "highway", "motorcycle"], name: "the road", energy: 0.8, major: 0.5),
        Scene(words: ["sport", "sports", "gym", "stadium", "skateboarding", "surfing"], name: "sport", energy: 0.95, major: 0.6),
        Scene(words: ["cityscape", "skyscraper", "street", "building"], name: "the city", energy: 0.7, major: 0.4),
        Scene(words: ["forest", "tree", "mountain", "hill", "lake", "river", "waterfall"], name: "the outdoors", energy: 0.35, major: 0.7),
        Scene(words: ["flower", "garden", "blossom", "grass"], name: "a garden", energy: 0.45, major: 0.95),
        Scene(words: ["candle", "fireplace", "bed", "bedroom", "book"], name: "a quiet room", energy: 0.15, major: 0.5),
        Scene(words: ["coffee", "food", "drink", "wine", "restaurant"], name: "the table", energy: 0.4, major: 0.75),
        Scene(words: ["cat", "dog"], name: "a good animal", energy: 0.5, major: 0.9),
    ]

    // Reads RGBA bytes (4 per pixel, row by row, no padding). `spot` (x, y as 0...1 from the top left) makes
    // the pixels near it count: weight 1 within a tenth of the width, falling to 0 at a quarter. nil = the whole picture.
    // Too few bytes or no pixels: a neutral grey look.
    static func look(rgba: [UInt8], width: Int, height: Int, spot: (x: Double, y: Double)? = nil) -> PhotoLook {
        guard width > 0, height > 0, rgba.count >= width * height * 4 else {
            return PhotoLook(light: 0.5, colour: 0, warmth: 0.5)
        }
        // The spot is kept inside the picture, so there is always at least one pixel under it.
        let sx = min(1, max(0, spot?.x ?? 0.5)) * Double(width - 1)
        let sy = min(1, max(0, spot?.y ?? 0.5)) * Double(height - 1)
        let near = max(1, Double(width) * 0.1), far = max(2, Double(width) * 0.25)
        var light = 0.0, colour = 0.0, warmth = 0.0, total = 0.0
        for y in 0..<height {
            for x in 0..<width {
                var weight = 1.0
                if spot != nil {
                    let d = hypot(Double(x) - sx, Double(y) - sy)
                    weight = min(1, max(0, (far - d) / (far - near)))
                    if weight == 0 { continue }
                }
                let i = (y * width + x) * 4
                let r = Double(rgba[i]) / 255, g = Double(rgba[i + 1]) / 255, b = Double(rgba[i + 2]) / 255
                light += weight * (0.2126 * r + 0.7152 * g + 0.0722 * b)
                colour += weight * (max(r, g, b) - min(r, g, b))
                warmth += weight * (0.5 + (r - b) / 2)
                total += weight
            }
        }
        guard total > 0 else { return PhotoLook(light: 0.5, colour: 0, warmth: 0.5) }
        return PhotoLook(light: unit(light / total), colour: unit(colour / total), warmth: unit(warmth / total))
    }

    // Colours alone give a guess; a known scene counts for half. The surest known label is the scene.
    static func target(look: PhotoLook, labels: [(name: String, confidence: Double)]) -> PhotoTarget {
        var energy = 0.2 + 0.35 * look.light + 0.4 * look.colour
        var major = 0.05 + 0.5 * look.light + 0.15 * look.colour + 0.3 * look.warmth
        let found = scene(in: labels)
        if let found {
            energy = (energy + found.energy) / 2
            major = (major + found.major) / 2
        }
        return PhotoTarget(energy: unit(energy), major: unit(major), treble: 0.1 + 0.25 * unit(look.light),
                           scene: found?.name)
    }

    private static func scene(in labels: [(name: String, confidence: Double)]) -> Scene? {
        var best: (scene: Scene, confidence: Double)?
        for scene in scenes {
            for label in labels where label.confidence >= labelFloor && label.confidence > (best?.confidence ?? 0) {
                let parts = label.name.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
                if parts.contains(where: scene.words.contains) { best = (scene, label.confidence) }
            }
        }
        return best?.scene
    }

    // 0 is a perfect fit; higher is worse.
    static func distance(_ traits: SongTraits, to target: PhotoTarget) -> Double {
        let mode = traits.key == nil ? 0.5 : (traits.isMinor ? 0.0 : 1.0)
        return abs(traits.energy - target.energy) + 0.35 * abs(mode - target.major)
            + 0.8 * abs(traits.brightness - target.treble)
    }

    // Best fit first, ties by key. `traits` answers nil for a song the server has not measured: it is left out.
    static func pick(tracks: [Track], target: PhotoTarget, traits: (Track) -> SongTraits?) -> [Track] {
        var scored: [(track: Track, distance: Double)] = []
        for track in tracks {
            if let sound = traits(track) { scored.append((track, distance(sound, to: target))) }
        }
        scored.sort { $0.distance != $1.distance ? $0.distance < $1.distance : $0.track.key < $1.track.key }
        var perName: [String: Int] = [:]
        var seen = Set<String>()
        var out: [Track] = []
        for (track, _) in scored where out.count < size {
            let artist = track.artist.lowercased()
            guard perName[artist, default: 0] < perArtist, seen.insert(track.key).inserted else { continue }
            perName[artist, default: 0] += 1
            out.append(track)
        }
        return out
    }

    // One line under the photo, e.g. "Bright and lively, for the sea." or "Dark and quiet."
    static func line(look: PhotoLook, target: PhotoTarget) -> String {
        let shade = look.light < 0.3 ? "Dark" : (look.light < 0.6 ? "Soft" : "Bright")
        let pace = target.energy < 0.4 ? "quiet" : (target.energy < 0.65 ? "easy" : "lively")
        guard let scene = target.scene else { return "\(shade) and \(pace)." }
        return "\(shade) and \(pace), for \(scene)."
    }

    private static func unit(_ value: Double) -> Double { min(1, max(0, value)) }
}
