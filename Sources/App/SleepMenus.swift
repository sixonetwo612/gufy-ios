import SwiftUI

// Two groups of menu buttons for the Now Playing "More" menu: the sleep timer and "Stop after".
// Put them straight inside a `Menu { ... }`. They read PlayerModel from the environment.

struct SleepTimerMenuItems: View {
    @EnvironmentObject private var player: PlayerModel

    var body: some View {
        SleepTimerButtons(timer: player.sleepTimer)
    }
}

private struct SleepTimerButtons: View {
    @ObservedObject var timer: SleepTimer

    var body: some View {
        // What is set now, with the time left counting down by itself (no code ticking).
        if let end = timer.endsAt {
            Label { Text(end, style: .timer) } icon: { Image(systemName: "moon.zzz") }
        } else if timer.waitingForSongEnd {
            Label("Stops after this song", systemImage: "moon.zzz")
        }
        ForEach([15, 30, 45, 60], id: \.self) { minutes in
            Button { timer.start(minutes: minutes) } label: {
                Label("\(minutes) minutes", systemImage: "timer")
            }
        }
        Button { timer.startEndOfSong() } label: {
            Label("End of this song", systemImage: "music.note")
        }
        if timer.isActive {
            Button(role: .destructive) { timer.cancel() } label: {
                Label("Turn off sleep timer", systemImage: "moon.zzz.fill")
            }
        }
    }
}

struct StopAfterMenuItems: View {
    @EnvironmentObject private var player: PlayerModel

    var body: some View {
        Button { player.stopAfter = .thisSong } label: {
            Label("Stop after this song", systemImage: player.stopAfter == .thisSong ? "checkmark" : "stop.circle")
        }
        Button { player.stopAfter = .thisAlbum } label: {
            Label("Stop after this album", systemImage: player.stopAfter == .thisAlbum ? "checkmark" : "square.stack")
        }
        if player.stopAfter != nil {
            Button { player.stopAfter = nil } label: {
                Label("Don't stop", systemImage: "play.circle")
            }
        }
    }
}
