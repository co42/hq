import AppKit
import HQKit
import SwiftUI

extension OutlineCoordinator {
    // MARK: Editing titles

    /// The row, selected, and its title take the keyboard, caret at the end or all selected. A row
    /// that isn't shown yet is edited after the next update.
    func beginEditing(_ id: Int, caretAtEnd: Bool = true, caret: Int? = nil, at click: NSPoint? = nil, retry: Bool = true) {
        guard let outline else { return }
        let row = outline.row(forItem: node(.task(id)))
        guard row >= 0 else {
            if retry { pendingEdit = (id, caretAtEnd) }
            return
        }
        outline.scrollRowToVisible(row)
        guard let cell = outline.view(atColumn: 1, row: row, makeIfNecessary: true) as? TaskCell else { return }
        if outline.selectedRowIndexes != [row] { outline.selectRowIndexes([row], byExtendingSelection: false) }
        outline.window?.makeFirstResponder(cell.title)
        if let editor = cell.title.currentEditor() {
            let end = (cell.title.stringValue as NSString).length
            editor.selectedRange = caret.map { NSRange(location: min($0, end), length: 0) }
                ?? (caretAtEnd ? NSRange(location: end, length: 0) : NSRange(location: 0, length: end))
            if let click, let text = editor as? NSTextView {
                let index = text.characterIndexForInsertion(at: text.convert(click, from: nil))
                text.selectedRange = NSRange(location: min(index, end), length: 0)
            }
        }
        if model.focusedTask != id { model.focusedTask = id }
        if reEditing == id { reEditing = nil }
        keyboardChanged()
    }

    /// A title took the keyboard: the Task menu acts on its task.
    func titleFocused(_ id: Int) {
        if model.focusedTask != id { model.focusedTask = id }
        DispatchQueue.main.async { [weak self] in self?.keyboardChanged() }
    }

    /// The Task menu's chords, typed in a title: they come before the menu bar, whatever its state.
    func chord(_ field: TitleField, _ id: Int, event: NSEvent? = NSApp.currentEvent) -> Bool {
        guard let event, event.type == .keyDown else { return false }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let letter = event.charactersIgnoringModifiers?.lowercased()
        switch (event.keyCode, flags) {
        case (36, .command), (76, .command):
            commitTitle(field)
            model.nextStatus([id])
        case (36, [.command, .option]), (76, [.command, .option]):
            commitTitle(field)
            model.beginStart(task: id)
        case (36, .shift), (76, .shift):
            commitTitle(field)
            editDescription(id)
        case (11, [.command, .shift]):
            commitTitle(field)
            model.toggleBacklog([id])
        case (_, [.command, .control]) where letter == "a":
            commitTitle(field)
            model.archive([id])
        case (34, .command):
            commitTitle(field)
            model.open(.task(id))
        case (51, .command):
            commitTitle(field)
            model.deleteTasks([id])
        default:
            return false
        }
        return true
    }

    /// Return, Tab, arrows, Escape: an outliner's keys in a title field.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        deleting = selector == #selector(NSResponder.deleteBackward(_:)) || selector == #selector(NSResponder.deleteForward(_:))
        if selector.breaksLine { return true }
        guard let field = control as? TitleField, let id = field.task else { return false }
        if chord(field, id) { return true }
        let flags = NSApp.currentEvent?.modifierFlags.intersection([.command, .shift, .option, .control]) ?? []
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            commitTitle(field)
            if flags.isEmpty, !field.stringValue.trimmingCharacters(in: .whitespaces).isEmpty, let added = model.addTask(after: id) {
                pendingEdit = (added.id, true)
                refresh()
            }
            return true
        case #selector(NSResponder.insertTab(_:)):
            commitTitle(field)
            editDescription(id)
            return true
        case #selector(NSResponder.insertBacktab(_:)):
            commitTitle(field)
            if let previous = neighbor(of: id, by: -1) { beginEditing(previous) }
            return true
        case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.moveDown(_:)):
            // The row above or below, selected: arrows leave the title as Escape does.
            commitTitle(field)
            select(neighbor(of: id, by: selector == #selector(NSResponder.moveUp(_:)) ? -1 : 1) ?? id)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            commitTitle(field)
            select(id)
            return true
        case #selector(NSResponder.moveLeftAndModifySelection(_:)), #selector(NSResponder.moveRightAndModifySelection(_:)):
            // ⇧← at the start of the title outdents the task, ⇧→ at its end indents it; the title stays edited.
            let left = selector == #selector(NSResponder.moveLeftAndModifySelection(_:))
            let selection = textView.selectedRange()
            guard selection.length == 0, selection.location == (left ? 0 : (textView.string as NSString).length) else { return false }
            // A held key selecting the title stops at its edge.
            guard NSApp.currentEvent?.isARepeat != true else { return true }
            commitTitle(field)
            let parent = model.taskTree.parent(of: id)
            // Moving the row ends its edit for a moment: an empty task stays until its title is edited again.
            reEditing = id
            if left { model.outdent(id) } else { model.indent(id) }
            guard model.taskTree.parent(of: id) != parent else {
                reEditing = nil
                return true
            }
            pendingEdit = (id, !left)
            pendingCaret = left ? 0 : nil
            refresh()
            return true
        default:
            return false
        }
    }

    /// The previous or next task row, across both lists.
    func neighbor(of id: Int, by offset: Int) -> Int? {
        guard let outline else { return nil }
        let start = outline.row(forItem: node(.task(id)))
        // A task this outline doesn't show has no neighbor here.
        guard start >= 0 else { return nil }
        var row = start + offset
        while row >= 0 && row < outline.numberOfRows {
            if let next = (outline.item(atRow: row) as? OutlineNode)?.task { return next }
            row += offset
        }
        return nil
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        let field = notification.object as? TitleField
        if let field { commitTitle(field) }
        let left = field?.task
        DispatchQueue.main.async { [weak self] in
            self?.keyboardChanged()
            if let left { self?.dropIfEmpty(left) }
        }
    }

    func controlTextDidBeginEditing(_ notification: Notification) {
        if let field = notification.object as? TitleField, let id = field.task, model.focusedTask != id { model.focusedTask = id }
        keyboardChanged()
    }

    private func commitTitle(_ field: TitleField) {
        guard let id = field.task, let task = model.task(id) else { return }
        let text = field.stringValue
        // Untouched, it writes nothing and shows the title as it is now.
        guard text != field.base else {
            if text != task.title { field.stringValue = task.title }
            return
        }
        field.base = text
        let split = TitleTags.split(text)
        if split.title != task.title || !split.tags.allSatisfy(task.tags.contains) { model.setTitle(id, text) }
        if !split.tags.isEmpty { field.stringValue = model.task(id)?.title ?? split.title }
    }

    /// Edits the description, the caret under `point` (a double-click on the rendered text, from its top-left), else at its end.
    func editDescription(_ id: Int, at point: CGPoint? = nil) {
        model.shownDescriptions.insert(id)
        model.editorCaret = point
        let rendered = heights[id]?.height
        model.editingDescription = id
        // The box opens as tall as the text it replaces, until the editor measures its own.
        if let rendered { model.descriptionEditorHeight = max(rendered - Space.xs - Space.md, 0) }
    }

    /// A click in a shown description selects its row and still reaches its links, checkboxes and
    /// chips; a double-click edits the description and goes no further.
    func descriptionClick(_ event: NSEvent) -> NSEvent? {
        guard let outline, let window = outline.window, event.window === window, model.modal == nil,
              event.modifierFlags.intersection([.command, .shift]).isEmpty else { return event }
        let row = outline.row(at: outline.convert(event.locationInWindow, from: nil))
        guard row >= 0, let id = task(atRow: row), model.editingDescription != id,
              let host = (outline.view(atColumn: 1, row: row, makeIfNecessary: false) as? TaskCell)?.descriptionHost,
              let hit = window.contentView?.superview?.hitTest(event.locationInWindow), hit.isDescendant(of: host) else { return event }
        // A diagram takes its own double-click: it expands (T-490); a control takes two clicks (T-573).
        if event.clickCount >= 2, hit is DiagramImageView || OwnClicks.Mark.covers(event.locationInWindow, in: window) { return event }
        guard event.clickCount >= 2 else {
            DispatchQueue.main.async { [weak self] in self?.select(id) }
            return event
        }
        if outline.selectedRowIndexes != [row] { outline.selectRowIndexes([row], byExtendingSelection: false) }
        // At the spot: the editor shows the same text in the same place, so the point finds its source (T-368).
        var point = host.convert(event.locationInWindow, from: nil)
        if !host.isFlipped { point.y = host.bounds.height - point.y }
        editDescription(id, at: CGPoint(x: point.x, y: point.y - Space.xs))
        return nil
    }

    /// In a task's window, the new subtask's card comes under its last row.
    func newSubtaskBelow(_ id: Int) -> Bool {
        guard let outline, root != nil else { return false }
        return outline.row(forItem: node(.task(id))) == outline.numberOfRows - 1
    }

    /// ↑ from a task window's new subtask: its last subtask, selected.
    func selectLast() {
        guard let outline, let id = (stride(from: outline.numberOfRows - 1, through: 0, by: -1).lazy.compactMap { self.task(atRow: $0) }).first else { return }
        select(id)
    }

    /// The task window's outline that shows a task's subtasks.
    static func scoped(_ root: Int) -> OutlineCoordinator? {
        live.compactMap(\.coordinator).first { $0.root == root && $0.outline?.window != nil }
    }
}
