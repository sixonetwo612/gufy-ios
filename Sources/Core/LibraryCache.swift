import Foundation
import Security

// Saves the library and the chosen server as JSON files, so the app opens instantly.
// Tokens are never written here (PlexServer leaves its token out of its JSON).
struct LibraryCache {
    let folder: URL

    // Application Support/Gufy on the phone.
    static func defaultFolder() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Gufy", isDirectory: true)
    }

    private var libraryFile: URL { folder.appendingPathComponent("library.json") }
    private var serverFile: URL { folder.appendingPathComponent("server.json") }

    private func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    func saveLibrary(_ library: MusicLibrary) throws {
        try writeLibrary(try LibraryCache.encoded(library))
    }

    // The two halves of saveLibrary, for LibrarySaver: the slow part, then the write.
    static func encoded(_ library: MusicLibrary) throws -> Data { try JSONEncoder().encode(library) }
    func writeLibrary(_ data: Data) throws { try write(data, to: libraryFile) }

    func loadLibrary() -> MusicLibrary? {
        guard let data = try? Data(contentsOf: libraryFile) else { return nil }
        return try? JSONDecoder().decode(MusicLibrary.self, from: data)
    }

    func saveServer(_ server: PlexServer) throws {
        try write(try JSONEncoder().encode(server), to: serverFile)
    }

    func loadServer() -> PlexServer? {
        guard let data = try? Data(contentsOf: serverFile) else { return nil }
        return try? JSONDecoder().decode(PlexServer.self, from: data)
    }

    func clear() {
        try? FileManager.default.removeItem(at: libraryFile)
        try? FileManager.default.removeItem(at: serverFile)
    }
}

// Keeps secrets (the Plex tokens) in the iPhone's Keychain.
enum Keychain {
    static let service = "xyz.gufy.player"
    static let accountToken = "plex-account-token"
    static let serverToken = "plex-server-token"
    // The refresh token for the user's own Gufy server.
    static let gufyRefreshToken = "gufy-refresh-token"

    private static func baseQuery(_ name: String) -> [String: Any] {
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: name,
        ]
    }

    @discardableResult
    static func set(_ value: String, for name: String) -> Bool {
        let query = baseQuery(name)
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = Data(value.utf8)
        // Readable after the first unlock, so a background refresh can use it.
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    static func get(_ name: String) -> String? {
        var query = baseQuery(name)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ name: String) {
        SecItemDelete(baseQuery(name) as CFDictionary)
    }
}
