import Foundation
import Network

// Tells the app when the network changes (Wi-Fi to mobile data and back). It works by
// events from iOS, never by a timer, so it costs nothing while the network stays the same.
final class NetworkWatcher: @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "xyz.gufy.network")
    private let lock = NSLock()
    private var latest = NetworkState()
    private var heardFirst = false

    // The network as of the last event.
    var state: NetworkState {
        lock.lock()
        defer { lock.unlock() }
        return latest
    }

    // `onChange` runs on the main thread, only when something that matters changed
    // (not for the first report right after starting).
    func start(onChange: @escaping @MainActor () -> Void) {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            let now = NetworkState(
                isOnline: path.status == .satisfied,
                isExpensive: path.isExpensive,
                isConstrained: path.isConstrained,
                onWiFi: path.usesInterfaceType(.wifi))
            self.lock.lock()
            let changed = now != self.latest
            let first = !self.heardFirst
            self.latest = now
            self.heardFirst = true
            self.lock.unlock()
            if changed && !first {
                Task { @MainActor in onChange() }
            }
        }
        monitor.start(queue: queue)
    }
}
