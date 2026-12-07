import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    static func foldedParentOpens(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.outline, let coordinator = outline.coordinator,
              let container = outline.superview as? OutlineContainer else { return fail("the outline is on the page") }
        model.settings.folded = []
        model.search = ""
        // A new task goes first: from the bottom up.
        var below: [Int] = []
        for index in (0..<4).reversed() { if let task = model.addTask(status: .todo, title: "Below \(index)") { below.insert(task.id, at: 0) } }
        guard let parent = model.addTask(status: .todo, title: "Fold parent"), let above = model.addTask(status: .todo, title: "Fold above") else {
            return fail("tasks to fold")
        }
        for index in 0..<3 { _ = model.addSubtask(to: above.id, title: "Above \(index)") }
        var subtasks: [Int] = []
        for index in 0..<16 { if let task = model.addSubtask(to: parent.id, title: "Subtask \(index)") { subtasks.append(task.id) } }
        if subtasks.count > 4 { _ = model.addSubtask(to: subtasks[4], title: "Deep") }
        await endUndoGroup(model)
        await ui.settle(0.6)
        // As at launch: the rows load again with both parents folded.
        model.setFold(above.id, .hidden)
        model.setFold(parent.id, .hidden)
        model.settings.folded = [.tasks]
        await ui.settle(0.6)
        model.settings.folded = []
        await ui.settle(0.8)
        var problems: [String] = []
        func fits(_ step: String) async {
            if container.frame.height + 0.5 < container.contentHeight {
                problems.append("\(step): frame \(Int(container.frame.height)) rows \(Int(container.contentHeight))")
            }
            if outline.frame.height + 0.5 < container.contentHeight {
                problems.append("\(step): outline \(Int(outline.frame.height)) rows \(Int(container.contentHeight))")
            }
            for id in [subtasks.last, below.last].compactMap({ $0 }) where ui.row(id) >= 0 {
                // The page takes a moment to follow a scroll.
                _ = ui.titlePoint(id)
                await ui.settle(0.3)
                guard let point = ui.titlePoint(id), let hit = ui.hitView(point), hit.isDescendant(of: outline) else {
                    problems.append("\(step): T-\(id) can't be clicked: \(ui.titlePoint(id).flatMap { ui.hitView($0) }.map { String(describing: type(of: $0)) } ?? "nothing")")
                    continue
                }
            }
        }
        await fits("loaded folded")
        await check("a task that hides its subtasks shows none", subtasks.allSatisfy { ui.row($0) < 0 })
        func disclose(_ id: Int) async {
            let row = ui.row(id)
            guard row >= 0 else { return problems.append("T-\(id) has no row") }
            ui.show(row: row, in: outline)
            await ui.settle(0.2)
            if let fold = ui.taskCell(id, make: false)?.fold {
                await ui.click(on: fold)
            } else {
                problems.append("T-\(id) has no chevron")
            }
            await ui.settle(0.8)
        }
        await disclose(parent.id)
        await check("a folded task opens from its chevron", coordinator.snapshot.expandable.contains(parent.id) && model.settings.fold[parent.id] == .all
              && subtasks.allSatisfy { ui.row($0) >= 0 })
        await fits("opened")
        await disclose(above.id)
        await fits("above opened")
        await check("opening folded tasks keeps every row in the outline and clickable", problems.isEmpty, problems.prefix(6).joined(separator: "; "))
        // The chevron toggles: subtasks shown, hidden, shown again; a story's filter keeps only its Blocked and doing tasks,
        // with the tasks above them; not one only blocked by another task (T-442, 2026-11-12).
        if subtasks.count > 15, let deep = model.taskTree.children(of: subtasks[4]).first,
           let inner = model.addSubtask(to: subtasks[13], title: "Inner, doing") {
            problems = []
            for id in subtasks.prefix(7) + [inner.id] { model.setStatus(id, .doing) }
            model.addLink(subtasks[10], .blockedBy, subtasks[9])
            model.addLink(subtasks[11], .blockedBy, deep)
            model.block(subtasks[12])
            model.setFold(subtasks[13], .hidden)
            await endUndoGroup(model)
            await ui.settle(0.8)
            func shown() -> Set<Int> { Set((subtasks + [deep, inner.id]).filter { ui.row($0) >= 0 }) }
            // Looked up again after the scroll, which can give its cell to another row (T-436).
            func press(_ find: @autoclosure () -> NSButton?) async {
                ui.show(row: ui.row(parent.id), in: outline)
                await ui.settle(0.2)
                // Under the pointer, where its buttons and open chevron show.
                let row = ui.rowView(parent.id, in: outline)
                if let row { enter(row, true, ui) }
                defer { if let row { enter(row, false, ui) } }
                guard let button = find() else { return problems.append("no button after the scroll") }
                await ui.click(on: button)
                await ui.settle(0.6)
            }
            // A click on the chevron hides them all, the next shows them all: no third state.
            await press(ui.taskCell(parent.id)?.fold)
            let hidden = subtasks.allSatisfy { ui.row($0) < 0 }
            await press(ui.taskCell(parent.id)?.fold)
            await check("a task's chevron hides its subtasks, and its next click shows them all again",
                  hidden && subtasks.allSatisfy { ui.row($0) >= 0 } && model.settings.fold[parent.id] == .all,
                  "hidden \(hidden), \(String(describing: model.settings.fold[parent.id])), \(problems)")
            await check("its tooltip says what a click does", ui.taskCell(parent.id)?.fold.toolTip == "Hide its subtasks (←)", ui.taskCell(parent.id)?.fold.toolTip ?? "-")
            // The filter button: on a story with subtasks only.
            await check("a story with subtasks has the filter button, a subtask with its own has none",
                  ui.taskCell(parent.id)?.filter.isHidden == false && ui.taskCell(subtasks[13])?.filter.isHidden == true && ui.taskCell(subtasks[13])?.fold.isHidden == false)
            model.setDescription(parent.id, "Why the story exists.")
            await endUndoGroup(model)
            func order() -> (note: NSRect, filter: NSRect, fold: NSRect)? {
                guard let story = ui.taskCell(parent.id), !story.note.isHidden, !story.filter.isHidden else { return nil }
                return (story.note.frame, story.filter.frame, story.fold.frame)
            }
            await check("on a story's card, right to left: the chevron, the filter button, the description button",
                  order().map { $0.filter.maxX <= $0.fold.minX + 0.5 && $0.note.maxX <= $0.filter.minX + 0.5 && abs($0.note.midY - $0.filter.midY) < 0.5 } == true,
                  String(describing: order()))
            model.setDescription(parent.id, "")
            await endUndoGroup(model)
            coordinator.select([subtasks[15]])
            await ui.settle(0.3)
            await press(ui.taskCell(parent.id)?.filter)
            let expected = Set(subtasks.prefix(7) + [subtasks[12], subtasks[13], inner.id])
            await check("the story's filter keeps its doing and Blocked tasks with the tasks above them, opened; none only blocked by another or todo",
                  shown() == expected && model.settings.storyFilter == [parent.id], "shown \(shown().sorted()) expected \(expected.sorted())")
            func filterLook() -> (on: Bool, says: String) {
                guard let button = ui.taskCell(parent.id)?.filter else { return (false, "no filter button") }
                var wanted: CGColor?
                button.effectiveAppearance.performAsCurrentDrawingAppearance { wanted = Ink.onFill.ns.cgColor }
                let look = button.effectiveAppearance.name.rawValue, window = ui.window.effectiveAppearance.name.rawValue
                let on = button.contentTintColor == Ink.primaryText.ns && button.layer?.backgroundColor == wanted && look == window
                return (on, "tint \(String(describing: button.contentTintColor)), fill \(String(describing: button.layer?.backgroundColor)) for \(String(describing: wanted)), in \(look), the window in \(window), tooltip \(button.toolTip ?? "-")")
            }
            await check("its button turns on, in gray on its gray tile (T-1005), its tooltip says so", filterLook().on
                  && ui.taskCell(parent.id)?.filter.toolTip?.hasPrefix("Showing only") == true, filterLook().says)
            await check("a selected task the filter hides gives the selection to its story", model.selectedTasks == [parent.id], "\(model.selectedTasks)")
            await fits("filtered")
            await press(ui.taskCell(parent.id)?.filter)
            await check("off, the story shows all its tasks again", model.settings.storyFilter.isEmpty
                  && subtasks.allSatisfy { ui.row($0) >= 0 }, "shown \(shown().count) of \(subtasks.count + 2)")
            await check("and every row stays in the outline and clickable", problems.isEmpty, problems.prefix(6).joined(separator: "; "))
            model.deleteTasks([inner.id])
            await endUndoGroup(model)
            model.setFold(subtasks[13], nil)
            await ui.settle(0.4)
        } else {
            fail("a story with over 15 subtasks, one of them with its own")
        }
        // The last tasks opened one after the other: the New Task line under them stays on the page, and takes its clicks.
        problems = []
        for id in below.suffix(2) { for index in 0..<6 { _ = model.addSubtask(to: id, title: "Late \(index)") } }
        await endUndoGroup(model)
        await ui.settle(0.6)
        for id in below.suffix(2) { model.setFold(id, .hidden) }
        model.settings.folded = [.tasks]
        await ui.settle(0.6)
        model.settings.folded = []
        await ui.settle(0.8)
        for id in below.suffix(2) {
            coordinator.fold([id], .all)
            await ui.settle(0.1)
        }
        await ui.settle(0.8)
        await fits("bottom tasks opened")
        // The last row, and the trays that close under it, stay on the page.
        let line = outline.numberOfRows - 1
        if line >= 0, let page = outline.enclosingScrollView?.documentView {
            var rect = outline.rect(ofRow: line)
            rect.size.height += coordinator.plan.trailing
            let inPage = outline.convert(rect, to: page)
            if inPage.maxY > page.bounds.maxY + 0.5 || inPage.minY < page.bounds.minY - 0.5 {
                problems.append("the last row and its trays at \(Int(inPage.minY))–\(Int(inPage.maxY)) are off the page (\(Int(page.bounds.height)))")
            }
        } else {
            problems.append("no rows")
        }
        await check("opening the last tasks keeps them and their trays on the page", problems.isEmpty, problems.prefix(6).joined(separator: "; "))
        model.deleteTasks([above.id, parent.id] + below)
        await endUndoGroup(model)
        await ui.settle(0.4)
    }
}
