import AppKit
import HQKit
import SwiftUI

// MARK: Row

/// A row that knows when the pointer is over it, and draws a quiet selection that keeps text colors. A task's card stays
/// the same under the pointer: only the control under it shows its plate (DESIGN.md §7, §12 Hover).
final class OutlineRowView: NSTableRowView {
    static let id = NSUserInterfaceItemIdentifier("outline-row")
    var onHover: (Bool) -> Void = { _ in }
    /// A selected task row shows its key, as under the pointer.
    override var isSelected: Bool {
        didSet { if isSelected != oldValue { for case let cell as TaskCell in subviews { cell.needsLayout = true } } }
    }
    /// Space above a task's line, outside its highlight.
    var gap: CGFloat = 0 {
        didSet {
            guard gap != oldValue else { return }
            needsDisplay = true
            needsLayout = true
        }
    }
    /// The task's card, in this row's coordinates: its selection fills it.
    var card: NSRect? { didSet { if card != oldValue { needsDisplay = true } } }
    /// The task the keys act on: the hover fill while it isn't selected.
    var focused = false { didSet { if focused != oldValue { needsDisplay = true } } }
    private(set) var hovered = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        // One area for the row's life: it follows the visible rect on its own.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseEntered(with event: NSEvent) { setHovered(true) }
    override func mouseExited(with event: NSEvent) { setHovered(false) }

    private func setHovered(_ value: Bool) {
        guard hovered != value else { return }
        hovered = value
        onHover(value)
    }

    /// A selected card: a faint tint here, its accent ring on the card's own layer, whole (2026-11-10); gray while the rows
    /// don't have the keyboard.
    override func drawSelection(in dirtyRect: NSRect) {
        let active = (window?.firstResponder as? NSView).map { $0.isDescendant(of: superview ?? self) } ?? false
        guard card != nil else { return fill(active ? Ink.rowSelectionNS : Ink.rowSelectionInactiveNS) }
        fill(active ? Ink.cardSelectionNS : Ink.rowSelectionInactiveNS)
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        if focused, !isSelected, card != nil { fill(Ink.hoverFillNS) }
    }

    override func drawDraggingDestinationFeedback(in dirtyRect: NSRect) {
        fill(Ink.rowDropNS)
    }

    private func fill(_ color: NSColor) {
        color.setFill()
        if let card {
            NSBezierPath(roundedRect: card, xRadius: Radius.row, yRadius: Radius.row).fill()
            return
        }
        var rect = bounds
        rect.origin.y += gap
        rect.size.height -= gap
        // Inside the list's card, concentric with it.
        NSBezierPath(roundedRect: rect.insetBy(dx: Space.sm, dy: 1), xRadius: Radius.row, yRadius: Radius.row).fill()
    }

    override func layout() {
        super.layout()
        spanCells()
    }

    /// Text keeps its colors on a selected row.
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    /// Headers, the filter bar and empty lines take the whole row.
    private func spanCells() {
        for case let cell as HostCell in subviews where cell.frame != bounds { cell.frame = bounds }
    }
}
