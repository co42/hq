import AppKit
import HQKit

/// Escape in a task's window (DESIGN.md §8 Header bar, T-889): a field or an editor that takes Escape ends its own edit
/// and the window stays; with nothing edited or selected, Escape closes it.
extension UITest {
    static func modalEscape(_ model: AppModel, _ ui: Driver) async {
        guard let task = model.addTask(status: .todo, title: "Escape here", body: "Its description."),
              let sub = model.addSubtask(to: task.id, title: "A subtask") else { return await check("a task with a subtask", false) }
        model.setTags(task.id, ["kept"])
        await endUndoGroup(model)
        func open() async {
            if model.modal != .task(task.id) { model.open(.task(task.id)) }
            await ui.until(2) { ui.window.attachedSheet != nil }
            await ui.settle(0.6)
        }
        let state = { "modal \(String(describing: model.modal)) responder \(ui.sheetResponder)" }

        // The tag field: Escape drops what was typed.
        await open()
        await ui.click(await ui.steadyAnchor("tag-adder"), inSheet: true)
        await ui.until(2) { ui.sheetIsTyping }
        (ui.window.attachedSheet?.firstResponder as? NSTextView)?.insertText("dropped", replacementRange: NSRange(location: 0, length: 0))
        await ui.key(.escape)
        await ui.settle(0.3)
        await check("Escape in the tag field drops the tag and keeps the window", model.modal == .task(task.id) && model.task(task.id)?.tags == ["kept"]
                    && ui.anchor("tag-adder-field") == nil, "\(model.task(task.id)?.tags ?? []) \(state())")

        // The new project's field, from the project menu's New Project…: Escape drops the name, through HQ's key handling (T-912).
        await open()
        // New Project… as its menu item does: a test copy can't open a SwiftUI menu without tracking it.
        let picker = UITest.anchors.first { $0.key.hasPrefix("project-picker:") && $0.value.contains { $0.view?.window === ui.window.attachedSheet } }
        if let picker, let id = UUID(uuidString: String(picker.key.dropFirst("project-picker:".count))) {
            model.namingProject = id
            await ui.until(2) { ui.sheetIsTyping && model.escapeDrops != nil }
            (ui.window.attachedSheet?.firstResponder as? NSTextView)?.insertText("Dropped Project", replacementRange: NSRange(location: 0, length: 0))
            await ui.key(.escape)
            await ui.settle(0.3)
            await check("Escape in the new project's field drops the name and keeps the window", model.modal == .task(task.id)
                        && model.task(task.id)?.project == nil && !model.allProjects.contains("Dropped Project") && model.escapeDrops == nil && model.namingProject == nil,
                        "project \(model.task(task.id)?.project ?? "none") \(state())")
            model.namingProject = id
            await ui.until(2) { ui.sheetIsTyping }
            (ui.window.attachedSheet?.firstResponder as? NSTextView)?.insertText("Kept Project", replacementRange: NSRange(location: 0, length: 0))
            await ui.key(.return)
            await ui.settle(0.3)
            await check("Return in the new project's field sets it", model.task(task.id)?.project == "Kept Project" && model.escapeDrops == nil && model.namingProject == nil,
                        "project \(model.task(task.id)?.project ?? "none") \(state())")
            model.setProject(task.id, nil)
        } else {
            await check("the task window has a project picker", false)
        }

        // The description's editor: Escape saves it and ends the edit.
        await open()
        model.beginModalDescription(task.id)
        await ui.inEditor()
        (ui.window.attachedSheet?.firstResponder as? NSTextView)?.insertText(" More.", replacementRange: NSRange(location: ("Its description." as NSString).length, length: 0))
        await ui.key(.escape)
        await ui.settle(0.3)
        await check("Escape in the window's description saves it, ends the edit and keeps the window", model.modal == .task(task.id)
                    && model.modalDescription == nil && model.task(task.id)?.body == "Its description. More.", "\(model.task(task.id)?.body ?? "") \(state())")

        // A subtask's title: Escape keeps it and selects its row; again, unselects it; again, closes the window.
        await open()
        guard let scoped = OutlineCoordinator.scoped(task.id), let sheet = ui.window.attachedSheet,
              let inner = ui.find(TaskOutlineView.self, in: sheet.contentView) else { return await check("the window's subtasks", false) }
        func selected() -> [Int] { inner.selectedRowIndexes.compactMap { (inner.item(atRow: $0) as? OutlineNode)?.task } }
        scoped.beginEditing(sub.id)
        await ui.until(2) { ui.sheetIsTyping }
        await ui.key(.escape)
        await ui.settle(0.3)
        await check("Escape in a subtask's title ends the edit, its row selected, the window kept", model.modal == .task(task.id) && !ui.sheetIsTyping
                    && selected() == [sub.id], "\(selected()) \(state())")
        await ui.key(.escape)
        await ui.settle(0.3)
        await check("Escape on a selected subtask unselects it, the window kept", model.modal == .task(task.id) && selected().isEmpty,
                    "\(selected()) \(state())")
        await ui.key(.escape)
        await ui.until(2) { model.modal == nil }
        await check("Escape with nothing edited or selected closes the window", model.modal == nil, state())
    }
}
