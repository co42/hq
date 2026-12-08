import AppKit
import HQKit
import SwiftUI

/// Every animation's duration, in one place; `still` stops them for test runs. HQ ignores Reduce Motion (DESIGN.md §12).
enum Motion {
    /// No motion: test and snapshot runs wait on what shows, not on how it moves (HQ_MOTION=1, or a UI group, turns it back on).
    /// The glows' breath and the faces' sway hold still too, at rest, so two captures of the same page match.
    static var still = false { didSet { if still != oldValue { NotificationCenter.default.post(name: changed, object: nil) } } }
    /// Posted when `still` changes: what moves on the render server starts or stops.
    static let changed = Notification.Name("Motion.changed")
    /// Hover fills and buttons that show on hover: a fade.
    static var hover: Animation? { still ? nil : .easeOut(duration: hoverSeconds) }
    static var hoverSeconds: TimeInterval { still ? 0 : 0.08 }
    /// A task row's links and buttons fading in under the pointer or selected, in room kept for them (2026-12-07, Co).
    static var revealSeconds: TimeInterval { still ? 0 : 0.12 }
    /// One sway of a working session's face, left and back, in seconds.
    static let faceSway: TimeInterval = 2
    /// Frames a second of the sway.
    static let faceFrameRate = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
    /// One turn of a ring that spins while something runs or loads (running checks, Refresh, Reload), in seconds.
    static let spinTurn: TimeInterval = 1.6
    /// Quick Open fading in.
    static var appearSeconds: TimeInterval { still ? 0 : 0.18 }
    /// A card or the menu bar icon that needs the user glows and breathes: half a breath, from faint to bright, in seconds.
    static let blinkHalf: TimeInterval = 0.9
    /// A card rising under the pointer.
    static var lift: Animation? { still ? nil : .smooth(duration: liftSeconds) }
    static let liftSeconds: TimeInterval = 0.18
    /// The sky changing with the day's state.
    static let skySeconds: TimeInterval = 1.4
    /// The section bar's highlight gliding to the section in view, and the page scrolling there.
    static var glide: Animation? { still ? nil : .easeInOut(duration: 0.26) }
    /// A clicked section holds the bar this long while the page scrolls, in seconds.
    static let holdSeconds: TimeInterval = 0.7
    /// A status glyph that changed: a short spring, in seconds.
    static let popSeconds: TimeInterval = 0.34
    /// How long the pointer rests before a tooltip shows, in milliseconds (AppKit's own is about a second).
    static let tooltipMilliseconds = 100
    /// The outline's rows, cards and trays sliding to their new places after a change.
    static var rowsSeconds: TimeInterval { still ? 0 : 0.25 }
    /// A pressed control, a little smaller.
    static let pressedScale: CGFloat = 0.96
    /// A control that can't act now.
    static let disabledOpacity: CGFloat = 0.45
    /// "Copied" on what a click copied (Copy Link, a task's key), in seconds.
    static let copiedSeconds: TimeInterval = 1.5
    /// How long a closed window's sheet takes to leave, before its host stops drawing it.
    static let sheetOutSeconds: TimeInterval = 0.6

    /// Runs AppKit row and item changes with no animation when `still` asks for it (HQ ignores Reduce Motion, DESIGN.md §12).
    @MainActor static func appKit(still: Bool = false, _ changes: () -> Void) {
        NSAnimationContext.beginGrouping()
        if still || Motion.still { NSAnimationContext.current.duration = 0 }
        changes()
        NSAnimationContext.endGrouping()
    }
}
