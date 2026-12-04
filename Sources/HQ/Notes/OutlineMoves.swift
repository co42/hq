import AppKit
import HQKit

extension AppModel {
    func indent(_ id: Int) {
        keyMoves += 1
        let tree = taskTree
        let shown = shownBeside(id)
        if let previous = tree.neighbor(of: id, by: -1, shown: shown) { showSubtasks(previous) }
        place(tree.indent(id, shown: shown), "Indent")
    }

    func outdent(_ id: Int) {
        guard !keptInWindow(id) else { return }
        keyMoves += 1
        place(taskTree.outdent(id), "Outdent")
        keepShown(id)
    }

    func shift(_ id: Int, by offset: Int) {
        keyMoves += 1
        place(taskTree.shift(id, by: offset, shown: shownBeside(id)), offset < 0 ? "Move Up" : "Move Down")
        keepShown(id)
    }

    /// The siblings the outline showing a task shows: moves and indents step over the ones the Backlog and Done toggles or a
    /// search hide.
    func shownBeside(_ id: Int) -> (Int) -> Bool {
        guard let outline = OutlineCoordinator.owner(of: id), outline.shows(id) else { return { _ in true } }
        return { outline.shows($0) }
    }

    /// A subtask of the task whose window is open: moves keep it in that window (2026-11-10).
    func keptInWindow(_ id: Int) -> Bool {
        if case .task(let root) = modal, taskTree.parent(of: id) == root { return true }
        return false
    }

    /// A task just moved or added stays on screen: its parent shows all its subtasks when a mode would hide it.
    func keepShown(_ id: Int) {
        if let parent = taskTree.parent(of: id) { showSubtasks(parent) }
    }

    /// ⇧⌘B: every task to the backlog, or, when all are there, out of it to todo; at any level, nothing moves (T-471).
    func toggleBacklog(_ ids: [Int]) {
        let tasks = ids.compactMap { task($0) }
        guard !tasks.isEmpty else { return }
        if tasks.contains(where: { $0.status != .backlog }) {
            for task in tasks where task.status != .backlog { changeTask(task.id, "Move to Backlog") { $0.status = .backlog; $0.done = nil } }
            reselectOnUndo(ids, "Move to Backlog")
        } else {
            for task in tasks { changeTask(task.id, "Move Out of the Backlog") { $0.status = .todo } }
        }
    }

    /// A drop in the outline. False when refused.
    @discardableResult
    func drop(_ ids: [Int], into container: TaskTree.Container, at index: Int) -> Bool {
        guard let changes = taskTree.move(ids, to: container, at: index) else { return false }
        place(changes, ids.count == 1 ? "Move Task" : "Move Tasks")
        if case .task(let parent) = container { showSubtasks(parent) }
        return true
    }

    // MARK: Outline state

    func setFold(_ id: Int, _ mode: FoldMode?) {
        if fold[id] != mode { fold[id] = mode }
    }

    /// All of a task's subtasks show: one was just added, indented or dropped under it; its story's filter goes off.
    func showSubtasks(_ id: Int) {
        if fold[id] == .hidden { setFold(id, nil) }
        if let story = ([id] + taskTree.ancestors(of: id)).last, storyFilter.contains(story) { setStoryFilter(story, false) }
    }

    /// A story's filter: on, its tree shows only its Blocked and doing tasks, each one's way opened.
    func setStoryFilter(_ id: Int, _ on: Bool) {
        guard storyFilter.contains(id) != on else { return }
        if on {
            let kept = taskFlow.blockedOrDoing(under: id, in: taskTree)
            for task in [id] + kept.flatMap({ taskTree.ancestors(of: $0) }) where fold[task] == .hidden { setFold(task, nil) }
            storyFilter.insert(id)
        } else {
            storyFilter.remove(id)
        }
    }
}
