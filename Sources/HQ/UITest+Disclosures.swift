import AppKit
import SwiftUI
import HQKit

extension UITest {
    /// A task's fold chevron sits on its first line as it gets subtasks, moves in and out of a parent and between lists.
    static func disclosures(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.find(TaskOutlineView.self), let coordinator = outline.coordinator else { return await check("the outline is on the page", false) }
        model.folded = []
        model.search = ""
        guard let parent = model.addTask(status: .todo, title: "Caret parent"), let above = model.addTask(status: .todo, title: "Caret above") else {
            return await check("tasks for the carets", false)
        }
        await endUndoGroup(model)
        await ui.settle(0.5)
        /// The task's fold chevron shows, on its first line, at its card's top right (2026-11-10).
        func caret(_ id: Int) async -> (ok: Bool, detail: String) {
            let row = outline.row(forItem: coordinator.node(.task(id)))
            if row >= 0 { ui.show(row: row, in: outline) }
            await ui.settle(0.2)
            guard row >= 0, let cell = outline.view(atColumn: 1, row: row, makeIfNecessary: false) as? TaskCell else { return (false, "no row") }
            let button = cell.fold
            let chevron = button.convert(button.bounds, to: nil)
            let glyph = cell.glyph.convert(cell.glyph.bounds, to: nil)
            let card = cell.convert(cell.bounds, to: nil)
            let ok = !button.isHidden && button.alphaValue > 0 && abs(chevron.midY - glyph.midY) < 1.5
                && chevron.minX > card.maxX - Metric.cardEndControl - Space.sm && chevron.maxX <= card.maxX + 0.5
            return (ok, "chevron \(chevron.integral) glyph \(glyph.integral) hidden \(button.isHidden)")
        }
        guard let child = model.addSubtask(to: parent.id, title: "Caret child") else { return await check("a subtask", false) }
        await endUndoGroup(model)
        await ui.settle(0.6)
        var result = await caret(parent.id)
        await check("a task's first subtask brings its chevron, on its line", result.ok, result.detail)
        // No AppKit disclosure on a row: the card's own chevron folds (2026-11-10).
        func parentRow() -> Int { outline.row(forItem: coordinator.node(.task(parent.id))) }
        func disclosures() -> [NSView] {
            let row = parentRow()
            return row < 0 ? [] : (outline.rowView(atRow: row, makeIfNecessary: false)?.subviews ?? [])
                .filter { $0.identifier == NSOutlineView.disclosureButtonIdentifier && !$0.isHidden && !$0.frame.isEmpty }
        }
        await check("no AppKit disclosure on a task's row", parentRow() >= 0 && disclosures().isEmpty, "\(disclosures().count)")
        model.indentTasks([parent.id])
        await endUndoGroup(model)
        await ui.settle(0.6)
        result = await caret(parent.id)
        await check("indented with its subtasks, its chevron stays on its line", result.ok, result.detail)
        result = await caret(above.id)
        await check("and its new parent gets one on its line", result.ok, result.detail)
        model.outdentTasks([parent.id])
        await endUndoGroup(model)
        await ui.settle(0.6)
        result = await caret(parent.id)
        await check("outdented, its chevron stays on its line", result.ok, result.detail)
        model.toggleBacklog([parent.id])
        await endUndoGroup(model)
        await ui.settle(0.6)
        model.showBacklog = true
        await ui.settle(0.4)
        result = await caret(parent.id)
        await check("moved to the backlog and shown, it keeps its chevron on its line", result.ok, result.detail)
        model.toggleBacklog([parent.id])
        await endUndoGroup(model)
        await ui.settle(0.6)
        result = await caret(parent.id)
        await check("and out of the backlog too", result.ok, result.detail)
        // Shut in the outline while the model has it open: the outline opens it again, its subtask back.
        let repairs = OutlineCoordinator.repairs
        AppLog.expected.append("T-\(parent.id) open in the model, shut in the outline")
        outline.collapseItem(coordinator.node(.task(parent.id)))
        model.setFold(parent.id, .all)
        await ui.settle(0.6)
        await check("a task open in the model but shut in the outline opens again with its subtasks",
              OutlineCoordinator.repairs > repairs && outline.isItemExpanded(coordinator.node(.task(parent.id)))
              && outline.row(forItem: coordinator.node(.task(child.id))) >= 0 && AppLog.expected.isEmpty, "\(OutlineCoordinator.repairs - repairs) repairs")
        AppLog.expected = []
        OutlineCoordinator.repairs = repairs
        // ⇧-arrows held down never take a task out of its parent; a press still does.
        coordinator.select(child.id)
        await ui.settle(0.3)
        await ui.key(.left, .shift, held: true)
        await ui.key(.down, .shift, held: true)
        await ui.settle(0.4)
        await check("held ⇧← and ⇧↓ leave a subtask in its parent", model.taskTree.parent(of: child.id) == parent.id,
              "parent \(String(describing: model.taskTree.parent(of: child.id)))")
        await ui.key(.down, .shift)
        await ui.settle(0.4)
        await check("a press of ⇧↓ on the last subtask still takes it out", model.taskTree.parent(of: child.id) == nil)
        model.undoManager?.undo()
        await ui.settle(0.4)
        model.deleteTasks([child.id, parent.id, above.id])
        await endUndoGroup(model)
        await ui.settle(0.3)
    }
}
