import Foundation

/// Remembers one worked-out value until its key changes, so a view's body can ask for it on every redraw.
/// Keep it in `@State`. It is not observed: a change of key only counts at the next redraw.
@MainActor
final class Memo<Key: Equatable, Value> {
    private var saved: (key: Key, value: Value)?

    nonisolated init() {}

    func value(for key: Key, make: () -> Value) -> Value {
        if let saved, saved.key == key { return saved.value }
        let value = make()
        saved = (key, value)
        return value
    }
}
