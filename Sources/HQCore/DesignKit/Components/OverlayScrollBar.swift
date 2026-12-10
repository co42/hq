import AppKit
import SwiftUI

extension View {
    /// The scroll view around this content takes the thin overlay scroll bar, whatever the user's setting: it takes no
    /// width, so the content never moves when it shows, and it hides when there is nothing to scroll.
    func overlayScrollBar() -> some View { background(OverlayScroller()) }
}

private struct OverlayScroller: NSViewRepresentable {
    func makeNSView(context: Context) -> OverlayScrollProbe { OverlayScrollProbe() }

    func updateNSView(_ probe: OverlayScrollProbe, context: Context) {}
}

/// Gives its scroll view the overlay style, now and after each change of the system's setting.
final class OverlayScrollProbe: NSView {
    private var watch: NSObjectProtocol?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        apply()
        if window == nil, let watch {
            NotificationCenter.default.removeObserver(watch)
            self.watch = nil
        }
        guard window != nil, watch == nil else { return }
        // The scroll view takes the system's style when the setting changes: the overlay comes back after it.
        watch = NotificationCenter.default.addObserver(forName: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil,
                                                       queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { DispatchQueue.main.async { self?.apply() } }
        }
    }

    private func apply() {
        guard let scroll = enclosingScrollView, scroll.scrollerStyle != .overlay || !scroll.autohidesScrollers else { return }
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
    }
}
