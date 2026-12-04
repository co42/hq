import AppKit
import HQKit

extension AppModel {
    /// One Undo step with what it takes along: a task turning doing takes its backlog parents to todo (T-471).
    func setStatus(_ id: Int, _ status: TaskStatus) {
        let action = status == .done ? "Mark Done" : "Move to \(status.title)"
        guard let was = task(id)?.status, was != status else { return }
        changeTask(id, action) { $0.set(status: status) }
        reselectOnUndo([id], action)
        backlogParentsFollow(id, was: was, action)
    }

    /// A task that turned doing takes its backlog parents to todo, in the same Undo step (T-471): from a menu, a key, a
    /// title's `#doing` or a new task.
    func backlogParentsFollow(_ id: Int, was: TaskStatus?, _ action: String) {
        guard was != .doing, task(id)?.status == .doing else { return }
        for parent in TaskStatus.backlogAncestors(of: id, parent: { self.task($0)?.parent }, status: { self.task($0)?.status }) {
            changeTask(parent, action) { $0.set(status: .todo) }
        }
    }

    /// A selected task a change of status hides (the Backlog or Done toggle off) leaves at once; Undo brings it back
    /// selected (2026-11-16, T-471). Registered after the change, so it runs once the change is undone.
    func reselectOnUndo(_ ids: [Int], _ action: String) {
        guard ids.contains(where: selectedTasks.contains) else { return }
        let selected = selectedTasks
        registerUndo(action) { model in model.outlineFocus = selected.count > 1 ? .rows(selected) : .row(selected[0]) }
    }

    /// ⌘Return and ⌘-click on the glyph: the next status, from Done back to Todo; a backlog task's goes to Todo.
    func nextStatus(_ ids: [Int]) {
        for id in ids {
            guard let status = task(id)?.status else { continue }
            setStatus(id, status.next)
        }
    }

    /// Mark Done: done, or back to what it was (todo when unknown).
    func toggleDone(_ id: Int) {
        guard let task = task(id) else { return }
        setStatus(id, task.status == .done ? (doneBefore[id] ?? .todo) : .done)
        if task.status != .done { doneBefore[id] = task.status }
    }
}
