#if canImport(FoundationModels)
import Foundation
import FoundationModels

// What the on-device model must answer with (guided generation, so no free-form parsing).
@available(iOS 26, *)
@Generable
struct RecapAnswer {
    @Guide(description: "A friendly recap of the week's listening in 2 or 3 short sentences.")
    var recap: String
    @Guide(description: "One short, fun name (2 to 4 words) for each mix, in the same order as the mix titles given.")
    var mixNames: [String]
}

// Writes the weekly recap with Apple's on-device language model. It only ever sees the
// short stats summary (artists, songs, minutes), never anything else.
@available(iOS 26, *)
struct AppleRecapWriter: RecapWriter {
    static func makeIfAvailable() -> AppleRecapWriter? {
        if case .available = SystemLanguageModel.default.availability { return AppleRecapWriter() }
        return nil
    }

    func write(summary: String, mixes: [Mix]) async throws -> (text: String, names: [String: String]) {
        let session = LanguageModelSession(instructions: "You write short, warm, playful music listening recaps. Never invent facts that are not in the summary.")
        let titles = mixes.map { $0.title }.joined(separator: ", ")
        let prompt = "Listening summary:\n\(summary)\n\nMix titles (in order): \(titles.isEmpty ? "none" : titles)"
        let answer = try await session.respond(to: prompt, generating: RecapAnswer.self).content
        var names: [String: String] = [:]
        for (mix, name) in zip(mixes, answer.mixNames) {
            let clean = RecapPrompt.clean(name, limit: 30)
            if !clean.isEmpty { names[mix.id] = clean }
        }
        return (RecapPrompt.clean(answer.recap, limit: 400), names)
    }
}
#endif
