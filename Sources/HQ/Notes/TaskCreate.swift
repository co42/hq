import AppKit
import HQKit

extension AppModel {
    /// A new task note, placed by the tree. Undo moves the note to the Trash.
    @discardableResult
    func addTask(title: String, placement: TaskTree.Placement, status: TaskStatus = .todo,
                 project: String? = nil, tags: [String] = [], body: String = "", session: String? = nil, links: [URL] = [],
                 renumber: [Int: TaskTree.Placement] = [:]) -> TaskItem? {
        let split = TitleTags.split(title)
        var item = TaskItem(id: nextTaskID, title: split.title, status: status,
                            project: project, tags: tags,
                            parent: placement.parent, order: placement.order,
                            done: status == .done ? .now : nil,
                            sessions: session.map { [$0] } ?? [], created: .now, modified: .now, body: body)
        item.links = links
        apply(split.tags, to: &item)
        Self.stampDoing(&item, was: nil)
        if let vault {
            do {
                item = try vault.create(item)
            } catch {
                report { throw error }
                return nil
            }
        }
        wrote(item.path)
        place(renumber, "New Task")
        tasks.append(item)
        registerUndo("New Task") { $0.deleteTasks([item.id], action: "New Task") }
        return item
    }

    /// Return on a row: a new task below it, or its first child when it's open with children; it takes the project in
    /// effect there, written on it so it shows.
    @discardableResult
    func addTask(after id: Int, title: String = "") -> TaskItem? {
        let tree = taskTree
        let open = !tree.children(of: id).isEmpty && fold[id] != .hidden
        guard let (placement, renumber) = tree.placeNew(after: id, asFirstChild: open) else { return nil }
        if open { showSubtasks(id) } else if let parent = tree.parent(of: id) { showSubtasks(parent) }
        return addTask(title: title, placement: placement, project: project(ofTask: id), renumber: renumber)
    }

    /// New Task…: a top-level task first in the list, todo or in the backlog.
    @discardableResult
    func addTask(status: TaskStatus, title: String, body: String = "", session: String? = nil, project: String? = nil,
                 links: [URL] = []) -> TaskItem? {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty,
              let (placement, renumber) = taskTree.placeNew(in: .top, at: 0) else { return nil }
        return addTask(title: title, placement: placement, status: status, project: project, body: body, session: session, links: links,
                       renumber: renumber)
    }

    /// Add Subtask: the last child, the parent opened, in the parent's project.
    @discardableResult
    func addSubtask(to id: Int, title: String = "") -> TaskItem? {
        guard let (placement, renumber) = taskTree.placeNew(in: .task(id)) else { return nil }
        showSubtasks(id)
        return addTask(title: title, placement: placement, project: project(ofTask: id), renumber: renumber)
    }

    /// The title as typed: `#word` sets the status or the project it names, else becomes a tag.
    func setTitle(_ id: Int, _ text: String) {
        let split = TitleTags.split(text)
        changeTask(id, "Rename Task") { task in
            task.title = split.title
            apply(split.tags, to: &task)
        }
    }

    /// `#words` typed in a title, applied to the task.
    private func apply(_ words: [String], to task: inout TaskItem) {
        for word in words {
            switch titleWord(word) {
            case .status(let status):
                guard task.status != status else { continue }
                task.status = status
                task.done = status == .done ? .now : nil
            case .project(let project): task.project = project
            case .tag(let tag): if !task.tags.contains(tag) { task.tags.append(tag) }
            }
        }
    }
}

extension AppModel {
    /// File › New Task… (⌘N, ⌥⌘N for a backlog task): its own small sheet, over what's open (T-332).
    func beginTask(_ status: TaskStatus) {
        if case .newTask = modal { return }
        showWindow()
        open(.newTask(status), push: modal != nil)
    }

    /// A task New Task… added: Tasks unfolds and its row is selected, so the user sees where it went; a backlog task while
    /// the backlog is hidden only rolls the Backlog toggle's count.
    func show(newTask id: Int) {
        folded.remove(.tasks)
        if task(id).map({ !taskShow.hides($0.status, openBelow: false) }) ?? false { outlineFocus = .row(id) }
    }
}
