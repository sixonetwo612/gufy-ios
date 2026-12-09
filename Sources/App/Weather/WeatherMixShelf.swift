import SwiftUI

// Batch 9d: Home's weather and time mix tile ("Rainy evening", or "Evening mix" without weather).
// Hidden when Batch9Keys.weatherMixes is off or no song fits the mix (except with -FakeWeather, so tests can see it).
struct WeatherMixShelf: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var traitsStore = TraitsStore.shared
    @ObservedObject private var weather = WeatherModel.shared
    @AppStorage(Batch9Keys.weatherMixes) private var enabled = Batch9Keys.weatherMixesDefault

    private var hour: Int { Calendar.current.component(.hour, from: Date()) }

    private var target: MixTarget {
        WeatherSky.target(sky: weather.current?.sky, part: WeatherSky.part(hour: hour), tempC: weather.current?.tempC)
    }

    // The songs for today's mix, in order (empty when none fit).
    private func mixTracks() -> [Track] {
        var byKey: [String: Track] = [:]
        var songs: [(key: String, traits: SongTraits)] = []
        for track in model.index.tracks {
            guard let traits = traitsStore.traits(for: track) else { continue }
            byKey[track.key] = track
            songs.append((key: track.key, traits: traits))
        }
        let part = WeatherSky.part(hour: hour)
        let day = Rediscovery.dayKey(Date(), calendar: .current)
        let keys = WeatherMix.pick(songs: songs, target: target, seed: WeatherMix.seed(day: day, part: part))
        return keys.compactMap { byKey[$0] }
    }

    private var subtitle: String {
        if let now = weather.current {
            return "\(Int(now.tempC.rounded()))° and \(now.sky.rawValue)"
        }
        return WeatherSky.part(hour: hour).rawValue.capitalized
    }

    var body: some View {
        if enabled {
            let tracks = mixTracks()
            if !tracks.isEmpty || WeatherModel.isFake {
                card(tracks: tracks)
                    .task(id: traitsStore.known) {
                        await weather.refresh(isLowData: model.network.state.isConstrained)
                    }
            }
        }
    }

    private func card(tracks: [Track]) -> some View {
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
