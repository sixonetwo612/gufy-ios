import SwiftUI

// Batch 9d: Settings > Daily and share > Weather: where the weather comes from (off, my location, a city)
// and the city search.
struct WeatherSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var weather = WeatherModel.shared
    @AppStorage(Batch9Keys.weatherSource) private var source = Batch9Keys.weatherSourceDefault
    @AppStorage(Batch9Keys.weatherPlace) private var placeData = Data()

    @State private var query = ""
    @State private var results: [WeatherPlace] = []
    @State private var searching = false

    private var place: WeatherPlace? {
        try? JSONDecoder().decode(WeatherPlace.self, from: placeData)
    }

    var body: some View {
        Form {
            Section {
                Picker("Weather from", selection: $source) {
                    Text("Off").tag(WeatherSource.off.rawValue)
                    Text("My location").tag(WeatherSource.location.rawValue)
                    Text("A city").tag(WeatherSource.city.rawValue)
                }
                .accessibilityIdentifier("weatherSourcePicker")
            }

            if source == WeatherSource.location.rawValue {
                Section {
                    Text("Only a rough position is used, and only its latitude and longitude, rounded to 2 places, are sent to Open-Meteo.")
                        .font(.footnote)
                }
            }

            if source == WeatherSource.city.rawValue {
                Section("City") {
                    if let place = place {
                        Text(place.detail.isEmpty ? place.name : "\(place.name), \(place.detail)")
                            .accessibilityIdentifier("weatherChosenCity")
                    }
                    TextField("Search for a city", text: $query)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit { Task { await runSearch() } }
                        .accessibilityIdentifier("weatherCityField")
                    if searching { ProgressView() }
                    ForEach(Array(results.enumerated()), id: \.offset) { _, found in
                        Button {
                            choose(found)
                        } label: {
                            VStack(alignment: .leading) {
                                Text(found.name)
                                if !found.detail.isEmpty {
                                    Text(found.detail).font(.footnote).foregroundColor(.secondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("weatherCityResult")
                    }
                }
            }

            if source != WeatherSource.off.rawValue, let now = weather.current {
                Section("Now") {
                    Text("\(Int(now.tempC.rounded()))° and \(now.sky.rawValue)")
                }
            }

            Section {
            } footer: {
                Text("Weather by Open-Meteo.com")
                    .footerText()
            }
        }
        .accessibilityIdentifier("weatherSettingsPage")
        .navigationTitle("Weather")
        .task(id: "\(source)|\(placeData.count)") {
            await weather.refresh(isLowData: model.network.state.isConstrained)
        }
        .onChange(of: source) { _, _ in weather.forget() }
    }

    private func runSearch() async {
        searching = true
        results = await weather.search(name: query)
        searching = false
    }

    private func choose(_ found: WeatherPlace) {
        if let data = try? JSONEncoder().encode(found) { placeData = data }
        weather.forget()
        results = []
        query = ""
    }
}
