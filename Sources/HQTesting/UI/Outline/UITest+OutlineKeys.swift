import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    /// Scrolls the page so the outline's last `by` points run under the window's bottom edge.
    static func sinkOutline(_ outline: NSView, by: CGFloat = 50) {
        guard let page = outline.enclosingScrollView?.contentView, page.isFlipped else { return }
        let frame = outline.convert(outline.bounds, to: page)
        page.scroll(to: NSPoint(x: page.bounds.minX, y: page.bounds.minY + frame.maxY - by - page.bounds.maxY))
        page.enclosingScrollView?.reflectScrolledClipView(page)
    }

    /// A row that goes takes its row view with it while the row under it runs off the window's bottom edge and moves up, its
    /// height changing as the tray above it closes (T-960): an empty task dropped by Escape, Delete, Done hidden by its
    /// toggle, Archive. `last` is the row after `parent`'s.
    static func rowViewsGo(_ model: AppModel, _ ui: Driver, _ outline: TaskOutlineView, under parent: Int, before last: Int) async {
        guard let coordinator = outline.coordinator else { return fail("the outline's coordinator") }
        let showDone = model.showDone
        for path in ["Escape", "Delete", "Done hidden", "Archive"] {
            coordinator.select(parent)
            await ui.key("n")
            await ui.settle(0.5)
            guard let gone = model.focusedTask else { fail("(\(path)) N adds a task"); continue }
            if path != "Escape" { await ui.type("Gone") }
            if path == "Archive" {
                // A story with a subtask: its tray closes as it goes.
                await ui.key(.escape)
                await ui.settle(0.4)
                await ui.key("N", .shift, code: 45)
                await ui.settle(0.5)
                await ui.type("Under")
            } else {
                await ui.key(.right, .shift)
                await ui.settle(0.6)
            }
            if path != "Escape" {
                await ui.key(.escape)
                await ui.settle(0.4)
            }
            let rect = outline.rect(ofRow: ui.row(last, in: outline))
            sinkOutline(outline, by: outline.bounds.maxY - rect.minY - 16)
            await ui.settle(0.3)
            let edge = outline.convert(NSPoint.zero, from: nil).y
            await check("(\(path)) the row under it runs off the window's bottom edge", rect.minY < edge && edge < rect.maxY, "row \(rect) edge \(edge)")
            // Its row view must be there for its going to be judged.
            _ = require("(\(path)) the new task's row view, on the page", ui.rowView(gone, in: outline))
            switch path {
            case "Escape": await ui.key(.escape)
            case "Delete":
                coordinator.select(gone)
                await ui.key(.delete)
            case "Done hidden":
                model.showDone = false
                model.setStatus(gone, .done)
            default: model.archive([gone])
            }
            let goes = { ui.row(gone, in: outline) < 0 && outline.untrackedRowViews.isEmpty }
            await check("(\(path)) its row goes, and its row view with it", goes(),
                        "row \(ui.row(gone, in: outline)), left \(outline.untrackedRowViews.map(\.frame))")
            if path == "Done hidden" {
                model.deleteTasks([gone])
                model.showDone = showDone
                await ui.settle(0.4)
            }
        }
    }

    static func outlineKeys(_ model: AppModel, _ ui: Driver) async {
        let ids = await makeTree(model)
        await ui.settle(0.8)
        guard let outline = ui.outline, let coordinator = outline.coordinator,
              let a = ids["A"], let b = ids["B"], let c = ids["C"], let a2 = ids["A2"] else { return fail("the outline's tasks") }
        let tree = { model.taskTree }
        let rows = { ui.window.firstResponder === outline }
        let state = { "selected \(model.selectedTasks) focused \(String(describing: model.focusedTask)) responder \(ui.responder)" }
        await check("the outline shows Tasks with their subtasks", tops(model) == [a, b, c] && tree().children(of: a).count == 2)

        // A click selects, a double-click edits.
        await ui.click(ui.titlePoint(b))
        await tableCheck(ui, "a click on a title selects its row without editing", model.selectedTasks == [b] && !ui.isTyping, state(), because: Driver.onTitle)
        // A click on the selected row's status moves it on; the row stays selected.
        if !ui.canClickTables { coordinator.select(b) }
        if let cell = require("the selected row's cell", ui.taskCell(b, in: outline, make: false)) {
            let glyph = cell.glyph.convert(NSPoint(x: cell.glyph.bounds.midX, y: cell.glyph.bounds.midY), to: nil)
            await ui.click(glyph)
            await check("a click on a selected row's status moves it on and keeps the row selected",
                        model.task(b)?.status == .doing && model.selectedTasks == [b], "\(String(describing: model.task(b)?.status)) \(state())")
            model.setStatus(b, .todo)
            await ui.settle(0.2)
        }
        await ui.click(ui.titlePoint(b), count: 2)
        await check("a double-click on a title edits it, its row still selected", ui.isTyping && model.focusedTask == b && model.selectedTasks == [b], state())
        if !ui.isTyping { coordinator.beginEditing(b) }

        // In a title: Return adds below; Tab goes to the description, Shift-Tab back and to the previous title.
        await ui.key(.return)
        await ui.settle(0.5)
        let added = tops(model)
        await check("Return in a title adds a task below and edits it", added.count == 4 && added[2] != c && model.focusedTask == added[2] && ui.isTyping,
              "\(added) \(state())")
        let new = added[2]
        let before = model.tasks.count
        await ui.key(.return)
        await ui.settle(0.3)
        await check("Return in an empty title adds nothing", model.tasks.count == before && model.focusedTask == new && ui.isTyping, state())
        await ui.type("Fix push #perf")
        await ui.key(.tab)
        await ui.inEditor()
        await check("Tab in a title edits its description, and leaves the task where it is", model.editingDescription == new && ui.isTyping
              && tree().parent(of: new) == nil, state())
        await check("#word in a typed title becomes a tag", model.task(new)?.title == "Fix push" && model.task(new)?.tags == ["perf"],
              "\(model.task(new)?.title ?? "-") \(model.task(new)?.tags ?? [])")
        await ui.type("Why.")
        await ui.key(.tab, .shift)
        await ui.settle(0.5)
        await check("Shift-Tab in a description saves it and edits the task's title", model.task(new)?.body == "Why." && model.editingDescription == nil
              && model.focusedTask == new && ui.isTyping, "\(model.task(new)?.body ?? "-") \(state())")
        await ui.key(.tab)
        await ui.inEditor()
        await ui.key(.tab)
        await ui.settle(0.5)
        await check("Tab in a description edits the next task's title", model.focusedTask == c && ui.isTyping && model.editingDescription == nil, state())
        await ui.key(.tab, .shift)
        await ui.settle(0.3)
        await check("Shift-Tab in a title edits the previous task's title", model.focusedTask == new && ui.isTyping, state())
        await ui.key(.up)
        await check("Up in a title selects the row above, without editing", model.selectedTasks == [b] && rows(), state())


        // Return edits, Escape gives the rows back the keyboard; the Task menu's keys work on rows.
        coordinator.select(new)
        await ui.key(.return)
        await check("Return on a row edits its title", ui.isTyping && model.focusedTask == new, state())
        await ui.key(.escape)
        await check("Escape in a title ends editing; the row keeps the selection and the keyboard", !ui.isTyping && rows() && model.selectedTasks == [new], state())
        await ui.key(.return, .command)
        await check("Command-Return on a row moves it to the next status", model.task(new)?.status == .doing && rows())
        // With done tasks shown, the row stays through Done.
        model.showDone = true
        await ui.settle(0.3)
        for _ in 0..<2 { await ui.key(.return, .command) }
        await check("through Done, then back to Todo, the row still selected", model.task(new)?.status == .todo && model.selectedTasks == [new] && rows(), state())
        model.showDone = false
        model.setStatus(new, .todo)
        // In its title too, the text kept (T-966: a field's ⌘Return never reached its insertNewline).
        await ui.key(.return)
        await ui.settle(0.3)
        await ui.key(.return, .command)
        await ui.settle(0.3)
        await check("Command-Return in a title moves its task to the next status", model.task(new)?.status == .doing, state())
        if ui.isTyping { await ui.key(.escape) }
        await ui.settle(0.3)
        model.setStatus(new, .todo)
        coordinator.select(new)
        await ui.settle(0.3)
        let shown = model.descriptionShownInOutline(new)
        await ui.key(.return, .shift)
        await check("Shift-Return on a row shows or hides its description", model.descriptionShownInOutline(new) != shown && model.editingDescription == nil && rows(),
              state())
        await ui.key(.return, .shift)
        await check("and again", model.descriptionShownInOutline(new) == shown)
        // Marked done while done tasks are hidden, it leaves at once; ⌘Z brings it back, selected (2026-11-16, T-471).
        model.showDone = false
        model.setStatus(new, .doing)
        await endUndoGroup(model)
        await ui.key(.return, .command)
        await check("a row marked done while Done is off leaves at once, the row above takes the selection and the keyboard",
                    model.task(new)?.status == .done && ui.row(new, in: outline) < 0 && model.selectedTasks == [b] && rows(), state())
        await ui.undo()
        await check("⌘Z brings it back where it was, selected", model.task(new)?.status == .doing && ui.row(new, in: outline) >= 0
                    && model.selectedTasks == [new], "\(String(describing: model.task(new)?.status)) row \(ui.row(new, in: outline)) \(state()) undo \(model.undoManager?.redoActionName ?? "-")")
        model.setStatus(new, .todo)
        await ui.settle(0.4)

        // N and Shift-N add; a task left empty goes; Delete selects the row above.
        coordinator.select(new)
        let count = model.tasks.count
        await ui.key("n", code: 45)
        await ui.settle(0.5)
        let order = tops(model)
        await check("N on a row adds a task below and edits its title", model.tasks.count == count + 1 && ui.isTyping
              && order.firstIndex(of: model.focusedTask ?? 0) == (order.firstIndex(of: new) ?? 0) + 1, "\(order) \(state())")
        await ui.key(.escape)
        await check("Escape on a task with nothing in it deletes it and selects the row above", model.tasks.count == count && model.selectedTasks == [new] && rows(),
              state())
        await ui.key("N", .shift, code: 45)
        await check("Shift-N adds a subtask and edits its title", tree().parent(of: model.focusedTask ?? 0) == new && ui.isTyping, state())
        let sub = model.focusedTask ?? 0
        await ui.type("Sub")
        await ui.key(.escape)
        await ui.settle(0.4)
        await check("Escape keeps a task with a title", model.task(sub)?.title == "Sub" && model.selectedTasks == [sub] && rows(), state())
        await ui.key(.delete)
        await check("Delete on a row deletes it and selects the row above", model.task(sub) == nil && model.selectedTasks == [new] && rows(), state())
        await ui.key(.down)
        await ui.key(.up)
        await ui.settle(0.2)
        await check("the rows keep the keyboard after a delete", model.selectedTasks == [new] && rows(), state())

        // Backspace at the start of a title stays there: the task and the edit stay.
        let typed = model.task(new)?.title ?? ""
        await ui.editTitle(new)
        for _ in 0..<(typed.count + 2) { await ui.key(.delete) }
        await ui.settle(0.5)
        await check("Backspace at the start of a title keeps the task and the edit", model.task(new) != nil && model.focusedTask == new && ui.isTyping,
              state())
        await ui.type(typed)
        await ui.key(.escape)
        await ui.settle(0.4)

        // The description: Escape and Command-Return save and select the row.
        await ui.editTitle(b)
        await ui.key(.return, .shift)
        await ui.settle(0.8)
        await check("Shift-Return in a title opens the description's editor", model.editingDescription == b && ui.isTyping, ui.responder)
        await check("the description's editor keeps its text keys from the Task menu", model.outlineKeyboard == .none)
        await ui.type("Goal: fewer blobs.")
        if let editor = ui.window.firstResponder as? NSTextView {
            model.focusSearch()
            await check("Find in a description's editor opens its find bar and keeps the edit", editor.enclosingScrollView?.isFindBarVisible == true
                  && model.editingDescription == b, ui.responder)
            let hide = NSMenuItem()
            hide.tag = NSTextFinder.Action.hideFindInterface.rawValue
            editor.performTextFinderAction(hide)
            ui.window.makeFirstResponder(editor)
            await ui.settle(0.2)
        }
        await ui.key(.escape)
        await check("Escape in a description saves it and selects its row with the keyboard", model.task(b)?.body == "Goal: fewer blobs."
              && model.editingDescription == nil && model.selectedTasks == [b] && rows(), "\(model.task(b)?.body ?? "-") \(state())")
        coordinator.editDescription(b)
        await ui.inEditor()
        await ui.type(" More.")
        await ui.key(.return, .command)
        await ui.settle(0.5)
        await check("Command-Return saves the description", model.task(b)?.body == "Goal: fewer blobs. More." && model.editingDescription == nil && rows(),
              "\(model.task(b)?.body ?? "-") \(state())")
        // Clicks on a description go through the outline's check before the description's own views.
        if let point = ui.descriptionPoint(b), let single = ui.mouseDown(point, clicks: 1) {
            outline.deselectAll(nil)
            let passed = coordinator.descriptionClick(single)
            await check("a click on a description selects its row and still reaches the description", passed != nil && model.selectedTasks == [b] && rows(), state())
        } else {
            fail("the description shows under its row")
        }
        if let point = require("the description's point", ui.descriptionPoint(b)) {
            await ui.click(point, count: 2)
            await check("a real double-click on a description edits it", model.editingDescription == b && ui.isTyping, state())
            await ui.key(.escape)
            await ui.settle(0.4)
        }
        // A table in a description: a click on a cell's text is the card's, on its link the link's (T-460).
        let body = model.task(b)?.body ?? ""
        model.changeTask(b, "Edit Task") { $0.body = "| Name | Link |\n|:--|:--|\n| plain words | [docs](https://example.com/docs) |" }
        await ui.settle(0.6)
        if let table = ui.find(MarkdownTableView.self, in: outline),
           let plain = table.view(atColumn: 0, row: 1, makeIfNecessary: false), let link = table.view(atColumn: 1, row: 1, makeIfNecessary: false) {
            func start(_ cell: NSView) -> NSPoint { cell.convert(NSPoint(x: cell.bounds.minX + Space.xs, y: cell.bounds.midY), to: nil) }
            let onText = ui.hitView(start(plain)), onLink = ui.hitView(start(link))
            await check("in a card, a table's text lets a click through to the card; its link takes it",
                        !(onText is MarkdownCell) && !(onText is MarkdownTableView) && onLink is MarkdownCell,
                        "text hits \(onText.map { String(describing: type(of: $0)) } ?? "none"), link hits \(onLink.map { String(describing: type(of: $0)) } ?? "none")")
        } else {
            fail("a table shows in a card's description")
        }
        model.changeTask(b, "Edit Task") { $0.body = body }
        await ui.settle(0.3)

        // To the backlog and back: it leaves the list while the backlog is hidden, the task above takes the selection; nothing moves.
        let place = model.taskTree.top()
        await ui.editTitle(b)
        await ui.key("b", [.command, .shift], code: 11)
        await check("Shift-Command-B moves a task to the backlog, in its place, and hides it", model.task(b)?.status == .backlog
                    && model.taskTree.top() == place && ui.row(b, in: outline) < 0, "\(String(describing: model.task(b)?.status))")
        await check("and the task above it takes the selection and the keyboard", model.selectedTasks == [a2] && rows(), state())
        model.toggleBacklog([b])
        await check("and out of the backlog, back in its place", model.task(b)?.status == .todo && model.taskTree.top() == place)

        // ⌃⌘A archives a story: out of the list, the selection on another row; ⌘Z puts it back in its place (T-471).
        coordinator.select(c)
        await ui.settle(0.3)
        await ui.key("a", [.command, .control], code: 0)
        await check("Control-Command-A archives the selected story: out of the list, another row selected, the keyboard kept",
                    model.task(c) == nil && ui.row(c, in: outline) < 0 && !model.selectedTasks.isEmpty && rows(), state())
        model.undoManager?.undo()
        await ui.until(3) { model.task(c) != nil }
        await check("⌘Z puts it back in its place", model.taskTree.top() == place, "\(model.taskTree.top()) for \(place)")
        await ui.settle(0.3)

        // Folding a task whose subtask is selected selects the task.
        coordinator.select(a2)
        coordinator.fold([a], .hidden)
        await check("folding a task whose subtask is selected selects the task", model.selectedTasks == [a] && rows(), state())
        // ← folds the selected task, → shows all its subtasks again; ← on a subtask without any selects its parent.
        coordinator.fold([a], .all)
        await ui.settle(0.3)
        await ui.key(.left)
        await check("← hides the selected task's subtasks", model.fold[a] == .hidden && model.selectedTasks == [a], state())
        await ui.key(.right)
        await check("→ shows all its subtasks", model.fold[a] == .all && ui.row(a2, in: outline) >= 0, state())
        await ui.key(.right)
        let firstChild = tree().children(of: a).first
        await check("→ on an open task selects its first subtask", firstChild.map { model.selectedTasks == [$0] } == true, state())
        await ui.key(.left)
        await check("← on a subtask without subtasks selects its parent", model.selectedTasks == [a] && model.fold[a] == .all, state())

        // New Task (T-772): no card in the list; the header's + and N with nothing selected open New Task…, which adds first.
        await check("the list has no New Task card: only its header and its tasks", (0..<outline.numberOfRows).allSatisfy { row in
            guard let kind = (outline.item(atRow: row) as? OutlineNode)?.kind else { return false }
            if case .task = kind { return true }
            return kind == .header
        })
        await ui.click(ui.anchor("new-task-button"))
        await check("the + in the Tasks header opens New Task…", model.modal == .newTask(.todo), String(describing: model.modal))
        (ui.window.attachedSheet?.firstResponder as? NSTextView)?.insertText("Quick one", replacementRange: NSRange(location: NSNotFound, length: 0))
        await ui.settle(0.3)
        await ui.click(ui.anchor("new-task-add"), inSheet: true)
        await ui.until(2) { model.modal == nil }
        await ui.settle(0.4)
        let quick = tops(model).first
        await check("New Task… adds its task first in the list, selected", model.task(quick)?.title == "Quick one" && model.selectedTasks == [quick ?? 0],
                    "\(tops(model).map { model.task($0)?.title ?? "?" }) \(state())")
        outline.deselectAll(nil)
        ui.window.makeFirstResponder(outline)
        await ui.settle(0.2)
        await ui.key("n", code: 45)
        await check("N with nothing selected opens New Task…", model.modal == .newTask(.todo), String(describing: model.modal))
        await ui.closeModal()
    }
}
