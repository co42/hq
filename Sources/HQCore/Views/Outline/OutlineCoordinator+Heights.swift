import AppKit
import HQKit
import SwiftUI

extension OutlineCoordinator {
    // MARK: Descriptions

    func descriptionShown(_ id: Int) -> Bool {
        model.descriptionShownInOutline(id) || model.editingDescription == id
    }

    /// Space above a task's card: from the row before, the trays that close and its own tray's padding.
    func gap(of id: Int) -> CGFloat { plan.gaps[id] ?? 0 }

    /// The plan again, after the rows or what's open changed; rows whose height changed are measured again.
    func replan() {
        let next = OutlinePlan(snapshot)
        guard next != plan else { return }
        plan = next
        remeasure = true
    }

    /// The task card's height under its gap: what TaskCell stacks in it (a header, or a line and a Blocked reason), and its
    /// description when shown.
    func height(of id: Int) -> CGFloat {
        let shown = descriptionShown(id)
        let line = TaskCell.stack(model, id, size: size(of: id), description: shown).height
        guard shown else { return line }
        let task = model.task(id)
        let editing = model.editingDescription == id
        var hasher = Hasher()
        hasher.combine(task?.body)
        hasher.combine(editing)
        hasher.combine(model.outputs(ofTask: id))
        hasher.combine(width)
        let key = hasher.finalize()
        if let cached = heights[id], cached.key == key { return line + cached.height }
        // The card's width, less its padding and the face and glyph before the lines under the first.
        let edges = plan.card(of: id)
        let available = width - edges.left - edges.right - 2 * Metric.cardPadding - TaskCell.titleX(size(of: id))
        // Editing, the box grows with its text: never cached.
        if editing { return line + model.descriptionEditorBox + Space.xs + Space.md }
        let height = DescriptionBlock.measure(model: model, id: id, width: max(available, Metric.titleMinimum))
        heights[id] = (key, height)
        return line + height
    }

    /// The end columns a task shares with its siblings shown, so theirs line up: a progress column when one has subtasks
    /// (a header's progress is on its second line), a blocked column when one has a blocked task under it or is blocked.
    func columns(of id: Int) -> TaskCell.Columns {
        if columnsCache.version != model.tasksVersion { columnsCache = (model.tasksVersion, [:]) }
        let tree = model.taskTree
        let parent = tree.parent(of: id)
        let key = size(of: id) == .root ? -1 : parent ?? -1
        if let cached = columnsCache.columns[key] { return cached }
        let flow = model.taskFlow
        let siblings = (key == -1 ? snapshot.rows.compactMap(\.task).filter { size(of: $0) == .root } : tree.children(of: key)).filter { row(of: $0) >= 0 }
        var columns = TaskCell.Columns()
        for sibling in siblings {
            if key != -1, !columns.meter, !tree.children(of: sibling).isEmpty, flow.tally(of: sibling).total > 0 { columns.meter = true }
            if !columns.blocked, !flow.openBlockers(sibling).isEmpty || (key != -1 && !flow.blocked(under: sibling).isEmpty) { columns.blocked = true }
            if columns.blocked, columns.meter || key == -1 { break }
        }
        columnsCache.columns[key] = columns
        return columns
    }

    /// The tasks blocked under a task, in a menu under its count: a pick shows it, selected, its parents open.
    func showBlocked(under id: Int, at point: NSPoint, in view: NSView) {
        let ids = model.taskFlow.blocked(under: id)
        guard !ids.isEmpty else { return }
        let menu = NSHostingMenu(rootView: BlockedMenu(parent: id, ids: ids) { [weak self] in self?.reveal($0) }.environment(model))
        menu.update()
        FaceMenu.show(menu, "blocked:\(id)", point, view)
    }

    func noteDescriptionHeights() {
        guard let outline else { return }
        var changed = IndexSet()
        for row in 0..<outline.numberOfRows {
            guard let id = task(atRow: row) else { continue }
            if abs(outline.rect(ofRow: row).height - gap(of: id) - height(of: id)) > 0.5 { changed.insert(row) }
        }
        if !changed.isEmpty {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                outline.noteHeightOfRows(withIndexesChanged: changed)
            }
        }
    }

    /// A diagram finished drawing: description heights may have changed.
    func descriptionsChanged() {
        heights.removeAll()
        // Mid-drag the gap's heights stay: the refresh after the drag notes the new ones.
        guard !dragHold.held else { return }
        noteDescriptionHeights()
        refreshVisibleCells()
        reportHeight()
    }
}
