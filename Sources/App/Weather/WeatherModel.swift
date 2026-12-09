import Foundation
import CoreLocation

// Batch 9d: the weather right now, for the Home mix card and the Weather settings page.
// Only a rough position (latitude and longitude rounded to 2 places) ever leaves the phone.
@MainActor
final class WeatherModel: ObservableObject {
    static let shared = WeatherModel()

    // True with the -FakeWeather launch argument: made-up rainy night, no network.
    static let isFake = ProcessInfo.processInfo.arguments.contains("-FakeWeather")

    @Published private(set) var current: WeatherNow?

    private var refreshing = false
    private let locator = OneShotLocator()

    private var defaults: UserDefaults { UserDefaults.standard }

    private var source: WeatherSource {
        WeatherSource(rawValue: defaults.string(forKey: Batch9Keys.weatherSource) ?? Batch9Keys.weatherSourceDefault) ?? .off
    }

    private func cached() -> WeatherNow? {
        guard let data = defaults.data(forKey: Batch9Keys.weatherLast) else { return nil }
        return try? JSONDecoder().decode(WeatherNow.self, from: data)
    }

    // Looks at the settings and the cache, and fetches new weather only when needed.
    // `isLowData` tells whether iOS Low Data Mode is on (then only the cache is used).
    func refresh(isLowData: Bool) async {
        if Self.isFake {
            current = WeatherNow(sky: .rain, tempC: 8, isDay: false, fetched: Int(Date().timeIntervalSince1970))
            return
        }
        if source == .off { current = nil; return }
        let saved = cached()
        let now = Date().timeIntervalSince1970
        if let saved = saved, now - Double(saved.fetched) < Batch9Keys.weatherFreshSeconds {
            current = saved
            return
        }
        if isLowData { current = saved; return }
        if refreshing { return }
        refreshing = true
        defer { refreshing = false }
        // Any failure keeps the old value quietly.
        current = saved
        guard let spot = await coordinates() else { return }
        let url = OpenMeteo.forecastURL(latitude: spot.latitude, longitude: spot.longitude)
        guard let data = await Self.download(url),
              let fresh = OpenMeteo.parseCurrent(data, now: Int(Date().timeIntervalSince1970)) else { return }
        if let json = try? JSONEncoder().encode(fresh) { defaults.set(json, forKey: Batch9Keys.weatherLast) }
        current = fresh
    }

    // City search for the settings page. Empty on any problem.
    func search(name: String) async -> [WeatherPlace] {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if trimmed.count < 2 { return [] }
        if Self.isFake { return [WeatherPlace(name: "Berlin", detail: "Germany", latitude: 52.52, longitude: 13.41)] }
        guard let url = OpenMeteo.searchURL(name: trimmed), let data = await Self.download(url) else { return [] }
        return OpenMeteo.parsePlaces(data)
    }

    // Forget the cache (called when the source or the city changes, so the next refresh asks again).
    func forget() {
        defaults.removeObject(forKey: Batch9Keys.weatherLast)
        current = nil
    }

    // Where to ask the weather for: the picked city, or a rough position of the phone.
    private func coordinates() async -> (latitude: Double, longitude: Double)? {
        switch source {
        case .off:
            return nil
        case .city:
            guard let data = defaults.data(forKey: Batch9Keys.weatherPlace),
                  let place = try? JSONDecoder().decode(WeatherPlace.self, from: data) else { return nil }
            return (place.latitude, place.longitude)
        case .location:
            guard let spot = await locator.locate() else { return nil }
            return (spot.latitude, spot.longitude)
        }
    }

    // One request on an ephemeral session, Wi-Fi only like the other optional fetches.
    private static func download(_ url: URL) async -> Data? {
        let config = URLSessionConfiguration.ephemeral
        config.allowsExpensiveNetworkAccess = false
        config.allowsConstrainedNetworkAccess = false
        config.timeoutIntervalForRequest = 10
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
        return data
    }
}

// Asks CoreLocation for ONE rough position, giving up after a few seconds.
@MainActor
private final class OneShotLocator: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: CheckedContinuation<CLLocationCoordinate2D?, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyReduced
    }

    func locate() async -> CLLocationCoordinate2D? {
        if waiting != nil { return nil }
        let status = manager.authorizationStatus
        if status == .denied || status == .restricted { return nil }
        if status == .notDetermined { manager.requestWhenInUseAuthorization() }
        return await withCheckedContinuation { (cont: CheckedContinuation<CLLocationCoordinate2D?, Never>) in
            waiting = cont
            manager.requestLocation()
            // Give up after 15 seconds (this also covers the permission question being left unanswered).
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                self?.finish(nil)
            }
        }
    }

    private func finish(_ spot: CLLocationCoordinate2D?) {
        guard let cont = waiting else { return }
        waiting = nil
        cont.resume(returning: spot)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let spot = locations.last?.coordinate
        Task { @MainActor in self.finish(spot) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }
}
