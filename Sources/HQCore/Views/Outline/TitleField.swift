import AppKit
import HQKit
import SwiftUI

// MARK: Task row

/// A title that knows its task, and says when it takes the keyboard.
final class TitleField: NSTextField {
    override class var cellClass: AnyClass? { get { LineTextCell.self } set {} }

    var task: Int?
    /// The title when editing began: an untouched field writes nothing, so a rename made meanwhile stays.
    var base: String?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func becomeFirstResponder() -> Bool {
        // Scrolls while edited, truncates with an ellipsis otherwise.
        cell?.isScrollable = true
        let accepted = super.becomeFirstResponder()
        if accepted { base = stringValue }
        if accepted, let task { (delegate as? OutlineCoordinator)?.titleFocused(task) }
        if !accepted { cell?.isScrollable = false }
        // Edited, the field takes the row's width; at rest, its text's (T-351); the zone leaves it uncovered.
        superview?.needsLayout = true
        (superview as? TaskCell)?.reveal()
        return accepted
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        cell?.isScrollable = false
        superview?.needsLayout = true
        (superview as? TaskCell)?.reveal()
    }

    /// ⇧⌘B, ⌘I and the other chords come as key equivalents while the title is edited.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if currentEditor() != nil, let task, (delegate as? OutlineCoordinator)?.chord(self, task, event: event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

extension NSTextView {
    /// The task title this field editor edits, if any.
    var editedTitle: TitleField? { (delegate as AnyObject?) as? TitleField }
}
