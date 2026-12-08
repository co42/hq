import AppKit
import SwiftUI

/// What every window HQ opens is set to, in one place: SwiftUI windows and sheets take `.hqWindow()`, an AppKit panel
/// calls `apply`.
enum HQWindow {
    static func apply(_ window: NSWindow, in world: World = .current) {
        // A sheet never holds Quit back: AppKit drops terminate: while one is up, and Quit closes it first (saveForQuit).
        window.preventsApplicationTerminationWhenModal = false
        // The user points at HQ from Ghostty without clicking it (T-1030); a copy behind draws nothing over other apps.
        window.allowsToolTipsWhenApplicationIsInactive = !world.staysBehind
        // A copy behind lets the user's clicks through from the moment the window shows.
        if world.staysBehind { window.ignoresMouseEvents = true }
    }

    /// Whether `apply` set the window.
    static func holds(_ window: NSWindow, in world: World = .current) -> Bool {
        !window.preventsApplicationTerminationWhenModal && window.allowsToolTipsWhenApplicationIsInactive == !world.staysBehind
            && (window.ignoresMouseEvents || !world.staysBehind)
    }
}

extension View {
    /// On every SwiftUI window and sheet: HQ's window settings (`HQWindow`), the theme's accent on its controls, and
    /// nothing focused as it opens, no focus ring and no text cursor until a click or Tab.
    func hqWindow() -> some View {
        background(WindowHook()).tint(Ink.tint)
    }

    /// `action` once the view is in its window, after the update that put it there: a field that takes the keyboard as it
    /// shows, which SwiftUI ignores while the field isn't there yet.
    func onInWindow(_ action: @escaping () -> Void) -> some View {
        background(InWindow(action: action))
    }

    /// Sizes a Form, List, or ScrollView to its content, up to `max` points.
    /// A Settings page or sheet then grows to fit, and scrolls only when its
    /// content is taller than `max`.
    func fitsContent(max: CGFloat = 640 * Zoom.factor) -> some View {
        modifier(FitsContent(max: max))
    }
}

private struct FitsContent: ViewModifier {
    var max: CGFloat
    @State private var height: CGFloat?

    func body(content: Content) -> some View {
        content
            // Only the content's own height: the insets change as the window
            // resizes, which would start a resize loop.
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentSize.height.rounded(.up)
            } action: { _, new in
                if abs(new - (height ?? 0)) >= 1 { height = new }
            }
            .frame(height: height.map { min($0, max) })
            .scrollBounceBehavior(.basedOnSize)
    }
}

/// A zero-size view that reaches the NSWindow it sits in.
private struct WindowHook: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe {
        Probe()
    }

    func updateNSView(_ probe: Probe, context: Context) {}

    final class Probe: NSView {
        private var reopened = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            HQWindow.apply(window)
            NotificationCenter.default.removeObserver(self)
            clear(window)
            // A closed window keeps its views. Clear again when it opens next time.
            NotificationCenter.default.addObserver(self, selector: #selector(willClose),
                                                   name: NSWindow.willCloseNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(didBecomeKey),
                                                   name: NSWindow.didBecomeKeyNotification, object: window)
        }

        @objc private func willClose(_ note: Notification) {
            reopened = true
        }

        @objc private func didBecomeKey(_ note: Notification) {
            guard reopened, let window else { return }
            reopened = false
            clear(window)
        }

        /// AppKit picks a first control right after the window shows. Clear it after that.
        private func clear(_ window: NSWindow) {
            DispatchQueue.main.async { window.makeFirstResponder(nil) }
        }
    }
}

private struct InWindow: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> Probe { Probe(action: action) }
    func updateNSView(_ probe: Probe, context: Context) { probe.action = action }

    final class Probe: NSView {
        var action: () -> Void

        init(action: @escaping () -> Void) {
            self.action = action
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in if let self, self.window != nil { self.action() } }
        }
    }
}

extension NSView {
    /// A press a view acts on without tracking it takes its release too: the page's tap, which unselects everything, would
    /// get it. A menu's tracking may have taken it already; a button still held waits for it, only while it's held: a
    /// release that went elsewhere ends the wait too.
    func takeRelease() {
        var held = NSEvent.pressedMouseButtons & 1 != 0
        repeat {
            let until = held ? Date(timeIntervalSinceNow: 0.05) : .now
            if window?.nextEvent(matching: .leftMouseUp, until: until, inMode: .eventTracking, dequeue: true) != nil { return }
            held = NSEvent.pressedMouseButtons & 1 != 0
        } while held
    }
}
