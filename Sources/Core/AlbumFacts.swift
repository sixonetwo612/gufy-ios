import Foundation

// The rows of the "About this album" card. A row with no value is left out.
struct AlbumFacts: Equatable {
    struct Row: Equatable {
        let id: String      // "year", "label", "songs" or "plays"
        let icon: String    // SF Symbol name
        let title: String
        let value: String
    }

    // `plays` is how often each song was played; `label` is the record label when known.
    static func rows(tracks: [Track], plays: (Track) -> Int, label: String?) -> [Row] {
        var out: [Row] = []
        if let year = tracks.compactMap({ $0.year }).first(where: { $0 > 0 }) {
            out.append(Row(id: "year", icon: "calendar", title: "Year", value: String(year)))
        }
        let name = (label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty {
            out.append(Row(id: "label", icon: "building.2", title: "Label", value: name))
        }
        if !tracks.isEmpty {
            let n = tracks.count
            out.append(Row(id: "songs", icon: "music.note.list", title: "Songs", value: n == 1 ? "1 song" : "\(n) songs"))
            let total = tracks.reduce(0) { $0 + max(plays($1), 0) }
            let text = total == 0 ? "Not played yet" : (total == 1 ? "1 play" : "\(total) plays")
            out.append(Row(id: "plays", icon: "play.circle", title: "Your plays", value: text))
        }
        return out
    }
}
