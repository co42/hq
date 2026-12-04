import AppKit
import SwiftUI

/// A SwiftUI root in an AppKit view, filling it, set again only when its key or the zoom changed (PLAN.md §12).
final class HostedRoot: NSView {
    private let host = NSHostingView(rootView: AnyView(EmptyView()))
    /// What a root set again counts as, in PerfCount.
    private let counter: String
    private var shown: (key: Any, zoom: CGFloat)?
    /// The zoom its root was drawn at.
    var drawnZoom: CGFloat? { shown?.zoom }

    nonisolated override var isFlipped: Bool { true }

    init(counter: String = "hosted root") {
        self.counter = counter
        super.init(frame: .zero)
        // Its own layer, which a container can animate (BreathingView).
        wantsLayer = true
        host.sizingOptions = []
        addSubview(host)
    }

    required init?(coder: NSCoder) { fatalError() }

    // The root fills the view whatever its container did: a header with no size shows nothing.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if host.frame != bounds { host.frame = bounds }
    }

    override func layout() {
        super.layout()
        if host.frame != bounds { host.frame = bounds }
    }

    /// A root set again invalidates the window's constraints, mid-layout when SwiftUI updates: only when `key` or the zoom changed.
    /// Whether it was set again.
    @discardableResult
    func show<Key: Equatable>(_ key: Key, _ view: () -> AnyView) -> Bool {
        let zoom = Zoom.factor
        if let shown, shown.zoom == zoom, (shown.key as? Key) == key { return false }
        shown = (key, zoom)
        PerfCount.count(counter)
        host.rootView = AnyView(view().uiTestAnchors().environment(\.openURL, World.links))
        return true
    }
}
