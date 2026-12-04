import AppKit

/// A mouse press on something: a click until the pointer moves `slop` from where it went down, then a drag.
struct Press<Target> {
    static var slop: CGFloat { 4 }

    let target: Target
    let at: NSPoint

    init(_ target: Target, _ event: NSEvent) {
        self.target = target
        at = event.locationInWindow
    }

    /// The pointer went far enough from the press to drag.
    func moved(_ event: NSEvent) -> Bool { hypot(event.locationInWindow.x - at.x, event.locationInWindow.y - at.y) >= Self.slop }
}
