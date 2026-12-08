import AppKit
import HQKit
import SwiftUI

// MARK: Row

/// A row that knows when the pointer is over it, and draws a quiet selection that keeps text colors. Under the pointer or
/// selected, a task's card shows its links and buttons (2026-12-07, Co); the control under the pointer its plate (DESIGN.md §7, §12 Hover).
final class OutlineRowView: NSTableRowView {
    static let id = NSUserInterfaceItemIdentifier("outline-row")
    /// A selected task row shows its key, as under the pointer.
    override var isSelected: Bool {
        didSet {
            guard isSelected != oldValue else { return }
            for case let cell as TaskCell in subviews {
                cell.needsLayout = true
                cell.reveal()
            }
        }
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
    /// Its card's corners: a header's are rounder.
    var radius = Radius.row { didSet { if radius != oldValue { needsDisplay = true } } }
    /// The task the keys act on: the hover fill while it isn't selected.
    var focused = false { didSet { if focused != oldValue { needsDisplay = true } } }
    /// A block's header: its tray draws its selection and focus, whole, so its row draws neither.
    var block = false { didSet { if block != oldValue { needsDisplay = true } } }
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
        for case let cell as TaskCell in subviews { cell.reveal() }
    }

    /// A selected card: a faint tint here, its accent ring on the card's own layer, whole (2026-11-10); gray while the rows
    /// don't have the keyboard. A block's are on its tray's.
    override func drawSelection(in dirtyRect: NSRect) {
        guard !block else { return }
        let active = (window?.firstResponder as? NSView).map { $0.isDescendant(of: superview ?? self) } ?? false
        guard card != nil else { return fill(active ? Ink.rowSelection.ns : Ink.selectionInactive.ns) }
        fill(active ? Ink.taskSelection.ns : Ink.selectionInactive.ns)
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        if focused, !isSelected, !block, card != nil { fill(Ink.hover.ns) }
    }

    override func drawDraggingDestinationFeedback(in dirtyRect: NSRect) {
        fill(Ink.rowDrop.ns)
    }

    private func fill(_ color: NSColor) {
        color.setFill()
        if let card {
            NSBezierPath(roundedRect: card, xRadius: radius, yRadius: radius).fill()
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

    /// The header and the loading line take the whole row.
    private func spanCells() {
        for case let cell as HostCell in subviews where cell.frame != bounds { cell.frame = bounds }
    }
}
