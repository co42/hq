import AppKit
import HQKit
import SwiftUI

/// How many tasks under a task are blocked themselves (2026-12-07, Co): "⊖ 2" in a subtask's blocked column, "● 2 blocked"
/// on a top-level task's second line, red only in its mark. A click shows them in a menu; the cell's owner takes it.
final class BlockedCountView: NSView {
    enum Style { case column, line }

    var style: Style = .column { didSet { if style != oldValue { needsDisplay = true } } }
    private(set) var count = 0

    nonisolated override var isFlipped: Bool { true }

    func show(_ count: Int, help: String?) {
        toolTip = help
        guard count != self.count else { return }
        self.count = count
        needsDisplay = true
    }

    private var text: String { style == .column ? "\(count)" : "\(count) blocked" }

    private var mark: ChipStyle.Mark {
        style == .column ? KitIcon.blocked.nsImage(.mark).map { .icon($0, Ink.danger.mark.ns) } ?? .dot(Ink.danger.mark.ns) : .dot(Ink.danger.mark.ns)
    }

    private var font: NSFont { style == .column ? KitType.meta.nsFont : KitType.secondary.nsFont }

    var naturalWidth: CGFloat { count > 0 ? ChipStyle.width(text: TextMeasure.width(text, font: font), mark: mark, capsule: false) : 0 }

    override func draw(_ dirtyRect: NSRect) {
        guard count > 0 else { return }
        ChipStyle.draw(text, font: font, mark: mark, in: NSRect(x: 0, y: 0, width: naturalWidth, height: bounds.height), capsule: false)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
