import Foundation

// Batch 9c (B3): blends with friends. The list (joined + invites), the week's mix per blend (WeeklyBlendStore),
// and play: match the mix to the library (ImportMatch), skip missing songs, order with MixOrder.smoothOrder, play.
@MainActor
final class BlendsModel: ObservableObject {
    @Published private(set) var blends: [BlendSummary] = []
    @Published private(set) var message: String?
    @Published private(set) var busy = false

    let isFake: Bool
    private let service: BlendService
    private weak var player: PlayerModel?
    private let tracks: () -> [Track]
    private let isSignedIn: () -> Bool

    init(service: BlendService, player: PlayerModel, isFake: Bool = false,
         tracks: @escaping () -> [Track], isSignedIn: @escaping () -> Bool) {
        self.service = service
        self.player = player
        self.isFake = isFake
        self.tracks = tracks
        self.isSignedIn = isSignedIn
    }

    var canUse: Bool { isFake || isSignedIn() }

    func clearMessage() { message = nil }

    /// Loads the list and forgets saved mixes of blends that are gone.
    func refresh() async {
        guard canUse else { return }
        do {
            let list = try await service.blends()
            blends = list
            WeeklyBlendStore().keepOnly(Set(list.map(\.id)))
        } catch {
            // Offline: keep what we have.
        }
    }

    /// This week's mix: the kept one, or the server's newest. Offline: the saved one.
    func weeklyMix(id: String) async -> BlendMix? {
        guard canUse else { return nil }
        do {
            let fresh = try await service.blendMix(id: id)
            return WeeklyBlendStore().weekly(fresh)
        } catch {
            return WeeklyBlendStore().all()[id]?.mix
        }
    }

    /// Makes a blend with these friends. Nil + `message` on failure.
    func create(with usernames: [String]) async -> BlendSummary? {
        let names = usernames.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard (1...9).contains(names.count) else { message = "Pick 1 to 9 friends."; return nil }
        guard canUse else { message = "Sign in to your Gufy server first."; return nil }
        busy = true
        defer { busy = false }
        do {
            let made = try await service.createBlend(usernames: names)
            await refresh()
            return made
        } catch let error as GufyError {
            message = Self.words(error)
            return nil
        } catch {
            message = "Could not reach the server."
            return nil
        }
    }

    func join(id: String) async {
        await change { try await self.service.joinBlend(id: id) }
    }

    func leave(id: String) async {
        await change { try await self.service.leaveBlend(id: id) }
    }

    private func change(_ call: () async throws -> Void) async {
        guard canUse else { return }
        busy = true
        defer { busy = false }
        do {
            try await call()
        } catch let error as GufyError {
            message = Self.words(error)
        } catch {
            message = "Could not reach the server."
        }
        await refresh()
    }

    private static func words(_ error: GufyError) -> String {
        switch error {
        case .server(404), .server(422): return "Check the names: you can only blend with people you follow."
        default: return error.message
        }
    }

    /// The mix's songs I own, in a smooth order.
    func playable(_ mix: BlendMix) -> [Track] {
        let wanted = mix.songs.map { WantedSong(title: $0.title, artist: $0.artist, album: $0.album) }
        let found = ImportMatch.Index(tracks: tracks()).match(wanted).compactMap { $0 }
        var seen = Set<String>()
        let unique = found.filter { seen.insert($0.key).inserted }
        let snapshot = TraitsStore.shared.snapshot
        let traits = unique.map { snapshot.traits(for: $0) }
        let order = MixOrder.smoothOrder(anchor: nil, songs: traits)
        let ordered = order.compactMap { unique.indices.contains($0) ? unique[$0] : nil }
        return ordered.count == unique.count ? ordered : unique
    }

    func play(_ mix: BlendMix) async {
        let ordered = playable(mix)
        guard !ordered.isEmpty else { message = "None of these songs are in your library"; return }
        player?.play(tracks: ordered, from: 0, shuffle: false)
    }
}
