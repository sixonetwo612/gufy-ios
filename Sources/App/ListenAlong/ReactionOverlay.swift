import SwiftUI
import UIKit

// Batch 9c (B2): over Now Playing, friends' reactions float up (on the beat when Batch9Keys.beatReactions is on).
// Never takes touches (allowsHitTesting(false)).
struct ReactionOverlay: View {
    @EnvironmentObject private var model: ListenAlongModel
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var songInfo: SongInfoModel
    @AppStorage(Batch9Keys.beatReactions) private var beatReactions = Batch9Keys.beatReactionsDefault
    // The beat grid of the song that plays (looked up once per song; nil = none, reactions show at once).
    @State private var gridKey: String?
    @State private var grid: BeatGrid?

    var body: some View {
        ZStack {
            ForEach(model.incoming) { item in
                ReactionBubble(item: item, delay: { await beatWait() }, done: { model.consume(id: item.id) })
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 180)
        .allowsHitTesting(false)
    }

    // Seconds to wait so the emoji starts on the next beat (0 = at once).
    private func beatWait() async -> Double {
        guard beatReactions, let song = player.currentSong, let key = player.currentTrack?.key else { return 0 }
        if gridKey != key {
            let found = await songInfo.beatGrid(for: song)
            gridKey = key
            grid = found
        }
        return ListenAlongMath.beatDelay(grid: grid, now: player.elapsed())
    }
}

// One floating emoji: waits for its beat, buzzes lightly (friends' only), rises about 200 points and fades over 2.5 s.
private struct ReactionBubble: View {
    let item: IncomingReaction
    let delay: () async -> Double
    let done: () -> Void
    @State private var shown = false
    @State private var risen = false
    @State private var jitter = CGFloat.random(in: -40...40)

    var body: some View {
        Text(item.reaction.emoji)
            .font(.system(size: 56))
            .offset(x: jitter, y: risen ? -200 : 0)
            .opacity(shown && !risen ? 1 : 0)
            .task {
                defer { done() }
                // Reactions that waited too long (Now Playing was closed) are dropped.
                guard Date().timeIntervalSince(item.born) < 12 else { return }
                let wait = await delay()
                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
                guard !Task.isCancelled else { return }
                if !item.mine { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                shown = true
                withAnimation(.easeOut(duration: 2.5)) { risen = true }
                try? await Task.sleep(nanoseconds: 2_600_000_000)
            }
    }
}
