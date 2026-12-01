import Foundation

// AutoEQ headphone profiles (github.com/jaakkopasanen/AutoEq): the index of headphones, the search,
// the profile URL and the profile parser. Pure code, no network; the downloading is in AutoEQStore.

struct AutoEQEntry: Equatable, Codable, Identifiable {
    var name: String      // "Sennheiser HD 650"
    var source: String    // "by oratory1990" or "by crinacle on GRAS 43AG-7"
    var folder: String    // "oratory1990/over-ear/Sennheiser HD 650"
    var id: String { folder }
}

struct AutoEQProfile: Equatable {
    var preamp: Double
    var filters: [EQFilter]
}

enum AutoEQError: Error, Equatable, LocalizedError {
    case tooManyFilters
    case noFilters

    var errorDescription: String? {
        switch self {
        case .tooManyFilters: return "This profile has too many filters."
        case .noFilters: return "This profile has no filters."
        }
    }
}

enum AutoEQ {
    static let rawBase = "https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/results/"
    static let indexURL = URL(string: rawBase + "INDEX.md")!
    static let maxResults = 25
    static let maxFilters = 10
    // The index is fetched again at most this often.
    static let refreshDays = 30

    // Reads the index's bullets: `- [name](./folder) by author on rig`.
    // The folder can itself hold brackets, e.g. `.../1MORE%20Aero%20(ANC%20Off))`, so the folder ends
    // at the first ") by " or, when there is no tail, at the last ")".
    static func parseIndex(_ text: String) -> [AutoEQEntry] {
        var result: [AutoEQEntry] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("- ["), let split = line.range(of: "](./") else { continue }
            let name = String(line[line.index(line.startIndex, offsetBy: 3)..<split.lowerBound])
            let rest = String(line[split.upperBound...])
            let folderPart: String
            var source = ""
            if let by = rest.range(of: ") by ") {
                folderPart = String(rest[..<by.lowerBound])
                source = "by " + String(rest[by.upperBound...]).trimmingCharacters(in: .whitespaces)
            } else if rest.hasSuffix(")") {
                folderPart = String(rest.dropLast())
            } else {
                continue
            }
            let folder = folderPart.removingPercentEncoding ?? folderPart
            if name.isEmpty || folder.isEmpty { continue }
            result.append(AutoEQEntry(name: name, source: source, folder: folder))
        }
        return result
    }

    // Case-insensitive; every word of the query must be in the name or source; at most 25.
    static func search(_ entries: [AutoEQEntry], query: String) -> [AutoEQEntry] {
        let words = query.lowercased().split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        if words.isEmpty { return [] }
        var found: [AutoEQEntry] = []
        for entry in entries {
            let hay = (entry.name + " " + entry.source).lowercased()
            if words.allSatisfy({ hay.contains($0) }) {
                found.append(entry)
                if found.count == maxResults { break }
            }
        }
        return found
    }

    // Percent-encodes one path segment: only letters, digits and - _ . ~ stay as they are.
    static func encodeSegment(_ text: String) -> String {
        var out = ""
        for byte in text.utf8 {
            switch byte {
            case 0x41...0x5A, 0x61...0x7A, 0x30...0x39, 0x2D, 0x5F, 0x2E, 0x7E:
                out.append(Character(UnicodeScalar(byte)))
            default:
                out += String(format: "%%%02X", byte)
            }
        }
        return out
    }

    // {raw base}{folder}/{last folder name} ParametricEQ.txt, every segment encoded.
    static func profileURL(folder: String) -> URL? {
        let parts = folder.split(separator: "/").map(String.init)
        guard let last = parts.last else { return nil }
        let path = parts.map(encodeSegment).joined(separator: "/")
        return URL(string: rawBase + path + "/" + encodeSegment(last + " ParametricEQ.txt"))
    }

    // Reads an Equalizer APO profile. OFF filters are skipped; no Preamp line means 0 dB.
    static func parseProfile(_ text: String) throws -> AutoEQProfile {
        var preamp = 0.0
        var filters: [EQFilter] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Preamp:") {
                let value = line.dropFirst("Preamp:".count)
                    .replacingOccurrences(of: "dB", with: "").trimmingCharacters(in: .whitespaces)
                preamp = Double(value) ?? 0
                continue
            }
            guard line.hasPrefix("Filter"), let colon = line.firstIndex(of: ":") else { continue }
            let words = line[line.index(after: colon)...].split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard words.first == "ON", words.count > 1 else { continue }
            let kind: EQBandKind
            switch words[1] {
            case "PK": kind = .peak
            case "LSC": kind = .lowShelf
            case "HSC": kind = .highShelf
            default: continue
            }
            func field(_ name: String) -> Double? {
                guard let at = words.firstIndex(of: name), at + 1 < words.count else { return nil }
                return Double(words[at + 1])
            }
            guard let fc = field("Fc"), let gain = field("Gain"), let q = field("Q") else { continue }
            if filters.count == maxFilters { throw AutoEQError.tooManyFilters }
            filters.append(EQFilter(kind: kind, frequency: fc, q: q, gain: gain))
        }
        if filters.isEmpty { throw AutoEQError.noFilters }
        return AutoEQProfile(preamp: preamp, filters: filters)
    }

    // Three made-up headphones for -FakePlex, so the demo and UI tests never use the network.
    static let fakeEntries: [AutoEQEntry] = [
        AutoEQEntry(name: "Demo Studio One", source: "by demo", folder: "demo/over-ear/Demo Studio One"),
        AutoEQEntry(name: "Demo Pocket Buds", source: "by demo", folder: "demo/in-ear/Demo Pocket Buds"),
        AutoEQEntry(name: "Sample Open Back", source: "by demo", folder: "demo/over-ear/Sample Open Back"),
    ]

    static let fakeProfileText = """
    Preamp: -4.0 dB
    Filter 1: ON LSC Fc 105 Hz Gain 4.0 dB Q 0.70
    Filter 2: ON PK Fc 1500 Hz Gain -2.5 dB Q 1.20
    Filter 3: ON HSC Fc 10000 Hz Gain -3.0 dB Q 0.70
    """
}
