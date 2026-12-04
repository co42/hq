import AppKit
import HQKit

extension AppModel {
    // MARK: Editing tasks

    /// Applies an edit to any number of tasks as one Undo step named after it. The notes that
    /// changed are written; Claude's edits (through the socket) mark the tasks new.
    func editTasks(_ action: String, _ edit: (inout [Int: TaskItem]) -> Void) {
        var byID = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let before = byID
        edit(&byID)
        // Per task, the fields this edit changed and their old values: Undo puts back those only, never what a session
        // or Obsidian changed since.
        var changes: [(old: TaskItem, fields: [TaskItem.Field])] = []
        var next = tasks
        for index in next.indices {
            guard var edited = byID[next[index].id], let old = before[next[index].id] else { continue }
            Self.stampDoing(&edited, was: old)
            var fields = TaskItem.noteFields.filter { $0.differs(old, edited) }
            guard !fields.isEmpty else { continue }
            // Parent and order are one place: Undo puts both.
            let place: Set = ["parent", "order"]
            if fields.contains(where: { place.contains($0.name) }) {
                fields = TaskItem.noteFields.filter { place.contains($0.name) || fields.map(\.name).contains($0.name) }
            }
            changes.append((old, fields))
            var changed = edited
            changed.modified = .now
            next[index] = changed
        }
        guard !changes.isEmpty else { return }
        tasks = next
        registerUndo(action) { model in
            model.editTasks(action) { tasks in
                for change in changes {
                    guard var task = tasks[change.old.id] else { continue }
                    for field in change.fields { field.copy(&task, change.old) }
                    tasks[change.old.id] = task
                }
            }
        }
    }

    /// A task moving to doing takes the time, unless the edit sets it (Undo); one leaving doing drops it (T-934).
    nonisolated static func stampDoing(_ task: inout TaskItem, was old: TaskItem?) {
        if task.status != .doing {
            task.doing = nil
        } else if old?.status != .doing, task.doing == old?.doing {
            task.doing = .now
        }
    }

    func changeTask(_ id: Int, _ action: String, _ change: (inout TaskItem) -> Void) {
        editTasks(action) { tasks in
            guard var task = tasks[id] else { return }
            change(&task)
            tasks[id] = task
        }
    }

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
        get { Prefs.defaults.integer(forKey: "tasks.highestKey") }
        set { if newValue > givenHighestKey { Prefs.defaults.set(newValue, forKey: "tasks.highestKey") } }
    }
}
