import AppKit
import HQKit
import SwiftUI

extension OutlineCoordinator {
    // MARK: Clicks and keys

    @objc func doubleClicked(_ sender: NSTableView) {
        guard let id = task(atRow: sender.clickedRow) else { return }
        model.open(.task(id), push: root != nil)
    }

    func keyboardChanged() {
        guard let outline, let window = outline.window else { return }
        let responder = window.firstResponder
        // The outline's rows, or a title's field editor: not a description's editor, which keeps its text keys.
        let keyboard: OutlineKeyboard = if responder === outline { .rows }
            else if (responder as? NSTextView)?.editedTitle != nil { .title }
            else { .none }
        // A task's window keeps the page's keyboard state.
        if root == nil, model.outlineKeyboard != keyboard { model.outlineKeyboard = keyboard }
        // A selected card's ring is the accent only while the rows have the keyboard.
        outline.placeCards()
    }

    /// Keys on selected rows, DESIGN.md §7. Return and Tab never reach the table, which would edit a title.
    func key(_ event: NSEvent) -> Bool {
        let ids = selectedIDs
        let flags = event.chordFlags
        let letter = event.charactersIgnoringModifiers?.lowercased()
        let newTask = letter == "n" && flags.subtracting(.shift).isEmpty
        guard let first = ids.first, let last = ids.last, let focused = focusedID else {
            guard root == nil else { return false }
            if newTask { model.beginTask(.todo) }
            return newTask
        }
        if let chord = TaskChord(event) {
            run(chord, on: ids, focused: focused)
            return true
        }
        // B, ⇧B and A on one task only; the one-task keys act on the focus (2026-11-20, T-568).
        let one = ids.count == 1
        switch (event.keyCode, flags) {
        case (_, []) where event.isReturn: beginEditing(focused)
        case (_, _) where event.isReturn: break
        case (KeyCode.tab, []) where root != nil, (KeyCode.tab, .shift) where root != nil: return false
        case (KeyCode.tab, []), (KeyCode.tab, .shift): leaveSection(by: flags.contains(.shift) ? -1 : 1)
        case (KeyCode.tab, _): break
        // A held key moves among siblings only: it never indents, outdents or leaves the parent.
        case (KeyCode.right, .shift): if !event.isARepeat { model.indentTasks(ids) }
        case (KeyCode.left, .shift): if !event.isARepeat { model.outdentTasks(ids) }
        case (KeyCode.up, .shift): model.shiftTasks(ids, by: -1, leavingParent: !event.isARepeat)
        case (KeyCode.down, .shift): model.shiftTasks(ids, by: 1, leavingParent: !event.isARepeat)
        // Among several kept, the arrows move the focus and the selection stays.
        case (KeyCode.up, []) where focus != nil: moveFocus(by: -1)
        case (KeyCode.down, []) where focus != nil: moveFocus(by: 1)
        case (_, []) where letter == "x": toggleKept()
        // ↓ on a task window's last subtask: its new subtask's card.
        case (KeyCode.down, []) where newSubtaskBelow(last):
            outline?.deselectAll(nil)
            if let root { model.newSubtaskFocus = root }
        case (KeyCode.left, []), (KeyCode.left, .option): foldLeft(ids, deep: flags == .option)
        case (KeyCode.right, []), (KeyCode.right, .option): foldRight(ids, deep: flags == .option)
        case (KeyCode.space, []): run(.open, on: ids, focused: focused)
        // Escape goes back to one task, then unselects.
        case (KeyCode.escape, []): if focus != nil { backToOne() } else { outline?.deselectAll(nil) }
        case (KeyCode.delete, []), (KeyCode.forwardDelete, []): run(.delete, on: ids, focused: focused)
        // B blocks or unblocks, ⇧B asks what blocks it, A what it comes after: by the letter, whatever the layout.
        case (_, []) where !one && (letter == "b" || letter == "a"), (_, .shift) where !one && letter == "b": break
        case (_, []) where letter == "b":
            if model.task(first)?.blocked == true { model.unblock(first) } else if model.task(first)?.status != .done { showHoldPicker(first, .block) }
        case (_, .shift) where letter == "b": if model.task(first)?.status != .done { showHoldPicker(first, .blockedBy) }
        case (_, []) where letter == "a": if model.task(first)?.status != .done { showHoldPicker(first, .after) }
        default:
            guard newTask else { return false }
            let added = flags.contains(.shift) ? model.addSubtask(to: focused) : model.addTask(after: last)
            guard let added else { break }
            pendingEdit = (added.id, true)
            refresh()
        }
        return true
    }

    /// A Task menu chord on the selected rows, or on the task whose title is edited. In a task's window it acts on the
    /// subtasks, not the window's task, and a subtask opens over the window: Back returns.
    func run(_ chord: TaskChord, on ids: [Int], focused: Int, inTitle: Bool = false) {
        switch chord {
        case .nextStatus: model.nextStatus(ids)
        case .startSession: model.beginStart(task: focused)
        case .description: if inTitle { editDescription(focused) } else { model.toggleDescriptions(ids) }
        case .backlog: model.toggleBacklog(ids)
        case .archive: model.archive(ids)
        case .open: model.open(.task(focused), push: root != nil)
        case .delete: model.deleteTasks(ids)
        }
    }

    // MARK: Folding

    /// Hides or shows tasks' subtasks; `deep`, every task under them too. A selected subtask that goes gives the
    /// selection to the task that hid it.
    func fold(_ ids: [Int], _ mode: FoldMode, deep: Bool = false) {
        let tree = model.taskTree
        let targets = deep ? ids.flatMap { tree.subtree(of: $0) }.filter { !tree.children(of: $0).isEmpty } : ids.filter(snapshot.foldable.contains)
        let change = targets.filter { (model.settings.fold[$0] ?? .all) != mode }
        guard !change.isEmpty else { return }
        changeRows(hiding: change) { for id in change { model.setFold(id, mode) } }
    }

    /// The chevron: its subtasks shown or hidden (2026-11-12).
    func toggleFold(_ id: Int) {
        fold([id], snapshot.expandable.contains(id) ? .hidden : .all)
    }

    /// A story's filter button: on, only its Blocked and doing tasks show (2026-11-12).
    func toggleFilter(_ id: Int) {
        let on = !model.settings.storyFilter.contains(id)
        changeRows(hiding: [id]) { model.setStoryFilter(id, on) }
    }

    /// Rows change as `change` says; a selected task that goes gives the selection to the one in `hiding` above it.
    private func changeRows(hiding: [Int], _ change: () -> Void) {
        let selected = selectedIDs
        let keyboard = outlineHasResponder
        change()
        refresh()
        guard let hidden = selected.first(where: { row(of: $0) < 0 }),
              let holder = model.taskTree.ancestors(of: hidden).first(where: hiding.contains) else { return }
        select([holder], keyboard: keyboard)
    }

    /// ←: hides the selected tasks' subtasks; on one that shows none, or has none, its parent takes the selection.
    private func foldLeft(_ ids: [Int], deep: Bool) {
        if deep { return fold(ids, .hidden, deep: true) }
        let open = ids.filter(snapshot.expandable.contains)
        if !open.isEmpty { return fold(open, .hidden) }
        guard ids.count == 1, focus == nil, let parent = model.taskTree.parent(of: ids[0]), row(of: parent) >= 0 else { return }
        select([parent])
    }

    /// →: shows the selected tasks' subtasks; on one that shows them, its first subtask takes the selection.
    private func foldRight(_ ids: [Int], deep: Bool) {
        if deep { return fold(ids, .all, deep: true) }
        let shut = ids.filter { snapshot.foldable.contains($0) && !snapshot.expandable.contains($0) }
        if !shut.isEmpty { return fold(shut, .all) }
        guard ids.count == 1, focus == nil, case .task(let first)? = snapshot.children(of: .task(ids[0])).first else { return }
        select([first])
    }

    /// Tab and ⇧Tab on rows: the next section takes the keyboard; the rows unselect, kept aside for when Tab comes back.
    private func leaveSection(by offset: Int) {
        let ids = selectedIDs, kept = focus
        guard model.moveSection(from: .tasks, by: offset) != .tasks else { return }
        if root == nil { model.parkedTasks = (ids, kept) }
        outline?.deselectAll(nil)
    }

    func menu(forRow row: Int) -> NSMenu? {
        guard let outline, row >= 0, let id = task(atRow: row) else { return nil }
        if !outline.selectedRowIndexes.contains(row) { outline.selectRowIndexes([row], byExtendingSelection: false) }
        let selected = outline.selectedRowIndexes.compactMap { task(atRow: $0) }
        return NSHostingMenu(rootView: TaskMenu(ids: selected.count > 1 ? selected : [id]).environment(model))
    }
}
