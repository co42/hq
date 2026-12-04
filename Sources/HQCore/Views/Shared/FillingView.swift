import AppKit

/// An AppKit view hosted in the page whose subviews fill it: their frames are set in `setFrameSize` and `layout`, never by
/// constraints (PLAN.md §12). The task list's container and the session grid's.
class FillingView: NSView {
    /// The subviews kept at its bounds.
    var filling: [NSView] = []

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fill()
    }

    override func layout() {
        super.layout()
        fill()
    }

    func fill() {
        for view in filling where view.frame != bounds { view.frame = bounds }
    }
}
