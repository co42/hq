import Foundation
import Observation

/// A value made from the model, kept until something its making read changes: who reads it follows the same changes, made
/// or kept.
@Observable
final class Memo<Value> {
    @ObservationIgnored private let make: () -> Value
    @ObservationIgnored private var value: Value?
    /// Changes as the value goes: the one thing a reader of a kept value follows.
    private var generation = 0

    init(_ make: @escaping () -> Value) {
        self.make = make
    }

    var current: Value {
        _ = generation
        if let value { return value }
        let made = withObservationTracking(make) { [weak self] in
            // As the change begins, on the main thread that makes it: the next read makes it again from what's new.
            MainActor.assumeIsolated { self?.drop() }
        }
        value = made
        return made
    }

    private func drop() {
        value = nil
        generation &+= 1
    }
}
