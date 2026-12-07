import Foundation
import Observation

/// Runs `build` on `run()`, and again once a turn of the main loop after anything it, or a `track` since, read changes:
/// what follows the model on its own (the menus' snapshot, the counts, the outline's rows), with no list of what it reads.
final class Tracked {
    private let build: () -> Void
    private(set) var pending = false
    private var running = false
    /// The last run's: a change seen by an older run's observation is dropped.
    private var generation = 0

    init(_ build: @escaping () -> Void) {
        self.build = build
    }

    /// Now. A call while it runs is dropped: that run reads what it shows.
    func run() {
        guard !running else { return }
        pending = false
        generation &+= 1
        let mine = generation
        running = true
        defer { running = false }
        withObservationTracking(build) { [weak self] in
            // As the change begins, on the main thread that makes it: the model is the main actor's.
            MainActor.assumeIsolated { self?.changed(in: mine) }
        }
    }

    /// What's due, now: for a key or a check that reads the result in the same turn as a change.
    func flush() {
        if pending { run() }
    }

    /// A read between runs that's part of what the last one shows (a cell the table makes as it scrolls): a change to what
    /// it read runs it again.
    func track(_ read: () -> Void) {
        guard !running else { return read() }
        let mine = generation
        withObservationTracking(read) { [weak self] in
            MainActor.assumeIsolated { self?.changed(in: mine) }
        }
    }

    private func changed(in run: Int) {
        guard run == generation, !pending else { return }
        pending = true
        DispatchQueue.main.async { [weak self] in self?.flush() }
    }
}
