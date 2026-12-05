import Foundation
import Observation

/// Runs `build` now, and again once a turn of the main loop after anything it read changes: what follows the model on its
/// own (the menus' snapshot, the counts), with no list of what it reads.
final class Tracked {
    private let build: () -> Void
    private var pending = false

    init(_ build: @escaping () -> Void) {
        self.build = build
        run()
    }

    /// What's due, now: for a key or a check that reads the result in the same turn as a change.
    func flush() {
        guard pending else { return }
        pending = false
        run()
    }

    /// Again now, for what it reads that isn't observed (the window that has the keyboard).
    func rerun() {
        pending = false
        run()
    }

    private func run() {
        withObservationTracking(build) { [weak self] in
            // As the change begins, on the main thread that makes it: the model is the main actor's.
            MainActor.assumeIsolated { self?.schedule() }
        }
    }

    private func schedule() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.async { [weak self] in self?.flush() }
    }
}
