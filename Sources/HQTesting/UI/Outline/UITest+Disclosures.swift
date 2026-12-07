import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    /// A task's fold chevron sits in its end column as it gets subtasks, moves in and out of a parent and between lists:
    /// folded it shows at rest, open only under the pointer (2026-12-07, Co).
    static func disclosures(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.outline, let coordinator = outline.coordinator else { return fail("the outline is on the page") }
        model.settings.folded = []
        model.search = ""
        guard let parent = model.addTask(status: .todo, title: "Caret parent"), let above = model.addTask(status: .todo, title: "Caret above") else {
            return fail("tasks for the carets")
        }
        await endUndoGroup(model)
        await ui.settle(0.5)
        /// The task's fold chevron, at its line's end, centered as its time is.
        func caret(_ id: Int) async -> (ok: Bool, detail: String) {
            let row = ui.row(id)
            if row >= 0 { ui.show(row: row, in: outline) }
            await ui.settle(0.2)
            guard row >= 0, let cell = ui.taskCell(id, make: false) else { return (false, "no row") }
            let button = cell.fold
            let chevron = button.convert(button.bounds, to: nil)
            let glyph = cell.age.convert(cell.age.bounds, to: nil)
            let card = cell.convert(cell.bounds, to: nil)
            let ok = !button.isHidden && abs(chevron.midY - glyph.midY) < 1.5
                && chevron.minX > card.maxX - Metric.cardEndControl - Space.sm && chevron.maxX <= card.maxX + 0.5
            return (ok, "chevron \(chevron.integral) time \(glyph.integral) hidden \(button.isHidden)")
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
        // Open, it shows only under the pointer; folded, at rest.
        func chevron() -> Float? { ui.taskCell(parent.id, make: false)?.fold.layer?.opacity }
        let rest = chevron()
        if let row = ui.rowView(parent.id, in: outline) { enter(row, true, ui) }
        let hovered = chevron()
        if let row = ui.rowView(parent.id, in: outline) { enter(row, false, ui) }
        coordinator.toggleFold(parent.id)
        await ui.settle(0.4)
        let folded = chevron()
        coordinator.toggleFold(parent.id)
        await ui.settle(0.4)
        await check("open, its chevron hides at rest and shows under the pointer; folded, it shows at rest", rest == 0 && hovered == 1 && folded == 1,
                    "at rest \(String(describing: rest)), hovered \(String(describing: hovered)), folded \(String(describing: folded))")
        model.indentTasks([parent.id])
        await endUndoGroup(model)
        await ui.settle(0.6)
        await caretCheck("indented with its subtasks, its chevron stays on its line", parent.id)
        model.outdentTasks([parent.id])
        await endUndoGroup(model)
        await ui.settle(0.6)
        model.toggleBacklog([parent.id])
        await endUndoGroup(model)
        await ui.settle(0.6)
        model.settings.showBacklog = true
        await ui.settle(0.4)
        await caretCheck("moved to the backlog and shown, it keeps its chevron on its line", parent.id)
        model.toggleBacklog([parent.id])
        await endUndoGroup(model)
        await ui.settle(0.6)
        // ⇧-arrows held down never take a task out of its parent; a press still does.
        coordinator.select([child.id])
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
