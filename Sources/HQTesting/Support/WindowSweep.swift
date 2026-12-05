import AppKit
@testable import HQCore

/// Every window HQ shows during a UI run, judged once it shows: set as `HQWindow` sets it.
@MainActor enum WindowSweep {
    /// Each window judged, by name, and whether it held every time.
    private static var judged: [String: Bool] = [:]
    private static var seen: Set<ObjectIdentifier> = []

    /// Judges each window the first time it shows, at the end of an event loop pass: a test copy's sheets never become key.
    static func start() {
        NotificationCenter.default.addObserver(forName: NSApplication.didUpdateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                for window in NSApp.windows where window.isVisible && seen.insert(ObjectIdentifier(window)).inserted { judge(window) }
            }
        }
    }

    static var misses: [String] { judged.filter { !$0.value }.keys.sorted() }
    static var summary: String { "judged \(judged.keys.sorted().joined(separator: ", "))" + (misses.isEmpty ? "" : "; missing: \(misses.joined(separator: ", "))") }
    static var any: Bool { !judged.isEmpty }

    /// HQ's own: a titled window or a sheet whose content HQ draws in SwiftUI, and Quick Open's panel. Left out: the
    /// windows SwiftUI and AppKit open on their own, child or untitled (a field's suggestions, popovers, menus, tooltips),
    /// AppKit's alerts and open panels, whose content AppKit draws, and a test's own `TestWindow`.
    static func isHQs(_ window: NSWindow) -> Bool {
        if window is QuickOpenPanel { return true }
        if window is TestWindow { return false }
        guard window.parent == nil, window.styleMask.contains(.titled) || window.sheetParent != nil, let content = window.contentView else { return false }
        return String(describing: type(of: content)).contains("Hosting")
    }

    private static func judge(_ window: NSWindow) {
        guard isHQs(window) else { return }
        let name = window is QuickOpenPanel ? "Quick Open" : window.sheetParent != nil ? "a sheet" : window.title.isEmpty ? "\(type(of: window))" : window.title
        judged[name] = (judged[name] ?? true) && HQWindow.holds(window)
    }
}
