import AppKit
import HQKit
import SwiftUI

/// A count after its state's mark (2026-12-07, Co): doing's glyph or Blocked's red ⊖, then the number in Meta, secondary,
/// its digits monospaced, as a task's time; no word, its tooltip says it.
enum StateCount {
    case doing, blocked

    private var mark: ChipStyle.Mark {
        let (icon, color) = self == .doing ? (KitIcon.halfRing, Ink.motion.mark.ns) : (KitIcon.blocked, Ink.danger.mark.ns)
        return icon.nsImage(.mark).map { .icon($0, color) } ?? .dot(color)
    }

    func width(_ count: Int) -> CGFloat {
        ChipStyle.width(text: TextMeasure.width("\(count)", font: KitType.meta.nsFont), mark: mark, capsule: false)
    }

    /// Draws it from `rect`'s left, centered on its height.
    func draw(_ count: Int, in rect: NSRect) {
        ChipStyle.draw("\(count)", font: KitType.meta.nsFont, mark: mark, in: rect, capsule: false)
    }
}

/// How many tasks under a task are blocked themselves (2026-12-07, Co): "⊖ 2", in a subtask's blocked column or on a
/// top-level task's second line. A click shows them in a menu; the cell's owner takes it.
final class BlockedCountView: NSView {
    private(set) var count = 0

    nonisolated override var isFlipped: Bool { true }

    func show(_ count: Int, help: String?) {
        toolTip = help
        guard count != self.count else { return }
        self.count = count
        needsDisplay = true
    }

    var naturalWidth: CGFloat { count > 0 ? StateCount.blocked.width(count) : 0 }

    override func draw(_ dirtyRect: NSRect) {
        guard count > 0 else { return }
        StateCount.blocked.draw(count, in: NSRect(x: 0, y: 0, width: naturalWidth, height: bounds.height))
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
