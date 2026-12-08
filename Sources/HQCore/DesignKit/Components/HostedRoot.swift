import AppKit
import SwiftUI

/// A SwiftUI root in an AppKit view, filling it, set again only when its key, the zoom or the theme's faces changed (PLAN.md §12).
class HostedRoot: NSView {
    private let host = NSHostingView(rootView: AnyView(EmptyView()))
    /// What a root set again counts as, in PerfCount.
    private let counter: String
    private var shown: (key: Any, type: TypeKey)?
    /// The zoom its root was drawn at.
    var drawnZoom: CGFloat? { shown?.type.zoom }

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

    /// A root set again invalidates the window's constraints, mid-layout when SwiftUI updates: only when `key`, the zoom or the theme changed.
    /// Whether it was set again.
    @discardableResult
    func show<Key: Equatable>(_ key: Key, _ view: () -> AnyView) -> Bool {
        let type = TypeKey.current
        if let shown, shown.type == type, (shown.key as? Key) == key { return false }
        shown = (key, type)
        PerfCount.count(counter)
        host.rootView = AnyView(view().uiTestAnchors().tint(Ink.tint).environment(\.openURL, World.links))
        return true
    }
}
