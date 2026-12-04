import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    /// A task's fold chevron sits on its first line as it gets subtasks, moves in and out of a parent and between lists.
    static func disclosures(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.outline, let coordinator = outline.coordinator else { return fail("the outline is on the page") }
        model.folded = []
        model.search = ""
        guard let parent = model.addTask(status: .todo, title: "Caret parent"), let above = model.addTask(status: .todo, title: "Caret above") else {
            return fail("tasks for the carets")
        }
        await endUndoGroup(model)
        await ui.settle(0.5)
        /// The task's fold chevron shows, on its first line, at its card's top right (2026-11-10).
        func caret(_ id: Int) async -> (ok: Bool, detail: String) {
            let row = ui.row(id)
            if row >= 0 { ui.show(row: row, in: outline) }
            await ui.settle(0.2)
            guard row >= 0, let cell = ui.taskCell(id, make: false) else { return (false, "no row") }
            let button = cell.fold
            let chevron = button.convert(button.bounds, to: nil)
            let glyph = cell.glyph.convert(cell.glyph.bounds, to: nil)
            let card = cell.convert(cell.bounds, to: nil)
            let ok = !button.isHidden && button.alphaValue > 0 && abs(chevron.midY - glyph.midY) < 1.5
                && chevron.minX > card.maxX - Metric.cardEndControl - Space.sm && chevron.maxX <= card.maxX + 0.5
            return (ok, "chevron \(chevron.integral) glyph \(glyph.integral) hidden \(button.isHidden)")
        }
        /// Judged again until it holds: the row lays out after the change.
        func caretCheck(_ name: String, _ id: Int) async {
            var detail = ""
            await check(name, detail) { let result = await caret(id); detail = result.detail; return result.ok }
        }
        guard let child = model.addSubtask(to: parent.id, title: "Caret child") else { return fail("a subtask") }
        await endUndoGroup(model)
        await ui.settle(0.6)
        await caretCheck("a task's first subtask brings its chevron, on its line", parent.id)
        // No AppKit disclosure on a row: the card's own chevron folds (2026-11-10).
        func disclosures() -> [NSView] {
            (ui.rowView(parent.id)?.subviews ?? []).filter { $0.identifier == NSOutlineView.disclosureButtonIdentifier && !$0.isHidden && !$0.frame.isEmpty }
        }
        if require("the parent's row view, on the page", ui.rowView(parent.id)) != nil {
            await check("no AppKit disclosure on a task's row", disclosures().isEmpty, "\(disclosures().count)")
        }
        model.indentTasks([parent.id])
        await endUndoGroup(model)
        await ui.settle(0.6)
        await caretCheck("indented with its subtasks, its chevron stays on its line", parent.id)
        await caretCheck("and its new parent gets one on its line", above.id)
        model.outdentTasks([parent.id])
        await endUndoGroup(model)
        await ui.settle(0.6)
        await caretCheck("outdented, its chevron stays on its line", parent.id)
        model.toggleBacklog([parent.id])
        await endUndoGroup(model)
        await ui.settle(0.6)
        model.showBacklog = true
        await ui.settle(0.4)
        await caretCheck("moved to the backlog and shown, it keeps its chevron on its line", parent.id)
        model.toggleBacklog([parent.id])
        await endUndoGroup(model)
        await ui.settle(0.6)
        await caretCheck("and out of the backlog too", parent.id)
        // Shut in the outline while the model has it open: the outline opens it again, its subtask back.
        let repairs = OutlineCoordinator.repairs
        AppLog.expected.append("T-\(parent.id) open in the model, shut in the outline")
        outline.collapseItem(coordinator.node(.task(parent.id)))
        model.setFold(parent.id, .all)
        await check("a task open in the model but shut in the outline opens again with its subtasks",
              OutlineCoordinator.repairs > repairs && outline.isItemExpanded(coordinator.node(.task(parent.id)))
              && ui.row(child.id) >= 0 && AppLog.expected.isEmpty, "\(OutlineCoordinator.repairs - repairs) repairs")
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
        await check("a press of ⇧↓ on the last subtask still takes it out", model.taskTree.parent(of: child.id) == nil)
        await ui.undo()
        model.deleteTasks([child.id, parent.id, above.id])
        await endUndoGroup(model)
        await ui.settle(0.3)
    }
}
