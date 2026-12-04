import AppKit
import HQKit
import SwiftUI

/// Tasks and the Backlog as one view-based `NSOutlineView` (DESIGN.md §7), with no scroll view of its
/// own: it sits in the page's. Edited like a markdown todo file; rows drag between and into each other.
struct TaskOutline: View {
    let width: CGFloat
    /// In a task's window: that task's subtasks, as the list shows them (2026-11-10). Nil: Tasks and the Backlog.
    var root: Int?
    @State private var rows = OutlineRows()

    // The rows' height is an input: SwiftUI lays the page out again whenever it changes.
    var body: some View {
        OutlineHost(width: width, root: root, rows: rows, height: rows.height)
    }
}

/// The height of an outline's rows, as AppKit last laid them out.
@Observable final class OutlineRows {
    var height: CGFloat = Metric.outlineHeader * 2
}

private struct OutlineHost: NSViewRepresentable {
    let width: CGFloat
    var root: Int?
    let rows: OutlineRows
    let height: CGFloat
    @Environment(AppModel.self) private var model

    func makeCoordinator() -> OutlineCoordinator { OutlineCoordinator(model: model, root: root) }

    func makeNSView(context: Context) -> OutlineContainer {
        let container = OutlineContainer(coordinator: context.coordinator)
        context.coordinator.container = container
        container.onRows = { [weak coordinator = context.coordinator] in coordinator?.reportHeight() }
        context.coordinator.onHeight = { [rows] value in if rows.height != value { rows.height = value } }
        context.coordinator.refresh()
        return container
    }

    func updateNSView(_ container: OutlineContainer, context: Context) {
        context.coordinator.model = model
        // A row's menu acts through the outline that shows it: the task's window's over the page's.
        model.showLinkPicker = { id in OutlineCoordinator.owner(of: id)?.showLinkPicker(id) }
        model.showHoldPicker = { id, kind in OutlineCoordinator.owner(of: id)?.showHoldPicker(id, kind) }
        model.showNewProject = { ids in ids.first.flatMap(OutlineCoordinator.owner(of:))?.showNewProject(ids) }
        model.foldTasks = { [weak model] ids, mode in
            if let coordinator = ids.first.flatMap(OutlineCoordinator.owner(of:)) { coordinator.fold(ids, mode) } else { for id in ids { model?.setFold(id, mode) } }
        }
        model.filterStory = { [weak model] id in
            if let coordinator = OutlineCoordinator.owner(of: id) { coordinator.toggleFilter(id) }
            else if let model { model.setStoryFilter(id, !model.storyFilter.contains(id)) }
        }
        // Read what the outline shows, so SwiftUI calls this again when it changes.
        _ = (model.tasks, model.sessions, model.search, model.taskSearch, model.showBacklog, model.showDone, model.shownDescriptions,
             model.folded, model.fold, model.storyFilter, model.editingDescription, model.descriptionEditorHeight, model.seen,
             model.github, model.files, model.artifacts, model.outlineFocus, model.today, model.labelColors,
             model.sectionFocus, model.selectedSection, model.notices.count, // notices: reminders' marks on rows (T-311)
             model.slackMessages, model.vaultLoading)
        context.coordinator.width = width
        context.coordinator.update()
    }

    /// The width proposed: a task's window measures it to set `width`, which answered alone would never shrink (T-779).
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: OutlineContainer, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? width, height: max(height, nsView.contentHeight))
    }
}

// MARK: Nodes

/// What in the outline has the keyboard.
enum OutlineKeyboard {
    case none, rows, title
}

/// A request for the outline's keyboard, from outside its coordinator.
enum OutlineFocus: Equatable {
    /// The task's row, selected.
    case row(Int)
    /// Several tasks' rows, selected: Undo brings back the selection it changed.
    case rows([Int])
    /// The title of the task, or of the task `by` rows away.
    case title(Int, by: Int)
    /// The keyboard left the task's description for elsewhere.
    case left(Int)

    var task: Int {
        switch self {
        case .row(let id), .title(let id, _), .left(let id): id
        case .rows(let ids): ids.first ?? 0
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
