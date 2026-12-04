import AppKit
import HQKit
import SwiftUI

/// Tasks and the Backlog as one view-based `NSTableView` of flat rows (DESIGN.md §7), with no scroll view of its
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
        // The page's: gone from the window, its rows and titles have the keyboard no more (T-1140).
        if root == nil { container.outline.onLeave = { [weak model] in model?.outlineKeyboard = .none } }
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
