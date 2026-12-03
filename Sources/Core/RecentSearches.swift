import Foundation

// The last 10 searches, newest first. Pure logic, no UI.
struct RecentSearches: Equatable {
    static let maxCount = 10

    private(set) var items: [String] = []

    init(items: [String] = []) {
        var clean: [String] = []
        for text in items {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !clean.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                clean.append(trimmed)
            }
        }
        self.items = Array(clean.prefix(RecentSearches.maxCount))
    }

    // Puts a search first. The same words in other letter case move to the top (new spelling kept).
    mutating func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        items.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        items.insert(trimmed, at: 0)
        if items.count > RecentSearches.maxCount {
            items.removeLast(items.count - RecentSearches.maxCount)
        }
    }

    mutating func remove(_ text: String) {
        items.removeAll { $0.caseInsensitiveCompare(text) == .orderedSame }
    }

    mutating func clear() {
        items = []
    }

    // Saved form (JSON). Unreadable or missing data gives an empty list.
    static func decode(_ data: Data?) -> RecentSearches {
        guard let data = data,
              let items = try? JSONDecoder().decode([String].self, from: data) else { return RecentSearches() }
        return RecentSearches(items: items)
    }

    func encoded() -> Data {
        (try? JSONEncoder().encode(items)) ?? Data()
    }

    // Reads and writes the phone's saved copy.
    static func load() -> RecentSearches {
        decode(UserDefaults.standard.data(forKey: QuickWinKeys.recentSearches))
    }

    func save() {
        UserDefaults.standard.set(encoded(), forKey: QuickWinKeys.recentSearches)
    }
}
