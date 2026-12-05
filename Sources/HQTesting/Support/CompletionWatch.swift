import AppKit
@testable import HQCore

/// AppKit's completion list waits in an event loop of its own for keys: one left open with nothing answering it fails
/// by name and is closed with Escape, so the group goes on instead of the watchdog stopping the copy (T-1107).
@MainActor
enum CompletionWatch {
    static let failing: (String) -> Void = { UITest.fail("a completion list closes before its check goes on", $0) }
    /// What a list left open does: fails, or what a check of the watch records.
    static var found = failing
    private static var since: Date?

    /// From the run loop in all its common modes, which the list's own loop runs.
    static func start() {
        RunLoop.main.add(Timer(timeInterval: 0.5, repeats: true) { _ in MainActor.assumeIsolated { tick() } }, forMode: .common)
    }

    private static func tick() {
        guard let list = NSApp.windows.first(where: { $0.isVisible && String(describing: type(of: $0)).contains("Completion") }) else {
            since = nil
            return
        }
        let opened = since ?? .now
        since = opened
        let open = Date.now.timeIntervalSince(opened)
        guard open > 5 * Driver.slowdown else { return }
        since = nil
        // The window whose text view the list completes.
        let under = NSApp.windows.first { $0.isVisible && $0 !== list && !Store.floats($0) && $0.firstResponder is NSTextView }
        found("\(UITest.group ?? "-"): open \(Int(open)) s, over \(under.map { String(describing: type(of: $0)) } ?? "no window")")
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let escape = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: under?.windowNumber ?? 0, context: nil, characters: "\u{1b}",
                                             charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) {
                NSApp.postEvent(escape, atStart: false)
            }
        }
    }
}
