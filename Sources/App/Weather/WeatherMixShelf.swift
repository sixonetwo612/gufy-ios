import SwiftUI

// Batch 9d: Home's weather and time mix tile ("Rainy evening", or "Evening mix" without weather).
// Hidden when Batch9Keys.weatherMixes is off or no song fits the mix (except with -FakeWeather, so tests can see it).
struct WeatherMixShelf: View {
    /// Today's songs, picked by WeatherMixSongs below (empty when none fit).
    let tracks: [Track]

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var traitsStore = TraitsStore.shared
    @ObservedObject private var weather = WeatherModel.shared
    @AppStorage(Batch9Keys.weatherMixes) private var enabled = Batch9Keys.weatherMixesDefault

    private var hour: Int { Calendar.current.component(.hour, from: Date()) }

    private var target: MixTarget { Self.target(weather.current, hour: hour) }

    static func target(_ now: WeatherNow?, hour: Int) -> MixTarget {
        WeatherSky.target(sky: now?.sky, part: WeatherSky.part(hour: hour), tempC: now?.tempC)
    }

    private var subtitle: String {
        if let now = weather.current {
            return "\(Int(now.tempC.rounded()))° and \(now.sky.rawValue)"
        }
        return WeatherSky.part(hour: hour).rawValue.capitalized
    }

    var body: some View {
        if enabled, !tracks.isEmpty || WeatherModel.isFake {
            card
                .task(id: traitsStore.known) {
                    await weather.refresh(isLowData: model.network.state.isConstrained)
                }
        }
    }

    private var card: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(target.title)
                    .font(Velvet.Font.medium(17, relativeTo: .headline))
                    .foregroundColor(.white)
                Text(subtitle)
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.muted)
            }
            Spacer()
            Button {
                if !tracks.isEmpty { player.play(tracks: tracks, from: 0, shuffle: false) }
            } label: {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 38))
                    .foregroundColor(.white)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play \(target.title)")
            .accessibilityIdentifier("weatherMixPlay")
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: Velvet.Shape.card, style: .continuous)
                .fill(Color.white.opacity(0.06))
        )
        .padding(.horizontal, 20)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("weatherMixShelf")
    }
}

// Picks the weather mix's songs off the main thread, once per change of the library, traits, weather or part of the day.
// It hangs on the whole Home shelves stack, not on the card: a hidden card then takes no space there.
struct WeatherMixSongs: ViewModifier {
    @Binding var tracks: [Track]

    @EnvironmentObject private var model: AppModel
    @ObservedObject private var traitsStore = TraitsStore.shared
    @ObservedObject private var weather = WeatherModel.shared
    @ObservedObject private var suggest = SuggestLessStore.shared
    @AppStorage(Batch9Keys.weatherMixes) private var enabled = Batch9Keys.weatherMixesDefault

    private struct Key: Equatable {
        var enabled: Bool
        var songsID: UUID
        var known: Int
        var target: MixTarget
        var seed: UInt64
        var heldVersion: Int
        var day: Int
    }

    func body(content: Content) -> some View {
        let hour = Calendar.current.component(.hour, from: Date())
        let day = Rediscovery.dayKey(Date(), calendar: .current)
        let key = Key(enabled: enabled, songsID: model.index.songsID, known: traitsStore.known,
                      target: WeatherMixShelf.target(weather.current, hour: hour),
                      seed: WeatherMix.seed(day: day, part: WeatherSky.part(hour: hour)),
                      heldVersion: suggest.version, day: SuggestLess.day())
        content.task(id: key) { await pick(key) }
    }

    // The old songs stay until the new ones are ready.
    @MainActor private func pick(_ key: Key) async {
        guard key.enabled else { return }
        let index = model.index
        let snapshot = traitsStore.snapshot
        let target = key.target
        let seed = key.seed
        let held = suggest.list
        let today = key.day
        let picked = await Task.detached(priority: .userInitiated) { () -> [Track] in
            var byKey: [String: Track] = [:]
            var songs: [(key: String, traits: SongTraits)] = []
            for track in held.allowed(index.tracks, day: today) {
                guard let traits = snapshot.traits(for: track) else { continue }
                byKey[track.key] = track
                songs.append((key: track.key, traits: traits))
            }
            return WeatherMix.pick(songs: songs, target: target, seed: seed).compactMap { byKey[$0] }
        }.value
        guard !Task.isCancelled else { return }
        tracks = picked
    }
}
