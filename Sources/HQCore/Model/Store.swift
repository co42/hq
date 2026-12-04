import AppKit

/// Where HQ keeps its data: ~/Library/Application Support/HQ/. APP_STORE moves it (tests, snapshots).
enum Store {
    nonisolated static var isOverridden: Bool {
        !(ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty
    }

    /// Test runs stay behind the user's windows, never take focus and have no Dock icon, unless HQ_FOREGROUND=1.
    static var background: Bool {
        isOverridden && ProcessInfo.processInfo.environment["HQ_FOREGROUND"] != "1"
    }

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

    nonisolated static var url: URL {
        if let path = ProcessInfo.processInfo.environment["APP_STORE"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return directory.appending(path: "HQ.store")
    }

    /// Where HQ keeps its files: Application Support, or beside a test store in /tmp.
    nonisolated static var directory: URL {
        if let path = ProcessInfo.processInfo.environment["APP_STORE"], !path.isEmpty {
            let dir = URL(fileURLWithPath: path + ".d", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
        let dir = URL.applicationSupportDirectory.appending(path: "HQ", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// A file HQ can't read, renamed beside itself (`notifications.unreadable-20261111-0930.json`) so nothing writes
    /// over it; with its SQLite companions for the store. Nil when it couldn't be moved.
    static func moveAside(_ url: URL) -> URL? {
        let stamp = Date.now.formatted(.verbatim("\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)",
                                                 timeZone: .current, calendar: .current))
        let ext = url.pathExtension
        let aside = url.deletingPathExtension().appendingPathExtension("unreadable-\(stamp)").appendingPathExtension(ext)
        guard (try? FileManager.default.moveItem(at: url, to: aside)) != nil else { return nil }
        for suffix in ["-shm", "-wal"] {
            try? FileManager.default.moveItem(atPath: url.path + suffix, toPath: aside.path + suffix)
        }
        AppLog.write("moved \(url.lastPathComponent) aside to \(aside.lastPathComponent): HQ couldn't read it", to: "store.log")
        return aside
    }
}
