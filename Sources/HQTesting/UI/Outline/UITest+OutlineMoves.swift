import AppKit
import SwiftUI
import HQKit
@testable import HQCore

/// Moving tasks by keys: ⇧ with the arrows on rows and in a title, twice while the rows slide, an empty task moved and left.
extension UITest {
    static func outlineMoves(_ model: AppModel, _ ui: Driver) async {
        let ids = await makeTree(model)
        guard let outline = ui.outline, let coordinator = outline.coordinator, let a = ids["A"], let b = ids["B"], let c = ids["C"], let a2 = ids["A2"],
              let new = model.addTask(after: b, title: "Fix push")?.id else { return fail("the outline's tasks") }
        await endUndoGroup(model)
        await ui.settle(0.8)
        let tree = { model.taskTree }
        let rows = { ui.window.firstResponder === outline }
        let state = { "selected \(model.selectedTasks) focused \(String(describing: model.focusedTask)) responder \(ui.responder)" }
        coordinator.select([new])
        ui.window.makeFirstResponder(outline)
        await ui.settle(0.3)
        await check("the outline shows A, B, a new task and C, the new task selected", tops(model) == [a, b, new, c] && model.selectedTasks == [new] && rows(), state())
        let page = outline.enclosingScrollView?.contentView
        let scrolled = page?.bounds.origin
        await ui.key(.right, .shift)
        await check("Shift-Right indents the row under the task above; it keeps the selection and the keyboard",
              tree().parent(of: new) == b && model.selectedTasks == [new] && rows(), "parent \(String(describing: tree().parent(of: new))) \(state())")
        await ui.key(.left, .shift)
        await check("Shift-Left outdents it", tree().parent(of: new) == nil && tops(model) == [a, b, new, c] && model.selectedTasks == [new] && rows(),
              "\(tops(model)) \(state())")
        await ui.undo()
        await check("Undo Outdent nests it again", tree().parent(of: new) == b)
        await ui.undo()
        await check("Undo Indent puts it back, still selected", tree().parent(of: new) == nil && model.selectedTasks == [new], "parent \(String(describing: tree().parent(of: new))) \(state())")
        await ui.key(.up, .shift)
        await check("Shift-Up moves the row up among its siblings, still selected", tops(model) == [a, new, b, c] && model.selectedTasks == [new] && rows(),
              "\(tops(model)) \(state())")
        await ui.key(.down, .shift)
        await check("Shift-Down moves it back", tops(model) == [a, b, new, c] && model.selectedTasks == [new], "\(tops(model))")
        let a1 = tree().children(of: a)[0]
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
            coordinator.select([id])
            await ui.settle(0.3)
            await ui.key(key, .shift)
            await ui.key(then, flags, held: held)
            await ui.settle(0.8)
            // brokenRows judges the row views there are: an off-view row has none.
            if require("the moved task's row view, on the page", ui.rowView(id, in: outline)) != nil {
                await check("\(kind) moved twice quickly (⇧\(key)) keeps its card and every other on its row", outline.brokenRows().isEmpty && model.selectedTasks == [id],
                            "\(outline.brokenRows()) \(before) → \(tops(model)) \(state())")
            }
            await endUndoGroup(model)
            for _ in 0..<4 where shape() != base { await ui.undo() }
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
        coordinator.select([new])
        await ui.key("n")
        await ui.settle(0.5)
        let blank = model.focusedTask
        await ui.key(.right, .shift)
        await ui.settle(0.8)
        await check("Shift-Right on a new empty task indents it and keeps it", blank.map { tree().parent(of: $0) == new && model.task($0) != nil } == true && ui.isTyping,
              "\(String(describing: blank)) parent \(String(describing: blank.flatMap { tree().parent(of: $0) })) \(state())")
        await ui.key(.escape)
        await check("and Escape drops it, empty", blank.map { model.task($0) == nil } == true && tops(model) == [a, b, new, c])
        await rowViewsGo(model, ui, outline, under: new, before: c)
        if let page, let scrolled { page.scroll(to: scrolled) }
        await ui.settle(0.3)
        // The same keys at once, no pause for the rows to settle: an empty task moved and left while its rows still move
        // (T-372, a crash placing the cards).
        for leave in [Driver.Key.escape, .down, .up] {
            coordinator.select([new])
            await ui.key("n")
            await ui.settle(0.3)
            let quick = model.focusedTask
            await ui.key(.right, .shift)
            await ui.key(.left, .shift)
            await ui.key(.right, .shift)
            await ui.key(leave)
            await check("an empty task moved by keys and left at once (\(leave)) goes, the outline whole",
                  quick.map { model.task($0) == nil } == true && tops(model) == [a, b, new, c] && rows(), "\(tops(model)) \(state())")
        }
    }
}
