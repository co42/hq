import AppKit
import HQKit
import SwiftUI

extension OutlineCoordinator {
    // MARK: Focus

    /// The selection before an update: its tasks, the tasks around it nearest first, and whether the outline had the keyboard.
    struct Selection {
        var ids: [Int]
        var around: [Int]
        var keyboard: Bool
    }

    /// A task's row, -1 when the list shows none.
    func row(of id: Int) -> Int { snapshot.index[.task(id)] ?? -1 }

    /// The task has a row here.
    func shows(_ id: Int) -> Bool { row(of: id) >= 0 }

    func task(atRow row: Int) -> Int? { snapshot.row(at: row)?.task }

    /// A row's depth: 0 for a top-level task, -1 for the header and loading rows.
    func depth(ofRow row: Int) -> Int { task(atRow: row).flatMap { plan.depth[$0] } ?? -1 }

    var selectedIDs: [Int] { outline?.selectedRowIndexes.compactMap { task(atRow: $0) } ?? [] }

    /// The task the one-task keys act on: the focus, else the selected row.
    var focusedID: Int? { focus ?? selectedIDs.first }

    /// The page's Task menu acts on the focused task.
    func noteFocus() {
        guard root == nil, let outline else { return }
        let id = focus ?? task(atRow: outline.selectedRow)
        if model.focusedTask != id { model.focusedTask = id }
    }

    /// A click on a row, once AppKit is done with it: among several selected, the task it hit takes the focus; one
    /// selected, there is none.
    func clicked(_ row: Int, adding: Bool) {
        guard let outline, row >= 0, let id = task(atRow: row) else { return }
        let next = outline.selectedRowIndexes.count > 1 ? id : nil
        guard next != focus else { return }
        focus = next
        noteFocus()
        outline.placeCards()
    }

    /// X: the focused task joins the selection or leaves it. On a lone selected task it starts keeping it; the last one
    /// kept leaving goes back to one task, never to none.
    func toggleKept() {
        guard let outline, let id = focusedID, case let row = row(of: id), row >= 0 else { return }
        let rows = outline.selectedRowIndexes
        holdingFocus = true
        defer { holdingFocus = false }
        if focus == nil {
            focus = id
        } else if !rows.contains(row) {
            outline.selectRowIndexes([row], byExtendingSelection: true)
        } else if rows.count > 1 {
            outline.deselectRow(row)
        } else {
            focus = nil
        }
        noteFocus()
        outline.placeCards()
    }

    /// ↑ ↓ while several are kept: the focus moves to the task above or below; the selection stays.
    func moveFocus(by offset: Int) {
        guard let outline, let id = focus, case var row = row(of: id), row >= 0 else { return }
        repeat { row += offset } while row >= 0 && row < outline.numberOfRows && task(atRow: row) == nil
        guard row >= 0, row < outline.numberOfRows, let next = task(atRow: row) else { return }
        focus = next
        outline.scrollRowToVisible(row)
        noteFocus()
        outline.placeCards()
    }

    /// After an update rebuilt the selection: the focus stays while it shows and something is selected.
    func settleFocus() {
        guard let outline else { return }
        let rows = outline.selectedRowIndexes
        let next: Int? = if rows.isEmpty { nil }
            else if let focus, row(of: focus) >= 0 { focus }
            else { rows.count > 1 ? task(atRow: outline.selectedRow) : nil }
        guard next != focus else { return }
        focus = next
        noteFocus()
        outline.placeCards()
    }

    /// Escape among several: the focused task alone, selected.
    func backToOne() {
        guard let outline, let id = focus else { return }
        focus = nil
        select(id)
        noteFocus()
        outline.placeCards()
    }

    var outlineHasResponder: Bool {
        guard let outline, let responder = outline.window?.firstResponder as? NSView else { return false }
        return responder.isDescendant(of: outline)
    }

    /// Tab brought the keyboard to Tasks: a responder that kept it is a defect, logged.
    func tookKeyboard() {
        guard let outline, !outlineHasResponder else { return }
        AppLog.write("outline: Tab into Tasks left the keyboard on \(outline.window?.firstResponder.map { String(describing: type(of: $0)) } ?? "nothing")", to: "outline.log")
    }

    func captureSelection() -> Selection? {
        guard let outline, let first = outline.selectedRowIndexes.first, let last = outline.selectedRowIndexes.last else { return nil }
        let ids = selectedIDs
        guard !ids.isEmpty else { return nil }
        func near(_ rows: some Sequence<Int>) -> [Int] {
            Array(rows.lazy.compactMap { self.task(atRow: $0) }.filter { !ids.contains($0) }.prefix(30))
        }
        let above = near(stride(from: first - 1, through: 0, by: -1))
        let below = near(stride(from: last + 1, to: outline.numberOfRows, by: 1))
        return Selection(ids: ids, around: above + below, keyboard: outlineHasResponder)
    }

    /// Selected tasks stay selected while they show; when none does (a toggle hides it, 2026-11-16), the nearest task above
    /// takes the selection, else the one below. The keyboard stays in the outline.
    func restore(_ selection: Selection) {
        guard let outline else { return }
        let kept = selection.ids.filter { row(of: $0) >= 0 }
        var target = kept
        if target.isEmpty {
            target = selection.around.first { row(of: $0) >= 0 }.map { [$0] } ?? []
        }
        let rows = IndexSet(target.map(row(of:)).filter { $0 >= 0 })
        if rows != outline.selectedRowIndexes { outline.selectRowIndexes(rows, byExtendingSelection: false) }
        guard selection.keyboard else { return }
        if let first = rows.first, kept.isEmpty { outline.scrollRowToVisible(first) }
        // The selection moved to another task: the keyboard goes to the rows, out of any title that kept it.
        if kept.isEmpty || !outlineHasResponder { outline.window?.makeFirstResponder(outline) }
    }

    /// Selects tasks' rows, with the keyboard; `focus`, the one the keys act on, when it shows.
    func select(_ ids: [Int], focus kept: Int? = nil) {
        guard let outline else { return }
        let rows = IndexSet(ids.map(row(of:)).filter { $0 >= 0 })
        guard let first = rows.first else { return }
        outline.selectRowIndexes(rows, byExtendingSelection: false)
        if let kept, row(of: kept) >= 0, kept != focus {
            focus = kept
            noteFocus()
            outline.placeCards()
        }
        outline.scrollRowToVisible(first)
        if outline.window?.firstResponder !== outline { outline.window?.makeFirstResponder(outline) }
    }

    /// Selects a task's row; with the keyboard, the outline takes it.
    /// A task anywhere in the list, brought into view and selected: its parents unfold, Tasks shows, and a toggle that hides
    /// it turns on.
    func reveal(_ id: Int) {
        // In a task's window: one of its subtasks selected there, any other task's window opened over it.
        if root != nil {
            if row(of: id) >= 0 { select(id) } else { model.open(.task(id), push: true) }
            return
        }
        model.folded.remove(.tasks)
        // Hidden by a toggle, under a folded task or by its story's filter: those show it.
        for hidden in [id] + model.taskTree.ancestors(of: id) {
            switch model.task(hidden)?.status {
            case .backlog: model.showBacklog = true
            case .done where !model.openBelow().contains(hidden): model.showDone = true
            default: break
            }
        }
        // Hidden under a folded task or by its story's filter: those show it.
        if !OutlineSnapshot.make(model).children.values.contains(where: { $0.contains(.task(id)) }) {
            let ancestors = model.taskTree.ancestors(of: id)
            for ancestor in ancestors where model.fold[ancestor] == .hidden { model.setFold(ancestor, nil) }
            if let story = ancestors.last { model.setStoryFilter(story, false) }
        }
        refresh()
        DispatchQueue.main.async { [weak self] in self?.select(id) }
    }

    func select(_ id: Int, keyboard: Bool = true) {
        guard let outline else { return }
        let row = row(of: id)
        guard row >= 0 else { return }
        if outline.selectedRowIndexes != [row] { outline.selectRowIndexes([row], byExtendingSelection: false) }
        outline.scrollRowToVisible(row)
        if keyboard, outline.window?.firstResponder !== outline { outline.window?.makeFirstResponder(outline) }
    }

    /// A request from the description's editor.
    func take(_ focus: OutlineFocus) {
        switch focus {
        case .row(let id):
            select(id)
            dropIfEmpty(id)
        case .rows(let ids):
            select(ids)
        case .title(let id, let offset):
            if let target = offset == 0 ? id : neighbor(of: id, by: offset) { beginEditing(target) } else { select(id) }
            if offset != 0 { dropIfEmpty(id) }
        case .left(let id):
            dropIfEmpty(id)
        }
    }

    /// A task left with nothing in it is deleted, unless its title or description is being edited
    /// or its modal is open. Its row's selection goes to the task above.
    func dropIfEmpty(_ id: Int) {
        guard model.isEmptyTask(id), model.editingDescription != id, editingTitle != id, reEditing != id, model.modal != .task(id) else { return }
        model.deleteTasks([id])
        refresh()
    }

    /// The task whose title has the keyboard.
    var editingTitle: Int? {
        (outline?.window?.firstResponder as? NSTextView)?.editedTitle?.task
    }
}
