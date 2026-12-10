import Foundation

// Batch 9c (B2): -FakeFriends: a together session in memory with a made-up host playing a song from the library,
// and a friend who reacts now and then.
actor FakeListenAlongServer: ListenAlongService {
    private let library: [Track]
    init(library: [Track]) { self.library = library }

    func togetherStart() async throws -> TogetherSession { throw GufyError.server(501) } // TODO(B2)
    func togetherUpdate(code: String, song: PartySong?, positionMs: Int, playing: Bool) async throws {} // TODO(B2)
    func togetherEnd(code: String) async throws {} // TODO(B2)
    func togetherLook(code: String, since: Int) async throws -> TogetherSeen? { nil } // TODO(B2)
    func togetherReact(code: String, reaction: Reaction) async throws {} // TODO(B2)
}
