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
        guard let outline = OutlineCoordinator.owner(of: id), outline.shows(id) else { return { _ in true } } // lint: ok the outline view's registry, until its commands take one route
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
            for task in tasks where task.status != .backlog { changeTask(task.id, "Move to Backlog") { $0.set(status: .backlog) } }
            reselectOnUndo(ids, "Move to Backlog")
        } else {
            for task in tasks { changeTask(task.id, "Move Out of the Backlog") { $0.set(status: .todo) } }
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
        if settings.fold[id] != mode { settings.fold[id] = mode }
    }

    /// All of a task's subtasks show: one was just added, indented or dropped under it; its story's filter goes off.
    func showSubtasks(_ id: Int) {
        if settings.fold[id] == .hidden { setFold(id, nil) }
        if let story = ([id] + taskTree.ancestors(of: id)).last, settings.storyFilter.contains(story) { setStoryFilter(story, false) }
    }

    /// A story's filter: on, its tree shows only its Blocked and doing tasks, each one's way opened.
    func setStoryFilter(_ id: Int, _ on: Bool) {
        guard settings.storyFilter.contains(id) != on else { return }
        if on {
            let kept = taskFlow.blockedOrDoing(under: id, in: taskTree)
            for task in [id] + kept.flatMap({ taskTree.ancestors(of: $0) }) where settings.fold[task] == .hidden { setFold(task, nil) }
            settings.storyFilter.insert(id)
        } else {
            settings.storyFilter.remove(id)
        }
    }
}

extension AppModel {
    /// Several tasks done; when all are done already, not done.
    func markDone(_ ids: [Int]) {
        let allDone = ids.allSatisfy { task($0)?.status == .done }
        for id in ids where (task(id)?.status == .done) == allDone { toggleDone(id) }
    }

    /// The tasks among `ids` whose parent isn't among them: they carry the others.
    private func outermost(_ ids: [Int]) -> [Int] {
        let tree = taskTree
        return ids.filter { id in !ids.contains { $0 != id && tree.subtree(of: $0).contains(id) } }
    }

    /// Tab on rows: each under its previous sibling, in order, so a run of siblings nests together.
    func indentTasks(_ ids: [Int]) {
        for id in outermost(ids) { indent(id) }
    }

    /// ⇧Tab on rows: each out one level, last first, so siblings keep their order.
    func outdentTasks(_ ids: [Int]) {
        for id in outermost(ids).reversed() { outdent(id) }
    }

    /// ⇧↑ ⇧↓ on rows: each one place among its siblings, past the first or last out one level;
    /// a run stops whole at the end of its list.
    /// Past the first or last sibling a task goes out one level, unless `leavingParent` is false.
    func shiftTasks(_ ids: [Int], by offset: Int, leavingParent: Bool = true) {
        let moving = outermost(ids)
        var stuck = Set<Int>()
        for id in offset < 0 ? moving : moving.reversed() {
            let tree = taskTree
            guard let container = tree.container(of: id) else { continue }
            let atTop = container == .top
            let next = tree.neighbor(of: id, by: offset, shown: shownBeside(id))
            let blocked = next.map(stuck.contains) ?? (atTop || !leavingParent || keptInWindow(id))
            guard !blocked else {
                stuck.insert(id)
                continue
            }
            shift(id, by: offset)
        }
    }

    /// ⇧Return on rows: shows every description, or hides them when the first is shown.
    func toggleDescriptions(_ ids: [Int]) {
        guard let first = ids.first else { return }
        let show = !descriptionShownInOutline(first)
        for id in ids where descriptionShownInOutline(id) != show { toggleDescription(id) }
    }

    /// No title, description, subtasks or outputs: leaving it deletes it.
    func isEmptyTask(_ id: Int) -> Bool {
        guard let task = task(id) else { return false }
        return task.title.trimmingCharacters(in: .whitespaces).isEmpty && task.tags.isEmpty
            && task.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && taskTree.children(of: id).isEmpty && outputs(ofTask: id).isEmpty
    }

    /// Shown one by one.
    func descriptionShownInOutline(_ id: Int) -> Bool { shownDescriptions.contains(id) }

    /// Shows or hides one description.
    func toggleDescription(_ id: Int) {
        if shownDescriptions.remove(id) != nil {
            if editingDescription == id { editingDescription = nil }
        } else {
            shownDescriptions.insert(id)
        }
    }
}
