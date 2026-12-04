import AppKit

/// A drag from or over a view holds what it shows still until AppKit ends it: AppKit's indexes and drop gap stay true
/// (T-353). A drag whose end never comes lets go once the button has been up 3 s. The task list's and the grid's.
@MainActor
final class DragHold {
    /// The mouse button is down: the system's, which a UI test sets so the user's own clicks beside it don't count.
    static var buttonDown: () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 }
    static let lostAfter: TimeInterval = 3

    private(set) var held = false
    private var watch: Task<Void, Never>?
    private let log: String
    private let what: () -> String
    private let onRelease: () -> Void

    /// `what` names the drag in `log` when it's lost; `onRelease` shows what changed meanwhile.
    init(log: String, what: @escaping () -> String, onRelease: @escaping () -> Void) {
        self.log = log
        self.what = what
        self.onRelease = onRelease
    }

    func begin() {
        guard !held else { return }
        held = true
        watch = Task { [weak self] in await self?.watchButton() }
    }

    /// The drag ended: what it held changes once AppKit is done with the drag session, after this call returns.
    func end() {
        guard held else { return }
        held = false
        watch?.cancel()
        watch = nil
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.held else { return }
            self.onRelease()
        }
    }

    private func watchButton() async {
        var upSince: Date?
        while held, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(250))
            guard held, !Task.isCancelled else { return }
            guard !Self.buttonDown() else {
                upSince = nil
                continue
            }
            let since = upSince ?? .now
            upSince = since
            guard Date.now.timeIntervalSince(since) >= Self.lostAfter else { continue }
            AppLog.write("\(what()) never ended; it let go \(Int(Self.lostAfter)) s after the button went up", to: log)
            held = false
            watch = nil
            onRelease()
        }
    }
}
