import AppKit
import HQKit

extension AppModel {
    // MARK: Editing tasks

    /// Applies an edit to any number of tasks as one Undo step named after it (`edit`); `undoable: false`, a repair HQ makes
    /// on its own, out of Undo. The notes that changed are written.
    func editTasks(_ action: String, undoable: Bool = true, _ change: (inout [Int: TaskItem]) -> Void) {
        edit(\.tasks, action, undoable: undoable, change)
    }

    func changeTask(_ id: Int, _ action: String, _ change: (inout TaskItem) -> Void) { edit(\.tasks, id, action, change) }

    /// Writes the placements a tree operation returned.
    func place(_ changes: [Int: TaskTree.Placement]?, _ action: String) {
        guard let changes, !changes.isEmpty else { return }
        editTasks(action) { tasks in
            for (id, placement) in changes {
                tasks[id]?.parent = placement.parent
                tasks[id]?.order = placement.order
            }
        }
    }

    /// A new task's id: above every id a task, file or artifact still names (a link, Blocked By, After), so a deleted
    /// task's links never pass to a new one.
    var nextTaskID: Int {
        let named = tasks.flatMap { [$0.id] + $0.related + $0.blockedBy + $0.after } + files.flatMap(\.tasks) + artifacts.flatMap(\.tasks)
        // An archived key is never given again (T-471).
        // Nor a deleted one, even when nothing names it any more (T-516).
        return max(named.max() ?? 0, archivedHighestKey, givenHighestKey) + 1
    }

    /// The highest key HQ has seen on a task: a new task's key is above it, so a deleted one's never comes back (T-516).
    var givenHighestKey: Int {
        get { Prefs.givenHighestKey.value }
        set { if newValue > givenHighestKey { Prefs.givenHighestKey.value = newValue } }
    }
}
