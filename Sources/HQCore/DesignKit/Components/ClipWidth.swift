import AppKit
import HQKit
import SwiftUI

/// The width of the scroll view's clip around it, as it changes: what a scroll bar shown always leaves the page (T-436).
struct ClipWidth: NSViewRepresentable {
    let changed: (CGFloat) -> Void

    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ probe: Probe, context: Context) { probe.changed = changed }

    final class Probe: NSView {
        var changed: ((CGFloat) -> Void)?
        private var observer: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard window != nil, let clip = enclosingScrollView?.contentView else { return }
            clip.postsFrameChangedNotifications = true
            observer = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.report() }
            }
            report()
        }

        override func layout() {
            super.layout()
            report()
        }

        private func report() {
            guard let width = enclosingScrollView?.contentView.bounds.width, width > 0 else { return }
            // Out of the layout pass that told it.
            DispatchQueue.main.async { [weak self] in self?.changed?(width) }
        }
    }
}
