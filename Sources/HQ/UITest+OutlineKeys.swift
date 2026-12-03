import AppKit
import SwiftUI
import HQKit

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
        guard let coordinator = outline.coordinator else { return await check("the outline's coordinator", false) }
        let showDone = model.showDone
        for path in ["Escape", "Delete", "Done hidden", "Archive"] {
            coordinator.select(parent)
            await ui.key("n")
            await ui.settle(0.5)
            guard let gone = model.focusedTask else { await check("(\(path)) N adds a task", false); continue }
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
            let rect = outline.rect(ofRow: outline.row(forItem: coordinator.node(.task(last))))
            sinkOutline(outline, by: outline.bounds.maxY - rect.minY - 16)
            await ui.settle(0.3)
            let edge = outline.convert(NSPoint.zero, from: nil).y
            await check("(\(path)) the row under it runs off the window's bottom edge", rect.minY < edge && edge < rect.maxY, "row \(rect) edge \(edge)")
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
            let goes = { outline.row(forItem: coordinator.node(.task(gone))) < 0 && outline.untrackedRowViews.isEmpty }
            await ui.until(2) { goes() }
            await check("(\(path)) its row goes, and its row view with it", goes(),
                        "row \(outline.row(forItem: coordinator.node(.task(gone)))), left \(outline.untrackedRowViews.map(\.frame))")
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
        guard let outline = ui.find(TaskOutlineView.self), let coordinator = outline.coordinator,
              let a = ids["A"], let b = ids["B"], let c = ids["C"], let a2 = ids["A2"] else { return await check("the outline's tasks", false) }
        let tree = { model.taskTree }
        let rows = { ui.window.firstResponder === outline }
        let state = { "selected \(model.selectedTasks) focused \(String(describing: model.focusedTask)) responder \(ui.responder)" }
        await check("the outline shows Tasks with their subtasks", tops(model) == [a, b, c] && tree().children(of: a).count == 2)

        // A click selects, a double-click edits.
        await ui.click(ui.titlePoint(b))
        await tableCheck(ui, "a click on a title selects its row without editing", model.selectedTasks == [b] && !ui.isTyping, state())
        // A click on the selected row's status moves it on; the row stays selected.
        if let cell = require("the selected row's cell", outline.view(atColumn: 1, row: outline.row(forItem: coordinator.node(.task(b))), makeIfNecessary: false) as? TaskCell) {
            let glyph = cell.glyph.convert(NSPoint(x: cell.glyph.bounds.midX, y: cell.glyph.bounds.midY), to: nil)
            await ui.click(glyph)
            await tableCheck(ui, "a click on a selected row's status moves it on and keeps the row selected",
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
        await ui.settle(0.3)
        await check("Up in a title selects the row above, without editing", model.selectedTasks == [b] && rows(), state())

        // On rows: arrows move the selection, Tab goes round the page's sections; Shift with arrows moves the task.
        await ui.key(.down)
        await ui.settle(0.2)
        await check("Down on rows selects the next task", model.selectedTasks == [new] && rows(), state())
        let sections = PageSection.allCases.filter { model.hasRows($0) }
        var left = PageSection.tasks
        for section in sections.drop(while: { $0 != .tasks }).dropFirst() + sections.prefix(while: { $0 != .tasks }) {
            await ui.key(.tab)
            // The next section takes the keyboard after an update; a busy run takes longer.
            await ui.until {
                switch section {
                case .pullRequests: model.selectedItem?.hasPrefix("github:") == true
                case .sessions: ui.window.firstResponder is SessionGrid.CardCollection
                case .files: model.selectedItem?.hasPrefix("file:") == true || model.selectedItem?.hasPrefix("artifact:") == true
                case .tasks: rows()
                }
            }
            switch left {
            case .tasks: await check("Tab out of the tasks unselects their rows", model.selectedTasks.isEmpty, state())
            case .sessions: await check("Tab out of the sessions unselects the card", model.selectedSession == nil, model.selectedSession ?? "-")
            case .pullRequests, .files: break
            }
            left = section
            switch section {
            case .pullRequests:
                await check("Tab takes the keyboard to Pull Requests, first row selected", model.selectedItem?.hasPrefix("github:") == true && !rows(), state())
                let first = model.selectedItem
                await ui.key(.down)
                await ui.settle(0.2)
                await check("Down selects the next pull request", model.selectedItem != first && model.selectedItem?.hasPrefix("github:") == true,
                      model.selectedItem ?? "-")
            case .sessions:
                await check("Tab takes the keyboard to the session cards", ui.window.firstResponder is SessionGrid.CardCollection && model.selectedSession != nil,
                      ui.responder)
            case .files:
                await check("Tab takes the keyboard to Files and Artifacts", model.selectedItem?.hasPrefix("file:") == true
                      || model.selectedItem?.hasPrefix("artifact:") == true, model.selectedItem ?? "-")
            case .tasks:
                break
            }
        }
        await ui.key(.tab)
        await ui.settle(0.5)
        await check("Tab round the page comes back to the tasks, the row still selected", model.selectedTasks == [new] && rows(), state())
        await ui.key(.tab, .shift)
        await ui.until { !rows() && model.selectedItem != nil }
        await check("Shift-Tab goes to the section before", !rows(), state())
        await ui.key(.tab)
        await ui.until { rows() && model.selectedTasks == [new] }
        await check("and Tab back to the row", model.selectedTasks == [new] && rows(), state())
        // ⇧Tab goes round the page the other way, through every section.
        func reached(_ section: PageSection) -> Bool {
            switch section {
            case .pullRequests: model.selectedItem?.hasPrefix("github:") == true && model.selectedSection == .pullRequests
            case .sessions: ui.window.firstResponder is SessionGrid.CardCollection && model.selectedSession != nil
            case .files: (model.selectedItem?.hasPrefix("file:") == true || model.selectedItem?.hasPrefix("artifact:") == true) && model.selectedSection == .files
            case .tasks: rows()
            }
        }
        for section in (sections.drop(while: { $0 != .tasks }).dropFirst() + sections.prefix(while: { $0 != .tasks })).reversed() {
            await ui.key(.tab, .shift)
            await ui.until { reached(section) }
            await check("Shift-Tab takes the keyboard back to \(section), the section left unselected", reached(section) && model.selectedTasks.isEmpty, state())
        }
        await ui.key(.tab, .shift)
        await ui.until { rows() && model.selectedTasks == [new] }
        await check("Shift-Tab round the page comes back to the tasks, the row still selected", model.selectedTasks == [new] && rows()
              && model.selectedSession == nil && model.selectedItem == nil, state())
        // Tab into Tasks with no row selected there, from each section put just before it, Sessions not first: the outline
        // takes the keyboard and selects a row. The page's scroll comes back after, for the checks below.
        let page = outline.enclosingScrollView?.contentView
        let scrolled = page?.bounds.origin
        for before in sections where before != .tasks {
            let others = [PageSection.files, .pullRequests, .sessions].filter { $0 != before }
            for order in [others + [before, .tasks], [others[0], before, .tasks, others[1]]] {
                model.sectionOrder = order
                outline.deselectAll(nil)
                model.selectSection(nil)
                model.focusedTask = nil
                await ui.settle(0.3)
                model.selectSection(before)
                model.sectionFocus = before
                await ui.until { reached(before) }
                await check("the keyboard in \(before), no task selected, sections \(order.map(\.rawValue))", reached(before) && model.selectedTasks.isEmpty, state())
                await ui.key(.tab)
                await ui.until { rows() && model.selectedTasks.count == 1 }
                await check("Tab from \(before) into Tasks with no task selected gives the outline the keyboard and a row, sections \(order.map(\.rawValue))",
                      rows() && model.selectedTasks.count == 1 && model.selectedSection == .tasks, state())
            }
        }
        model.sectionOrder = PageSection.allCases
        coordinator.select(new)
        await ui.settle(0.3)
        if let page, let scrolled { page.scroll(to: scrolled) }
        await ui.settle(0.3)
        await ui.key(.right, .shift)
        await ui.settle(0.5)
        await check("Shift-Right indents the row under the task above; it keeps the selection and the keyboard",
              tree().parent(of: new) == b && model.selectedTasks == [new] && rows(), "parent \(String(describing: tree().parent(of: new))) \(state())")
        await ui.key(.left, .shift)
        await ui.settle(0.5)
        await check("Shift-Left outdents it", tree().parent(of: new) == nil && tops(model) == [a, b, new, c] && model.selectedTasks == [new] && rows(),
              "\(tops(model)) \(state())")
        model.undoManager?.undo()
        await ui.settle(0.4)
        await check("Undo Outdent nests it again", tree().parent(of: new) == b)
        model.undoManager?.undo()
        await ui.settle(0.4)
        await check("Undo Indent puts it back, still selected", tree().parent(of: new) == nil && model.selectedTasks == [new], "parent \(String(describing: tree().parent(of: new))) \(state())")
        await ui.key(.up, .shift)
        await ui.settle(0.5)
        await check("Shift-Up moves the row up among its siblings, still selected", tops(model) == [a, new, b, c] && model.selectedTasks == [new] && rows(),
              "\(tops(model)) \(state())")
        await ui.key(.down, .shift)
        await ui.settle(0.5)
        await check("Shift-Down moves it back", tops(model) == [a, b, new, c] && model.selectedTasks == [new], "\(tops(model))")
        let a1 = tree().children(of: a)[0]
        coordinator.select(a1)
        await ui.key(.up, .shift)
        await ui.settle(0.5)
        await check("Shift-Up on a first subtask moves it out, above its parent", tops(model) == [a1, a, b, new, c] && model.selectedTasks == [a1],
              "\(tops(model)) \(state())")
        await ui.key(.down, .shift)
        await ui.settle(0.5)
        await check("Shift-Down then moves it below the task under it, as a sibling", tops(model) == [a, a1, b, new, c], "\(tops(model))")
        coordinator.select(a2)
        await ui.key(.down, .shift)
        await ui.settle(0.5)
        await check("Shift-Down on a last subtask moves it out, below its parent", tree().parent(of: a2) == nil && tops(model) == [a, a2, a1, b, new, c],
              "\(tops(model))")
        model.undoManager?.undo()
        await ui.settle(0.3)
        model.undoManager?.undo()
        await ui.settle(0.3)
        model.undoManager?.undo()
        await ui.settle(0.3)
        await check("Undo puts the subtasks back", tree().children(of: a) == [a1, a2] && tops(model) == [a, b, new, c],
              "\(tree().children(of: a)) \(tops(model))")
        // A task the Done toggle hides is stepped over: ⇧→ goes under the shown task above, ⇧↑ past it (T-479).
        let bStatus = model.task(b)?.status ?? .todo
        model.setStatus(b, .done)
        model.showDone = false
        await endUndoGroup(model)
        coordinator.select(new)
        await ui.settle(0.4)
        await ui.key(.right, .shift)
        await ui.until(2) { tree().parent(of: new) == a }
        await check("with the task above hidden by the Done toggle, Shift-Right indents under the shown one", tree().parent(of: new) == a && model.selectedTasks == [new],
              "parent \(String(describing: tree().parent(of: new))) \(state())")
        model.undoManager?.undo()
        await ui.until(2) { tree().parent(of: new) == nil }
        coordinator.select(new)
        await ui.settle(0.3)
        await ui.key(.up, .shift)
        await ui.until(2) { tops(model).first == new }
        await check("and Shift-Up moves it past the shown task above, not only the hidden one", tops(model) == [new, a, b, c] && model.selectedTasks == [new],
              "\(tops(model)) \(state())")
        model.undoManager?.undo()
        await ui.until(2) { tops(model) == [a, b, new, c] }
        model.setStatus(b, bStatus)
        await ui.settle(0.3)
        await endUndoGroup(model)
        // The same key twice while the rows still slide, with motion as the user sees it: every card stays on its row (T-503).
        let wasStill = Motion.still
        Motion.still = false
        // The second key: the same, held (a repeat), or ← folding the moved task.
        let twice: [(String, Int, Driver.Key, Driver.Key, NSEvent.ModifierFlags, Bool)] = [
            ("an open task", a, .down, .down, .shift, false), ("a task past an open one", new, .up, .up, .shift, false),
            ("a subtask", a2, .up, .up, .shift, false), ("a subtask", a1, .down, .down, .shift, false),
            ("a task", new, .right, .right, .shift, false), ("a subtask", a2, .left, .left, .shift, false),
            ("a task, the key then held", new, .up, .up, .shift, true), ("an open task, then folded", a, .down, .left, [], false),
        ]
        let shape = { "\(tops(model)) \(tree().children(of: a)) \(tree().children(of: b))" }
        let base = shape()
        for (kind, id, key, then, flags, held) in twice {
            let before = tops(model)
            coordinator.select(id)
            await ui.settle(0.3)
            await ui.key(key, .shift)
            await ui.key(then, flags, held: held)
            await ui.settle(0.8)
            await check("\(kind) moved twice quickly (⇧\(key)) keeps its card and every other on its row", outline.brokenRows().isEmpty && model.selectedTasks == [id],
                        "\(outline.brokenRows()) \(before) → \(tops(model)) \(state())")
            await endUndoGroup(model)
            for _ in 0..<4 where shape() != base {
                model.undoManager?.undo()
                await ui.settle(0.3)
            }
        }
        model.setFold(a, .all)
        await ui.settle(0.3)
        Motion.still = wasStill
        await check("undo puts the quick moves back", shape() == base, "\(shape()) not \(base)")

        // In a title: Shift-Right at its end indents, Shift-Left at its start outdents; the title stays edited.
        coordinator.beginEditing(new)
        await ui.settle(0.3)
        await ui.key(.right, .shift)
        await ui.settle(0.6)
        await check("Shift-Right at the end of a title indents the task and keeps editing it", tree().parent(of: new) == b && ui.isTyping && model.focusedTask == new,
              "parent \(String(describing: tree().parent(of: new))) \(state())")
        (ui.window.firstResponder as? NSTextView)?.setSelectedRange(NSRange(location: 0, length: 0))
        await ui.key(.left, .shift)
        await ui.settle(0.6)
        await check("Shift-Left at the start of a title outdents it, still editing", tree().parent(of: new) == nil && tops(model) == [a, b, new, c] && ui.isTyping,
              "\(tops(model)) \(state())")
        await ui.key(.left, .shift)
        await ui.settle(0.3)
        await check("a top-level task stays where it is", tops(model) == [a, b, new, c] && ui.isTyping)
        await ui.key(.escape)
        await ui.settle(0.3)
        // An empty task moved from its title stays, still edited, until the edit ends.
        coordinator.select(new)
        await ui.key("n")
        await ui.settle(0.5)
        let blank = model.focusedTask
        await ui.key(.right, .shift)
        await ui.settle(0.8)
        await check("Shift-Right on a new empty task indents it and keeps it", blank.map { tree().parent(of: $0) == new && model.task($0) != nil } == true && ui.isTyping,
              "\(String(describing: blank)) parent \(String(describing: blank.flatMap { tree().parent(of: $0) })) \(state())")
        await ui.key(.escape)
        await ui.settle(0.5)
        await check("and Escape drops it, empty", blank.map { model.task($0) == nil } == true && tops(model) == [a, b, new, c])
        await rowViewsGo(model, ui, outline, under: new, before: c)
        if let page, let scrolled { page.scroll(to: scrolled) }
        await ui.settle(0.3)
        // The same keys at once, no pause for the rows to settle: an empty task moved and left while its rows still move
        // (T-372, a crash placing the cards).
        for leave in [Driver.Key.escape, .down, .up] {
            coordinator.select(new)
            await ui.key("n")
            await ui.settle(0.3)
            let quick = model.focusedTask
            await ui.key(.right, .shift)
            await ui.key(.left, .shift)
            await ui.key(.right, .shift)
            await ui.key(leave)
            await ui.settle(0.6)
            await check("an empty task moved by keys and left at once (\(leave)) goes, the outline whole",
                  quick.map { model.task($0) == nil } == true && tops(model) == [a, b, new, c] && rows(), "\(tops(model)) \(state())")
        }

        // Return edits, Escape gives the rows back the keyboard; the Task menu's keys work on rows.
        coordinator.select(new)
        await ui.key(.return)
        await ui.settle(0.3)
        await check("Return on a row edits its title", ui.isTyping && model.focusedTask == new, state())
        await ui.key(.escape)
        await ui.settle(0.3)
        await check("Escape in a title ends editing; the row keeps the selection and the keyboard", !ui.isTyping && rows() && model.selectedTasks == [new], state())
        await ui.key(.return, .command)
        await ui.settle(0.3)
        await check("Command-Return on a row moves it to the next status", model.task(new)?.status == .doing && rows())
        // With done tasks shown, the row stays through Done.
        model.showDone = true
        await ui.settle(0.3)
        for _ in 0..<2 { await ui.key(.return, .command) }
        await ui.settle(0.3)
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
        await ui.settle(0.4)
        await check("Shift-Return on a row shows or hides its description", model.descriptionShownInOutline(new) != shown && model.editingDescription == nil && rows(),
              state())
        await ui.key(.return, .shift)
        await ui.settle(0.4)
        await check("and again", model.descriptionShownInOutline(new) == shown)
        // Marked done while done tasks are hidden, it leaves at once; ⌘Z brings it back, selected (2026-11-16, T-471).
        model.showDone = false
        model.setStatus(new, .doing)
        await endUndoGroup(model)
        await ui.key(.return, .command)
        await ui.settle(0.5)
        await check("a row marked done while Done is off leaves at once, the row above takes the selection and the keyboard",
                    model.task(new)?.status == .done && outline.row(forItem: coordinator.node(.task(new))) < 0 && model.selectedTasks == [b] && rows(), state())
        model.undoManager?.undo()
        await ui.until(2) { model.task(new)?.status == .doing && model.selectedTasks == [new] }
        await check("⌘Z brings it back where it was, selected", model.task(new)?.status == .doing && outline.row(forItem: coordinator.node(.task(new))) >= 0
                    && model.selectedTasks == [new], "\(String(describing: model.task(new)?.status)) row \(outline.row(forItem: coordinator.node(.task(new)))) \(state()) undo \(model.undoManager?.redoActionName ?? "-")")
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
        await ui.settle(0.5)
        await check("Escape on a task with nothing in it deletes it and selects the row above", model.tasks.count == count && model.selectedTasks == [new] && rows(),
              state())
        await ui.key("N", .shift, code: 45)
        await ui.settle(0.5)
        await check("Shift-N adds a subtask and edits its title", tree().parent(of: model.focusedTask ?? 0) == new && ui.isTyping, state())
        let sub = model.focusedTask ?? 0
        await ui.type("Sub")
        await ui.key(.escape)
        await ui.settle(0.4)
        await check("Escape keeps a task with a title", model.task(sub)?.title == "Sub" && model.selectedTasks == [sub] && rows(), state())
        await ui.key(.delete)
        await ui.settle(0.5)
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
            await ui.settle(0.3)
            await check("Find in a description's editor opens its find bar and keeps the edit", editor.enclosingScrollView?.isFindBarVisible == true
                  && model.editingDescription == b, ui.responder)
            let hide = NSMenuItem()
            hide.tag = NSTextFinder.Action.hideFindInterface.rawValue
            editor.performTextFinderAction(hide)
            ui.window.makeFirstResponder(editor)
            await ui.settle(0.2)
        }
        await ui.key(.escape)
        await ui.settle(0.5)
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
        if let point = ui.descriptionPoint(b), let single = ui.mouseDown(point, clicks: 1), let double = ui.mouseDown(point, clicks: 2) {
            outline.deselectAll(nil)
            let passed = coordinator.descriptionClick(single)
            await ui.settle(0.3)
            await check("a click on a description selects its row and still reaches the description", passed != nil && model.selectedTasks == [b] && rows(), state())
            let swallowed = coordinator.descriptionClick(double)
            await ui.settle(0.6)
            await check("a double-click on a description edits it", swallowed == nil && model.editingDescription == b && ui.isTyping, state())
            await ui.key(.escape)
            await ui.settle(0.4)
        } else {
            await check("the description shows under its row", false)
        }
        if ui.canClickTables, let point = ui.descriptionPoint(b) {
            await ui.click(point, count: 2)
            await ui.settle(0.6)
            await check("a real double-click on a description edits it", model.editingDescription == b && ui.isTyping, state())
            await ui.key(.escape)
            await ui.settle(0.4)
        } else {
            skip("a real double-click on a description edits it")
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
            await check("a table shows in a card's description", false)
        }
        model.changeTask(b, "Edit Task") { $0.body = body }
        await ui.settle(0.3)

        // To the backlog and back: it leaves the list while the backlog is hidden, the task above takes the selection; nothing moves.
        let place = model.taskTree.top()
        await ui.editTitle(b)
        await ui.key("b", [.command, .shift], code: 11)
        await ui.settle(0.5)
        await check("Shift-Command-B moves a task to the backlog, in its place, and hides it", model.task(b)?.status == .backlog
                    && model.taskTree.top() == place && outline.row(forItem: coordinator.node(.task(b))) < 0, "\(String(describing: model.task(b)?.status))")
        await check("and the task above it takes the selection and the keyboard", model.selectedTasks == [a2] && rows(), state())
        model.toggleBacklog([b])
        await ui.settle(0.4)
        await check("and out of the backlog, back in its place", model.task(b)?.status == .todo && model.taskTree.top() == place)

        // ⌃⌘A archives a story: out of the list, the selection on another row; ⌘Z puts it back in its place (T-471).
        coordinator.select(c)
        await ui.settle(0.3)
        await ui.key("a", [.command, .control], code: 0)
        await ui.settle(0.5)
        await check("Control-Command-A archives the selected story: out of the list, another row selected, the keyboard kept",
                    model.task(c) == nil && outline.row(forItem: coordinator.node(.task(c))) < 0 && !model.selectedTasks.isEmpty && rows(), state())
        model.undoManager?.undo()
        await ui.until(3) { model.task(c) != nil }
        await check("⌘Z puts it back in its place", model.taskTree.top() == place, "\(model.taskTree.top()) for \(place)")
        await ui.settle(0.3)

        // Folding a task whose subtask is selected selects the task.
        coordinator.select(a2)
        coordinator.fold([a], .hidden)
        await ui.settle(0.3)
        await check("folding a task whose subtask is selected selects the task", model.selectedTasks == [a] && rows(), state())
        // ← folds the selected task, → shows all its subtasks again; ← on a subtask without any selects its parent.
        coordinator.fold([a], .all)
        await ui.settle(0.3)
        await ui.key(.left)
        await ui.settle(0.3)
        await check("← hides the selected task's subtasks", model.fold[a] == .hidden && model.selectedTasks == [a], state())
        await ui.key(.right)
        await ui.settle(0.3)
        await check("→ shows all its subtasks", model.fold[a] == .all && outline.row(forItem: coordinator.node(.task(a2))) >= 0, state())
        await ui.key(.right)
        await ui.settle(0.3)
        let firstChild = tree().children(of: a).first
        await check("→ on an open task selects its first subtask", firstChild.map { model.selectedTasks == [$0] } == true, state())
        await ui.key(.left)
        await ui.settle(0.3)
        await check("← on a subtask without subtasks selects its parent", model.selectedTasks == [a] && model.fold[a] == .all, state())

        // New Task (T-772): no card in the list; the header's + and N with nothing selected open New Task…, which adds first.
        await check("the list has no New Task card: only its header and its tasks", (0..<outline.numberOfRows).allSatisfy { row in
            guard let kind = (outline.item(atRow: row) as? OutlineNode)?.kind else { return false }
            if case .task = kind { return true }
            return kind == .header
        })
        await ui.click(await ui.steadyAnchor("new-task-button"))
        await ui.until(2) { model.modal == .newTask(.todo) }
        await check("the + in the Tasks header opens New Task…", model.modal == .newTask(.todo), String(describing: model.modal))
        (ui.window.attachedSheet?.firstResponder as? NSTextView)?.insertText("Quick one", replacementRange: NSRange(location: NSNotFound, length: 0))
        await ui.settle(0.3)
        await ui.click(await ui.steadyAnchor("new-task-add"), inSheet: true)
        await ui.until(2) { model.modal == nil }
        await ui.settle(0.4)
        let quick = tops(model).first
        await check("New Task… adds its task first in the list, selected", model.task(quick)?.title == "Quick one" && model.selectedTasks == [quick ?? 0],
                    "\(tops(model).map { model.task($0)?.title ?? "?" }) \(state())")
        outline.deselectAll(nil)
        ui.window.makeFirstResponder(outline)
        await ui.settle(0.2)
        await ui.key("n", code: 45)
        await ui.until(2) { model.modal == .newTask(.todo) }
        await check("N with nothing selected opens New Task…", model.modal == .newTask(.todo), String(describing: model.modal))
        model.closeModal()
        await ui.settle(0.3)
        _ = model.addTask(status: .backlog, title: "Later one")
        await endUndoGroup(model)
        // The search finds a hidden backlog task.
        model.taskSearch = "Later one"
        await ui.settle(0.5)
        await check("Search Tasks finds a backlog task while the backlog is hidden",
                    OutlineSnapshot.make(model).children(of: .header).filter { if case .task = $0 { true } else { false } }.count == 1)
        model.taskSearch = ""
    }
}
