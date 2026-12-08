import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    // MARK: Stories: cards, blocks, Blocked and its links (T-372)

    static func storyFlow(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.outline, let coordinator = outline.coordinator else { return fail("the outline is on the page") }
        model.settings.folded = []
        model.search = ""
        guard let goal = model.addTask(status: .todo, title: "Ship the story"),
              let first = model.addSubtask(to: goal.id, title: "First step"),
              let second = model.addSubtask(to: goal.id, title: "Second step"),
              let third = model.addSubtask(to: goal.id, title: "Third step"),
              let part = model.addSubtask(to: second.id, title: "A part of the second") else { return fail("a story to look at") }
        await endUndoGroup(model)
        // The goal heads a tray, its header bare on it; the second step heads a tray inside it; the steps are cards in it.
        await check("a top-level task with subtasks heads a block, a subtask with subtasks a block inside it",
              coordinator.plan.blocks.isSuperset(of: [goal.id, second.id]) && coordinator.plan.depth[goal.id] == 0 && coordinator.plan.depth[part.id] == 2)
        func storyCard(_ id: Int) -> NSRect? { outline.cardFrame(ofRow: ui.row(id)) }
        func placed() -> Bool {
            guard let goalCard = storyCard(goal.id), let firstCard = storyCard(first.id), let partCard = storyCard(part.id) else { return false }
            return abs(firstCard.minX - (goalCard.minX + Metric.storyTrayPadding + Metric.subtaskIndent)) < 0.5 && partCard.minX >= firstCard.minX + Metric.subtaskIndent
                && abs(goalCard.maxX - outline.bounds.width) < 0.5 && abs(firstCard.maxX - (goalCard.maxX - Metric.storyTrayPadding)) < 0.5
        }
        await check("a story's header on its tray's edges, its subtasks the tray's padding and a level in under it, as a block's do",
              placed(), "\(String(describing: storyCard(goal.id))) \(String(describing: storyCard(first.id))) \(String(describing: storyCard(part.id)))")
        await check("two trays and a raised card per task show behind the rows", outline.cardsView.shapes.filter { $0.kind == .tray }.count >= 2
              && outline.cardsView.shapes.contains { $0.kind == .card && abs($0.rect.minY - (storyCard(first.id)?.minY ?? -1)) < 0.5 })
        await check("open, the goal's header shows its progress on its second line, a subtask with subtasks in its column, one without none",
              taskCell(ui, goal.id).map { !$0.progress.isHidden && $0.progress.style == .root } == true
              && taskCell(ui, second.id).map { !$0.progress.isHidden && $0.progress.style == .meter } == true
              && taskCell(ui, first.id)?.progress.isHidden == true)
        // A block in a block: each card and tray sits its tray's padding inside it, on the right as on the left (T-445).
        if let piece = model.addSubtask(to: part.id, title: "A piece of the part") {
            await endUndoGroup(model)
            func misplaced() -> [String] {
                let shapes = outline.cardsView.shapes
                func tray(_ id: Int) -> NSRect? { shapes.first { $0.key == "tray:\(id)" }?.rect }
                return model.taskTree.subtree(of: goal.id).dropFirst().compactMap { id -> String? in
                    guard let parent = model.taskTree.parent(of: id), let outer = tray(parent),
                          let own = coordinator.plan.blocks.contains(id) ? tray(id) : outline.cardFrame(ofRow: ui.row(id)) else { return "T-\(id) not drawn" }
                    let pad = coordinator.plan.depth[parent] == 0 ? Metric.storyTrayPadding : Metric.trayPadding
                    guard abs(outer.maxX - pad - own.maxX) > 0.5 || own.minX + 0.5 < outer.minX + pad else { return nil }
                    return "T-\(id) \(Int(own.minX))–\(Int(own.maxX)) in T-\(parent)'s tray \(Int(outer.minX))–\(Int(outer.maxX))"
                }
            }
            await check("every card and tray in a story sits its tray's padding inside it, right and left, at each level",
                  coordinator.plan.depth[piece.id] == 3 && misplaced().isEmpty, misplaced().joined(separator: "; "))
            model.deleteTasks([piece.id])
            await endUndoGroup(model)
        } else {
            fail("a block in a block to look at")
        }
        // Blocked by a task: a chip per blocking task; no lines (2026-11-10).
        await check("a task can be blocked by another", model.addLink(third.id, .blockedBy, first.id) == nil)
        await endUndoGroup(model)
        // The chip shows once the card is laid out again, a frame after its key.
        await check("a task blocked by another shows the other's key in a chip, its glyph still its status",
              ui.taskCell(third.id)?.blockers.keys == "T-\(first.id)" && ui.taskCell(third.id)?.blockers.isHidden == false,
              ui.taskCell(third.id).map { "keys \($0.blockers.keys) hidden \($0.blockers.isHidden) cell \($0.frame.integral) chip \($0.blockers.frame.integral)" } ?? "no cell")
        // After: nothing fades on a selection (2026-12-04, T-1147, Co); the task's window lists what it comes after.
        model.addLink(second.id, .after, first.id)
        await endUndoGroup(model)
        coordinator.select([second.id])
        ui.window.makeFirstResponder(outline)
        TestRun.keyWindow = true
        coordinator.keyboardChanged()
        await ui.settle(0.3)
        // Read on the page: a row out of view has no row view.
        func faded(_ id: Int) -> Bool? {
            ui.show(row: ui.row(id), in: outline)
            return ui.rowView(id).map { $0.alphaValue < 1 }
        }
        await check("selected, a task with an after link fades no other card", [goal.id, first.id, third.id, part.id].allSatisfy { faded($0) == false },
                    "\([goal.id, first.id, third.id, part.id].map(faded))")
        // A selected block's header: its ring on the tray, the tray's own fill under it.
        func shape(_ key: String) -> CardShape? { outline.cardsView.shapes.first { $0.key == key } }
        await check("selected, a block's header takes a ring over its tray painted as a card",
                    shape("card:\(second.id)")?.kind == .selection && shape("card:\(second.id)")?.ring == .selected && shape("tray:\(second.id)")?.kind == .tray,
                    "\(String(describing: shape("card:\(second.id)")))")
        // Its tint as drawn: the selection's, over the whole tray, under the cards in it; its header's row draws none.
        func tinted(_ paint: Ink.Paint, _ tint: CardShape.Tint) -> Bool {
            let key = "card:\(second.id)"
            guard let fill = outline.cardsView.fill(of: key), let at = outline.cardsView.shapes.firstIndex(where: { $0.key == key }),
                  let tray = outline.cardsView.shapes.firstIndex(where: { $0.key == "tray:\(second.id)" }),
                  let card = outline.cardsView.shapes.firstIndex(where: { $0.key == "card:\(part.id)" }) else { return false }
            var want: CGColor?
            outline.cardsView.effectiveAppearance.performAsCurrentDrawingAppearance { want = paint.ns.cgColor }
            return shape(key)?.tint == tint && fill == want && fill.alpha > 0 && tray < at && at < card && ui.rowView(second.id, in: outline)?.block == true
        }
        let tint = { "fill \(String(describing: outline.cardsView.fill(of: "card:\(second.id)"))) row \(String(describing: ui.rowView(second.id, in: outline)?.block))" }
        await check("and its tint fills its whole tray, under its subtasks' cards, its header's row drawing none", tinted(Ink.taskSelection, .selected), tint())
        await check("an open block's ring goes round its whole tray, its subtasks too",
                    { () -> Bool in
                        guard let ring = shape("card:\(second.id)")?.rect, let tray = shape("tray:\(second.id)")?.rect else { return false }
                        return abs(ring.insetBy(dx: -2, dy: -2).height - tray.height) < 0.5
                    }(), "ring \(String(describing: shape("card:\(second.id)")?.rect)), tray \(String(describing: shape("tray:\(second.id)")?.rect))")
        TestRun.keyWindow = false
        coordinator.keyboardChanged()
        await check("without the keyboard, the same tray gray, no ring", tinted(Ink.selectionInactive, .inactive) && shape("card:\(second.id)")?.ring == nil, tint())
        // A click on a blocking task's chip selects that task.
        if ui.press(outline, at: ui.taskCell(third.id)?.blockers.windowPoint(of: first.id), on: .blockers) {
            await check("a click on a blocking task's chip selects it", model.selectedTasks == [first.id], "\(model.selectedTasks)")
        }
        await blockedCount(model, ui, outline, coordinator, goal: goal.id, second: second.id, part: part.id, third: third.id)
        // Keys: B asks for a reason, Return blocks; B again unblocks.
        coordinator.select([first.id])
        await ui.settle(0.2)
        await ui.key("b")
        if let field = await ui.found({ ui.popoverWindow("hold-reason")?.firstResponder as? NSTextView }) {
            field.insertText("Needs an answer", replacementRange: NSRange(location: 0, length: 0))
            await ui.key(.return, inPopover: "hold-reason")
            await check("B on a row asks why, and Return blocks it", model.task(first.id)?.blockedReason == "Needs an answer")
            await ui.key("b")
            await check("B on a Blocked row unblocks it", model.task(first.id)?.blocked == false)
        } else {
            fail("B on a row asks why, and Return blocks it", "no popover")
        }
        // A task dropped on a task: the menu, then Add Below.
        let saved = DropMenu.pick
        var offered: [String] = []
        DropMenu.pick = { menu, _ in
            offered = menu.items.map(\.title).filter { !$0.isEmpty }
            return menu.items.first { $0.title == "Add Below T-\(first.id)" }
        }
        let drag = FakeDrag(tasks: [part.id], source: outline)
        ui.drop(drag, on: first.id)
        await ui.until(2) { model.taskTree.parent(of: part.id) == goal.id }
        DropMenu.pick = saved
        await check("a task dropped on a task asks: Subtask, Above, Below, then the links",
              offered.starts(with: ["Add as Subtask of T-\(first.id)", "Add Above T-\(first.id)", "Add Below T-\(first.id)", "Link to T-\(first.id)"])
              && offered.contains("T-\(first.id) Is Blocked by T-\(part.id)") && offered.contains("T-\(part.id) Comes After T-\(first.id)"),
              offered.joined(separator: " | "))
        await check("Add Below puts it right under the task it was dropped on",
              model.taskTree.children(of: goal.id).prefix(2) == [first.id, part.id], "\(model.taskTree.children(of: goal.id))")
        await ui.undo()
        await check("one Undo puts it back", model.taskTree.parent(of: part.id) == second.id)
        // The second and third steps up together, for the drags below.
        model.shiftTasks([second.id, third.id], by: -1)
        await endUndoGroup(model)
        await ui.settle(0.3)
        // The cards hold still under a drag (2026-11-10): the middle of a card takes a dragged task, ringed (its menu
        // asks); its top edge shows a line in the gap above it, where the task would go.
        let targetRow = ui.row(second.id)
        if let card = require("the target row's card", outline.cardFrame(ofRow: targetRow)) {
            let rects = (0..<outline.numberOfRows).map { outline.rect(ofRow: $0) }
            func proposal(at y: CGFloat) -> (operation: NSDragOperation, onto: Bool, ring: Bool, line: CGRect?) {
                let probe = FakeDrag(tasks: [first.id], source: outline, at: outline.convert(NSPoint(x: card.midX, y: y), to: nil))
                let operation = coordinator.validateDrop(probe)
                return (operation, coordinator.proposedOnto == second.id, outline.dropOnto == second.id, outline.cardsView.dropLine)
            }
            let middle = proposal(at: card.midY)
            let edge = proposal(at: card.minY + 2)
            let below = proposal(at: card.maxY - 2)
            await check("a task dragged over the middle of a card goes onto it, the card ringed", middle.operation == .move && middle.onto && middle.ring && middle.line == nil,
                  "\(middle)")
            await check("over its top edge, between cards, a line in the gap above it", edge.operation == .move && !edge.onto && !edge.ring
                  && edge.line.map { $0.midY < card.minY && $0.midY > card.minY - Metric.taskGap && abs($0.minX - card.minX) < 1 } == true, "\(edge) card \(card)")
            await check("near its bottom edge, the task moves below it", below.operation == .move && !below.onto
                  && below.line.map { $0.midY > card.maxY } == true, "\(below)")
            await check("and no card moves while dragging", rects == (0..<outline.numberOfRows).map { outline.rect(ofRow: $0) }
                  && outline.draggingDestinationFeedbackStyle == .none)
            coordinator.dragEnded()
            await ui.settle(0.2)
            await check("the drag's end clears the ring and the line", outline.dropOnto == nil && outline.cardsView.dropLine == nil)
            let image = outline.cardImage(ofRow: targetRow)
            await check("a dragged task's image is its card alone", image?.size == card.size, "\(String(describing: image?.size)) card \(card.size)")
        }
        // ↓ on the list's last task: nothing under it to go to (T-772), it stays selected.
        if let lastTask = (0..<outline.numberOfRows).reversed().lazy.compactMap({ outline.coordinator?.task(atRow: $0) }).first {
            coordinator.select([lastTask])
            await ui.settle(0.3)
            await ui.key(.down)
            await ui.settle(0.4)
            await check("↓ on the last task keeps it selected", model.selectedTasks == [lastTask] && !ui.isTyping, "\(model.selectedTasks) \(ui.responder)")
        } else {
            fail("a last task in the list")
        }
        // The description button: a click selects its task and shows its description.
        model.setDescription(second.id, "What the second step is about.")
        await ui.settle(0.4)
        outline.deselectAll(nil)
        if let note = ui.taskCell(second.id)?.note, !note.isHidden {
            note.performClick(nil)
            await check("a click on a card's description button selects its task and shows its description",
                  model.selectedTasks == [second.id] && model.descriptionShownInOutline(second.id), "\(model.selectedTasks)")
            model.toggleDescription(second.id)
            await ui.settle(0.3)
        } else {
            fail("a card with a description shows its button")
        }
        // N beside a doing subtask of a filtered story: the filter goes off, the new task shows, its title edited (it was
        // added out of sight and left empty in the vault).
        model.setStatus(third.id, .doing)
        model.setStoryFilter(goal.id, true)
        await endUndoGroup(model)
        await ui.settle(0.6)
        coordinator.select([third.id])
        await ui.settle(0.3)
        await ui.key("n")
        await check("N beside a doing subtask of a filtered story: its filter goes off, the new task shows, its title edited",
              model.focusedTask.map { $0 != third.id && ui.row($0) >= 0 } == true && ui.isTyping && model.settings.storyFilter.isEmpty,
              "\(String(describing: model.focusedTask)) \(model.settings.storyFilter)")
        let besides = model.focusedTask
        await ui.key(.escape)
        await check("and Escape drops it, empty", besides.map { model.task($0) == nil } == true,
              besides.flatMap { model.task($0) }.map { "left: title \"\($0.title)\" empty \(model.isEmptyTask($0.id)) shown \(ui.row($0.id)) typing \(ui.isTyping) responder \(String(describing: ui.window.firstResponder)) selected \(model.selectedTasks)" } ?? "-")
        model.setStoryFilter(goal.id, false)
        model.setStatus(third.id, .todo)
        await endUndoGroup(model)
        await ui.settle(0.4)
        // In a task's window, Add Subtask from a card's menu edits the new one there, not on the page.
        await ui.open(.task(goal.id))
        if let sheet = require("the story's window", ui.window.attachedSheet) {
            if let added = require("a subtask added to the third story", model.addSubtask(to: third.id)) {
                model.outlineFocus = .title(added.id, by: 0)
                await check("Add Subtask in a task's window edits the new subtask there, not on the page",
                      (sheet.firstResponder as? NSTextView)?.editedTitle?.task == added.id && (ui.window.firstResponder as? NSTextView)?.editedTitle == nil
                      && model.outlineFocus == nil, "\(String(describing: sheet.firstResponder))")
                model.deleteTasks([added.id])
                await endUndoGroup(model)
            }
        }
        await ui.closeModal()
        // The task's window: ↓ on its last subtask goes to the new subtask's card, ↑ back; a double-click on a subtask's
        // title isn't the description's; Escape in the new subtask closes the window.
        await ui.open(.task(goal.id))
        if let sheet = require("the story's window", ui.window.attachedSheet), let scoped = require("the window's outline coordinator", OutlineCoordinator.scoped(goal.id)),
           let inner = require("the window's outline", ui.inSheet(TaskOutlineView.self)) {
            scoped.selectLast()
            await ui.settle(0.3)
            let lastSub = inner.selectedRow >= 0 ? inner.coordinator?.task(atRow: inner.selectedRow) : nil
            if let down = ui.keyEvent("", [.numericPad, .function], code: 125) { _ = scoped.key(down) }
            await ui.until(2) { sheet.firstResponder is NSTextView }
            let field = (sheet.firstResponder as? NSTextView)?.delegate as? NSTextField
            await check("↓ on the window's last subtask goes to the new subtask's card", field?.identifier?.rawValue == "new-subtask-field"
                  && inner.selectedRowIndexes.isEmpty, "\(String(describing: sheet.firstResponder))")
            if let field = require("the new subtask's field", field), let editor = require("its editor", sheet.firstResponder as? NSTextView) {
                _ = field.delegate?.control?(field, textView: editor, doCommandBy: #selector(NSResponder.moveUp(_:)))
                await check("↑ from it selects the last subtask", lastSub != nil && inner.selectedRow >= 0
                      && inner.coordinator?.task(atRow: inner.selectedRow) == lastSub && sheet.firstResponder === inner)
            }
            // A double-click on a subtask's title, as the window's description would see it: not its.
            if let title = ui.taskCell(first.id, in: inner)?.title, let area = ui.inSheet(EditOnDoubleClick.CatcherView.self),
               let event = ui.mouseEvent(.leftMouseDown, at: title.convert(NSPoint(x: 4, y: title.bounds.midY), to: nil), clicks: 2, in: sheet) {
                let point = area.convert(event.locationInWindow, from: nil)
                await check("a double-click on a subtask's title isn't taken by the window's description", area.take(event) != nil && !model.modalEditingDescription,
                      "catcher visible \(area.visibleRect.integral) has the point \(area.visibleRect.contains(point))")
            } else {
                fail("a subtask's title and the window's description")
            }
            if let fieldView = require("the sheet's first field", ui.inSheet(FocusField.self)) {
                sheet.makeFirstResponder(fieldView)
                await ui.settle(0.3)
                if let editor = sheet.firstResponder as? NSTextView {
                    _ = fieldView.delegate?.control?(fieldView, textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:)))
                }
                await check("Escape in the new subtask closes the window", model.modal == nil, String(describing: model.modal))
            }
        }
        await ui.closeModal()
        // ⌘I in a subtask's title, in the story's window: the subtask opens over it, so Back returns (T-1066).
        await ui.open(.task(goal.id))
        if let scoped = require("the window's outline coordinator", OutlineCoordinator.scoped(goal.id)),
           let inner = require("the window's outline", ui.inSheet(TaskOutlineView.self)),
           let title = require("a subtask's title", ui.taskCell(first.id, in: inner)?.title),
           let event = require("a ⌘I key", ui.keyEvent("i", .command, code: KeyCode.i, in: ui.window.attachedSheet)) {
            _ = scoped.chord(title, first.id, event: event)
            await check("⌘I in a subtask's title opens it over the story's window", model.modal == .task(first.id) && model.modalStack.last == .task(goal.id),
                        "\(String(describing: model.modal)) over \(model.modalStack)")
            model.back()
            await check("and Back returns to the story", model.modal == .task(goal.id), String(describing: model.modal))
        }
        await ui.closeModal()
        // The task's window (T-760): what blocks it in one row under its labels, the reason edited in place, each blocking task
        // with ×; Related tasks keeps After… and what comes after or waits on it.
        for other in [first.id, second.id] where model.task(third.id)?.blockedBy.contains(other) == false { model.addLink(third.id, .blockedBy, other) }
        await ui.open(.task(third.id))
        await check("the task's window has a Blocked row: a chip per blocking task, Block… and Blocked By…, no reason line",
                    ui.anchor("blocker:\(first.id)") != nil && ui.anchor("blocker:\(second.id)") != nil && ui.anchor("blocked-add:Block…") != nil
                    && ui.anchor("blocked-add:Blocked By…") != nil && ui.anchor("blocked-reason") == nil)
        await check("Related tasks lists them no more and keeps After… alone", ui.anchor("relation:\(first.id)") == nil
                    && ui.anchor("relation-add:Blocked By…") == nil && ui.anchor("relation-add:Block…") == nil && ui.anchor("relation-add:After…") != nil)
        await check("the task's window has More and one main action, Start Session… with no session on it",
                    ui.anchor("task-more") != nil && ui.anchor("task-main-action") != nil)
        // × on a blocker's chip takes that link off, one Undo.
        if let chip = require("the blocking task's chip", ui.anchorFrame("blocker:\(second.id)")) {
            await ui.click(NSPoint(x: chip.maxX - Metric.chipHeight / 2, y: chip.midY), inSheet: true)
        }
        await check("× on a blocking task's chip takes it off", model.task(third.id)?.blockedBy == [first.id] && model.modal == .task(third.id),
                    "\(model.task(third.id)?.blockedBy ?? [])")
        model.block(third.id, reason: "Waiting on a decision")
        await endUndoGroup(model)
        await check("Blocked: the reason in its field, × to unblock, and no Block…", ui.anchor("blocked-reason") != nil
                    && ui.anchor("blocked-unblock") != nil && ui.anchor("blocked-add:Block…") == nil && ui.anchor("blocked-add:Blocked By…") != nil)
        // Edit Reason… in the window puts the keyboard in the reason; typed and Return, it's saved as one Undo step.
        model.reasonFocus = third.id
        let editor = { ui.window.attachedSheet?.firstResponder as? NSTextView }
        await check("Edit Reason… in the window puts the keyboard in the reason", editor()?.string == "Waiting on a decision", ui.responder)
        editor()?.insertText("Waiting on Co's answer", replacementRange: NSRange(location: 0, length: editor()?.string.utf16.count ?? 0))
        await ui.key(.return)
        await check("Return saves the reason, the task still blocked", model.task(third.id)?.blockedReason == "Waiting on Co's answer"
                    && model.task(third.id)?.blocked == true, model.task(third.id)?.blockedReason ?? "none")
        await endUndoGroup(model)
        await check("its Undo is Edit Reason", model.undoManager?.undoActionName == "Edit Reason", model.undoManager?.undoActionName ?? "none")
        // Escape drops what was typed, and leaves the window open.
        model.reasonFocus = third.id
        await ui.until(2) { editor()?.string == "Waiting on Co's answer" }
        editor()?.insertText("Never mind", replacementRange: NSRange(location: 0, length: editor()?.string.utf16.count ?? 0))
        await ui.key(.escape)
        await ui.settle(0.4)
        await check("Escape in the reason drops the edit and keeps the window", model.task(third.id)?.blockedReason == "Waiting on Co's answer"
                    && model.modal == .task(third.id), "\(model.task(third.id)?.blockedReason ?? "none") \(String(describing: model.modal))")
        // Emptied, it stays blocked with no reason; × unblocks.
        model.setBlockedReason(third.id, "")
        await check("an emptied reason keeps it blocked, with none", model.task(third.id)?.blocked == true && model.task(third.id)?.blockedReason == nil)
        await ui.click(ui.anchor("blocked-unblock"), inSheet: true)
        await check("× beside the reason unblocks it, and Block… comes back", model.task(third.id)?.blocked == false
                    && ui.anchor("blocked-add:Block…") != nil)
        // An icon button takes a click in its middle, not only on its strokes: the status ring, an empty checkbox (T-487).
        let thirdBody = model.task(third.id)?.body ?? ""
        model.setStatus(third.id, .todo)
        model.setDescription(third.id, "- [ ] one")
        await ui.settle(0.5)
        await ui.click(ui.anchor("modal-status"), inSheet: true)
        await check("a click in the middle of the window's status ring moves it to the next status", model.task(third.id)?.status == .doing,
              String(describing: model.task(third.id)?.status))
        await ui.click(ui.anchor("checkbox:0"), inSheet: true)
        await check("a click in the middle of an empty checkbox ticks it", model.task(third.id)?.body.contains("- [x] one") == true, model.task(third.id)?.body ?? "")
        // A control inside rendered markdown takes both of two quick clicks; the text never edits (T-573).
        await ui.click(ui.anchor("checkbox:0"), count: 2, inSheet: true)
        await ui.settle(0.3)
        await check("two quick clicks on a checkbox untick it and tick it again, and open no editor (T-573)",
                    model.task(third.id)?.body.contains("- [x] one") == true && !model.modalEditingDescription,
                    "\(model.task(third.id)?.body ?? ""), editing \(model.modalEditingDescription)")
        model.saveModalEdits()
        model.setDescription(third.id, thirdBody)
        model.setStatus(third.id, .todo)
        await ui.closeModal()
        // The story's window: its subtasks as the list shows them, the same cards, above its related tasks (2026-11-11).
        await ui.open(.task(goal.id))
        func rows() -> [Int] {
            let scoped = OutlineCoordinator.live.compactMap(\.coordinator).first { $0.root == goal.id }
            return [first.id, second.id, third.id].map { scoped?.row(of: $0) ?? -1 }
        }
        func anchors() -> (NSPoint?, NSPoint?) { (ui.anchor("subtask-outline"), ui.anchor("relation-add:After…")) }
        await check("the task's window shows its subtasks as the list's cards, above its related tasks",
              rows().allSatisfy { $0 >= 0 } && anchors().0 != nil && anchors().1.map { relation in anchors().0.map { $0.y > relation.y } ?? false } == true,
              "rows \(rows()), outline \(String(describing: anchors().0)), relations \(String(describing: anchors().1))")
        // Its cards act as the list's: a row's menu goes through the window's outline.
        await check("a subtask in the window belongs to the window's outline", OutlineCoordinator.owner(of: second.id)?.root == goal.id)
        // The last subtask's open tray closes inside the outline, as far above the new subtask's card as cards are apart (T-483).
        let tail = model.taskTree.children(of: goal.id).last.flatMap { model.addSubtask(to: $0, title: "A part of the last") }
        await endUndoGroup(model)
        // As the user opens it: the window opens on a tray already there.
        await ui.closeModal()
        await ui.open(.task(goal.id))
        func trayGap() -> (gap: CGFloat, text: String) {
            guard let inner = ui.inSheet(TaskOutlineView.self),
                  let bottom = inner.cardsView.shapes.map(\.rect.maxY).max(), let new = ui.anchorFrame("new-subtask") else { return (-1, "no outline or card") }
            let drawn = inner.convert(NSRect(x: 0, y: bottom, width: 1, height: 0), to: nil).minY
            return (bottom > inner.bounds.height + 0.5 ? -1 : drawn - new.maxY, "shapes end \(bottom) in \(inner.bounds.height), new card top \(new.maxY), drawn bottom \(drawn)")
        }
        await ui.until(2) { tail.map { OutlineCoordinator.scoped(goal.id)?.shows($0.id) } == true && trayGap().gap >= Metric.taskGap - 0.5 }
        await check("the last subtask's tray ends a card gap above the new subtask's card", tail != nil && trayGap().gap >= Metric.taskGap - 0.5, trayGap().text)
        if let tail { model.deleteTasks([tail.id]) }
        await endUndoGroup(model)
        await ui.closeModal()
        await check("closed, the page's outline has its rows again", OutlineCoordinator.owner(of: second.id)?.root == nil)
        model.deleteTasks([goal.id])
        await endUndoGroup(model)
        await ui.settle(0.3)
    }

    /// How many tasks under a task are blocked themselves (2026-12-07, Co): "⊖ 2" on a header's second line or in a subtask's
    /// column; a click lists them, a pick selects one and opens its parents.
    static func blockedCount(_ model: AppModel, _ ui: Driver, _ outline: TaskOutlineView, _ coordinator: OutlineCoordinator,
                             goal: Int, second: Int, part: Int, third: Int) async {
        model.block(part, reason: "Waiting on the vendor")
        await endUndoGroup(model)
        await ui.settle(0.3)
        /// Its count, and whether it sits under the title, on a header's second line.
        func count(_ id: Int) -> (count: Int, under: Bool)? {
            guard let cell = taskCell(ui, id), !cell.blockedCount.isHidden else { return nil }
            cell.layoutSubtreeIfNeeded()
            return (cell.blockedCount.count, cell.blockedCount.frame.minY >= cell.title.frame.maxY - 1)
        }
        await check("the story counts its two blocked tasks on its second line, a subtask its one in its column",
                    count(goal).map { $0 == (2, true) } == true && count(second).map { $0 == (1, false) } == true,
                    "story \(String(describing: count(goal))), subtask \(String(describing: count(second)))")
        coordinator.toggleFold(second)
        await ui.settle(0.4)
        let shown = await ui.capturingFaceMenu {
            guard let view = taskCell(ui, goal)?.blockedCount else { return }
            ui.press(outline, at: view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil), on: .blocked)
        }
        let titles = shown?.menu.items.map(\.title) ?? []
        await check("a click on it lists them under “2 Blocked Under T-n”, each with its reason", shown?.id == "blocked:\(goal)"
                    && titles.contains("2 Blocked Under T-\(goal)") && titles.contains { $0.hasPrefix("T-\(part) ") } && titles.contains { $0.hasPrefix("T-\(third) ") },
                    titles.joined(separator: " | "))
        if let menu = shown?.menu, let index = menu.items.firstIndex(where: { $0.title.hasPrefix("T-\(part) ") }) {
            menu.performActionForItem(at: index)
            await ui.settle(0.4)
        }
        await check("a pick selects it and opens its folded parent", model.selectedTasks == [part] && ui.row(part) >= 0,
                    "selected \(model.selectedTasks), row \(ui.row(part))")
        model.unblock(part)
        await endUndoGroup(model)
    }
}
