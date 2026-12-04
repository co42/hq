import AppKit
@testable import HQCore

/// A test copy's window: on the second screen, behind the user's, never taking the focus.
extension Store {
    /// How often a background run was activated anyway; each time it handed the focus straight back.
    static var stolenFocus = 0
    /// When each of those activations came: the UI test group that ran, the key window, the event.
    static var stolenFocusWhen: [String] = []

    /// Where test runs put their window: the user's second screen when there is one, else nil. HQ_ONE_SCREEN=1 acts as one screen.
    static var testScreen: NSScreen? {
        ProcessInfo.processInfo.environment["HQ_ONE_SCREEN"] == "1" ? nil : NSScreen.screens.dropFirst().first
    }

    /// A test run's window moves to the second screen when there is one, at its right edge, narrowed to fit it.
    static func moveToTestScreen(_ window: NSWindow) {
        guard let screen = testScreen?.visibleFrame else { return }
        let width = min(window.frame.width, screen.width)
        let height = min(window.frame.height, screen.height)
        window.setFrame(NSRect(x: screen.maxX - width, y: screen.maxY - height, width: width, height: height), display: false)
    }

    /// Windows go behind everyone else's as they appear and let clicks through, and an activation is undone at once.
    static func keepInBackground() {
        // The user's clicks go through a test window to their own, wherever it shows; the tests' events are posted in-process.
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated {
                for window in NSApp.windows where !window.ignoresMouseEvents { window.ignoresMouseEvents = true }
            }
        }
        let center = NotificationCenter.default
        center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                stolenFocus += 1
                stolenFocusWhen.append("during \(TestRun.group ?? "launch"), key \(NSApp.keyWindow.map { String(describing: type(of: $0)) } ?? "none"), event \(NSApp.currentEvent.map { "\($0.type)" } ?? "none")")
                NSApp.hide(nil)
                NSApp.unhideWithoutActivation()
                for window in NSApp.windows where window.isVisible { window.orderBack(nil) }
            }
        }
        center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated { window?.orderBack(nil) }
        }
    }

    /// Beside a running HQ, SwiftUI doesn't open a test run's window at launch: Window › HQ does, so snapshots and tests
    /// run while the user's HQ stays open.
    static func openWindowIfMissing(_ model: AppModel) {
        Task {
            try? await Task.sleep(for: .seconds(1))
            guard model.window == nil else { return }
            let items = NSApp.mainMenu?.items.flatMap { $0.submenu?.items ?? [] } ?? []
            if let item = items.first(where: { $0.title == "HQ" && $0.action != nil }), let action = item.action {
                NSApp.sendAction(action, to: item.target, from: item)
            }
        }
    }
}
