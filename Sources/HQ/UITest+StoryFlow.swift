import AppKit
import SwiftUI
import HQKit

extension UITest {
    // MARK: Stories: cards, blocks, Blocked and its links (T-372)

    static func storyFlow(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.find(TaskOutlineView.self), let coordinator = outline.coordinator else { return await check("the outline is on the page", false) }
        model.folded = []
        model.search = ""
        guard let goal = model.addTask(status: .todo, title: "Ship the story"),
              let first = model.addSubtask(to: goal.id, title: "First step"),
              let second = model.addSubtask(to: goal.id, title: "Second step"),
              let third = model.addSubtask(to: goal.id, title: "Third step"),
              let part = model.addSubtask(to: second.id, title: "A part of the second") else { return await check("a story to look at", false) }
        await endUndoGroup(model)
        await ui.settle(0.6)
        func index(_ id: Int) -> Int { outline.row(forItem: coordinator.node(.task(id))) }
        func cell(_ id: Int) -> TaskCell? {
            let row = index(id)
            return row >= 0 ? outline.view(atColumn: 1, row: row, makeIfNecessary: true) as? TaskCell : nil
        }
        // The goal heads a tray, its header bare on it; the second step heads a tray inside it; the steps are cards in it.
        await check("a top-level task with subtasks heads a block, a subtask with subtasks a block inside it",
              coordinator.plan.blocks.isSuperset(of: [goal.id, second.id]) && coordinator.plan.depth[goal.id] == 0 && coordinator.plan.depth[part.id] == 2)
        func storyCard(_ id: Int) -> NSRect? { outline.cardFrame(ofRow: index(id)) }
        func placed() -> Bool {
            guard let goalCard = storyCard(goal.id), let firstCard = storyCard(first.id), let partCard = storyCard(part.id) else { return false }
            return abs(firstCard.minX - (goalCard.minX + Metric.storyTrayPadding + Metric.subtaskIndent)) < 0.5 && partCard.minX >= firstCard.minX + Metric.subtaskIndent
                && abs(goalCard.maxX - outline.bounds.width) < 0.5 && abs(firstCard.maxX - (goalCard.maxX - Metric.storyTrayPadding)) < 0.5
        }
        await check("a story's header on its tray's edges, its subtasks the tray's padding and a level in under it, as a block's do",
              placed(), "\(String(describing: storyCard(goal.id))) \(String(describing: storyCard(first.id))) \(String(describing: storyCard(part.id)))")
        await check("two trays and a raised card per task show behind the rows", outline.cardsView.shapes.filter { $0.kind == .tray }.count >= 2
              && outline.cardsView.shapes.contains { $0.kind == .card && abs($0.rect.minY - (storyCard(first.id)?.minY ?? -1)) < 0.5 })
        await check("open, the goal's header is one line: its subtasks show its progress (T-962)", cell(goal.id)?.storyHost == nil && cell(first.id)?.storyHost == nil)
        // A block in a block: each card and tray sits its tray's padding inside it, on the right as on the left (T-445).
        if let piece = model.addSubtask(to: part.id, title: "A piece of the part") {
            await endUndoGroup(model)
            await ui.settle(0.6)
            func misplaced() -> [String] {
                let shapes = outline.cardsView.shapes
                func tray(_ id: Int) -> NSRect? { shapes.first { $0.key == "tray:\(id)" }?.rect }
                return model.taskTree.subtree(of: goal.id).dropFirst().compactMap { id -> String? in
                    guard let parent = model.taskTree.parent(of: id), let outer = tray(parent),
                          let own = coordinator.plan.blocks.contains(id) ? tray(id) : outline.cardFrame(ofRow: index(id)) else { return "T-\(id) not drawn" }
                    let pad = coordinator.plan.depth[parent] == 0 ? Metric.storyTrayPadding : Metric.trayPadding
                    guard abs(outer.maxX - pad - own.maxX) > 0.5 || own.minX + 0.5 < outer.minX + pad else { return nil }
                    return "T-\(id) \(Int(own.minX))–\(Int(own.maxX)) in T-\(parent)'s tray \(Int(outer.minX))–\(Int(outer.maxX))"
                }
            }
            await check("every card and tray in a story sits its tray's padding inside it, right and left, at each level",
                  coordinator.plan.depth[piece.id] == 3 && misplaced().isEmpty, misplaced().joined(separator: "; "))
            model.deleteTasks([piece.id])
            await endUndoGroup(model)
            await ui.settle(0.4)
        } else {
            await check("a block in a block to look at", false)
        }
        // Blocked, with a reason: the glyph stays the status (2026-11-10), the reason under the title; its card keeps a plain edge (T-1005).
        model.block(third.id, reason: "Waiting on a decision")
        await endUndoGroup(model)
        await ui.until(2) { cell(third.id)?.reason.isHidden == false }
        await check("a Blocked task keeps its status glyph and shows its reason under its title", cell(third.id)?.glyph.hold == nil
              && cell(third.id)?.reason.stringValue == "Waiting on a decision" && cell(third.id)?.reason.isHidden == false)
        model.unblock(third.id)
        await endUndoGroup(model)
        // Blocked by a task: a chip per blocking task; no lines (2026-11-10).
        await check("a link the tree already says, or a circle, is refused",
              model.addLink(second.id, .blockedBy, part.id) == .partOf && model.addLink(first.id, .blockedBy, goal.id) == .circle)
        await check("a task can be blocked by another", model.addLink(third.id, .blockedBy, first.id) == nil)
        await endUndoGroup(model)
        // The chip shows once the card is laid out again, a frame after its key.
        await ui.until(2) { cell(third.id).map { $0.blockers.keys == "T-\(first.id)" && !$0.blockers.isHidden } ?? false }
        await check("a task blocked by another shows the other's key in a chip, its glyph still its status",
              cell(third.id)?.glyph.hold == nil && cell(third.id)?.blockers.keys == "T-\(first.id)" && cell(third.id)?.blockers.isHidden == false,
              cell(third.id).map { "keys \($0.blockers.keys) hidden \($0.blockers.isHidden) hold \(String(describing: $0.glyph.hold)) cell \($0.frame.integral) chip \($0.blockers.frame.integral)" } ?? "no cell")
        // After: no arrow; selected, what it comes after stays lit and the rest fades.
        model.addLink(second.id, .after, first.id)
        await endUndoGroup(model)
        outline.deselectAll(nil)
        await ui.settle(0.2)
        // What fades is a card's content, its row; the cards' surfaces never fade (2026-11-11).
        // Read on the page: a row out of view has no row view.
        func dimmed(_ id: Int) -> Bool? {
            let row = outline.row(forItem: coordinator.node(.task(id)))
            ui.show(row: row, in: outline)
            guard row >= 0, let view = outline.rowView(atRow: row, makeIfNecessary: false) else { return nil }
            return view.alphaValue < 1
        }
        let restAtRest = [first.id, second.id, third.id].allSatisfy { dimmed($0) != true }
        coordinator.select(second.id)
        ui.window.makeFirstResponder(outline)
        await ui.settle(0.3)
        if ui.window.isKeyWindow {
            func lit() -> Set<Int> { coordinator.lit() ?? [] }
            await check("selected, a task lights what it comes after, its parent and its subtasks; the rest fades",
                  restAtRest && lit().isSuperset(of: [second.id, first.id, goal.id, part.id]) && dimmed(first.id) == false && dimmed(third.id) == true,
                  "lit \(lit().sorted()), first \(String(describing: dimmed(first.id))), third \(String(describing: dimmed(third.id)))")
            coordinator.select(third.id)
            await ui.settle(0.3)
            await check("selected, a blocked task lights what blocks it", coordinator.lit()?.contains(first.id) == true)
        } else {
            // A background run's window is never key: as when the user is in another app, nothing fades.
            await check("while HQ's window isn't key, a selection fades nothing", restAtRest && coordinator.lit() == nil
                        && [first.id, second.id, third.id].allSatisfy { dimmed($0) != true },
                        "rest \(restAtRest) lit \(String(describing: coordinator.lit())) dimmed \([first.id, second.id, third.id].map(dimmed)) key \(ui.window.isKeyWindow) keyboard \(outline.hasKeyboard)")
            skip("selected, a task lights what it comes after, its parent and its subtasks; the rest fades")
            coordinator.select(third.id)
            await ui.settle(0.3)
        }
        // A click on a blocking task's chip selects that task.
        if let point = cell(third.id)?.blockers.windowPoint(of: first.id), let click = ui.mouseDown(point, clicks: 1) {
            outline.mouseDown(with: click)
            await ui.settle(0.4)
            await check("a click on a blocking task's chip selects it", model.selectedTasks == [first.id], "\(model.selectedTasks)")
        } else {
            await check("a click on a blocking task's chip selects it", false, "no chip")
        }
        await check("the order stays the user's: neither link moved a task",
              model.taskTree.children(of: goal.id) == [first.id, second.id, third.id])
        // Keys: B asks for a reason, Return blocks; B again unblocks.
        coordinator.select(first.id)
        await ui.settle(0.2)
        await ui.key("b")
        await ui.settle(0.6)
        if let picker = ui.popoverWindow("hold-reason"), let field = picker.firstResponder as? NSTextView {
            field.insertText("Needs an answer", replacementRange: NSRange(location: 0, length: 0))
            await ui.key(.return, inPopover: "hold-reason")
            await ui.until(2) { model.task(first.id)?.blocked == true }
            await check("B on a row asks why, and Return blocks it", model.task(first.id)?.blockedReason == "Needs an answer")
            await ui.key("b")
            await ui.until(2) { model.task(first.id)?.blocked == false }
            await check("B on a Blocked row unblocks it", model.task(first.id)?.blocked == false)
        } else {
            await tableCheck(ui, "B on a row asks why, and Return blocks it", false, "no popover")
        }
        // A task dropped on a task: the menu, then Add Below.
        let saved = OutlineCoordinator.pickDropChoice
        var offered: [String] = []
        OutlineCoordinator.pickDropChoice = { menu, _ in
            offered = menu.items.map(\.title).filter { !$0.isEmpty }
            return menu.items.first { $0.title == "Add Below T-\(first.id)" }
        }
        let drag = FakeDrag(tasks: [part.id], source: outline)
        _ = coordinator.outlineView(outline, acceptDrop: drag, item: coordinator.node(.task(first.id)), childIndex: NSOutlineViewDropOnItemIndex)
        await ui.until(2) { model.taskTree.parent(of: part.id) == goal.id }
        OutlineCoordinator.pickDropChoice = saved
        await check("a task dropped on a task asks: Subtask, Above, Below, then the links",
              offered.starts(with: ["Add as Subtask of T-\(first.id)", "Add Above T-\(first.id)", "Add Below T-\(first.id)", "Link to T-\(first.id)"])
              && offered.contains("T-\(first.id) Is Blocked by T-\(part.id)") && offered.contains("T-\(part.id) Comes After T-\(first.id)"),
              offered.joined(separator: " | "))
        await check("Add Below puts it right under the task it was dropped on",
              model.taskTree.children(of: goal.id).prefix(2) == [first.id, part.id], "\(model.taskTree.children(of: goal.id))")
        model.undoManager?.undo()
        await ui.until(2) { model.taskTree.parent(of: part.id) == second.id }
        await check("one Undo puts it back", model.taskTree.parent(of: part.id) == second.id)
        // Siblings move together in the model (the outline selects one row at a time since 2026-11-10).
        model.shiftTasks([second.id, third.id], by: -1)
        await endUndoGroup(model)
        await ui.settle(0.3)
        await check("siblings moved up together keep their order", model.taskTree.children(of: goal.id) == [second.id, third.id, first.id],
              "\(model.taskTree.children(of: goal.id))")
        // The cards hold still under a drag (2026-11-10): the middle of a card takes a dragged task, ringed (its menu
        // asks); its top edge shows a line in the gap above it, where the task would go.
        let targetRow = index(second.id)
        if let card = require("the target row's card", outline.cardFrame(ofRow: targetRow)) {
            let rects = (0..<outline.numberOfRows).map { outline.rect(ofRow: $0) }
            func proposal(at y: CGFloat, item: Any?, index: Int) -> (operation: NSDragOperation, onto: Bool, ring: Bool, line: CGRect?) {
                let probe = FakeDrag(tasks: [first.id], source: outline, at: outline.convert(NSPoint(x: card.midX, y: y), to: nil))
                let operation = coordinator.outlineView(outline, validateDrop: probe, proposedItem: item, proposedChildIndex: index)
                return (operation, coordinator.proposedOnto == second.id, outline.dropOnto == second.id, outline.cardsView.dropLine)
            }
            let at = model.taskTree.children(of: goal.id).firstIndex(of: second.id) ?? 0
            let middle = proposal(at: card.midY, item: coordinator.node(.task(goal.id)), index: at)
            let edge = proposal(at: card.minY + 2, item: coordinator.node(.task(goal.id)), index: at)
            // AppKit proposing the row itself, near its bottom: below the card, not refused.
            let below = proposal(at: card.maxY - 2, item: coordinator.node(.task(second.id)), index: NSOutlineViewDropOnItemIndex)
            await check("a task dragged over the middle of a card goes onto it, the card ringed", middle.operation == .move && middle.onto && middle.ring && middle.line == nil,
                  "\(middle)")
            await check("over its top edge, between cards, a line in the gap above it", edge.operation == .move && !edge.onto && !edge.ring
                  && edge.line.map { $0.midY < card.minY && $0.midY > card.minY - Metric.taskGap && abs($0.minX - card.minX) < 1 } == true, "\(edge) card \(card)")
            await check("AppKit proposing the card near its bottom moves the task below it", below.operation == .move && !below.onto
                  && below.line.map { $0.midY > card.maxY } == true, "\(below)")
            await check("and no card moves while dragging", rects == (0..<outline.numberOfRows).map { outline.rect(ofRow: $0) }
                  && outline.draggingDestinationFeedbackStyle == .none)
            coordinator.dragEnded()
            await ui.settle(0.2)
            await check("the drag's end clears the ring and the line", outline.dropOnto == nil && outline.cardsView.dropLine == nil)
            let image = outline.cardImage(ofRow: targetRow)
            await check("a dragged task's image is its card alone", image?.size == card.size, "\(String(describing: image?.size)) card \(card.size)")
        }
        func keyDown(_ code: UInt16, _ characters: String = "") -> NSEvent? {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: code >= 123 && code <= 126 ? [.numericPad, .function] : [],
                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: ui.window.windowNumber, context: nil,
                             characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
        }
        // Space opens the selected task's window, as before (2026-11-10: no Quick Look).
        coordinator.select(second.id)
        await ui.settle(0.3)
        await ui.key(" ")
        await ui.until(2) { model.modal == .task(second.id) }
        await check("Space opens the selected task", model.modal == .task(second.id), String(describing: model.modal))
        model.closeModal()
        await ui.settle(0.5)
        // ↓ on the list's last task: nothing under it to go to (T-772), it stays selected.
        if let lastTask = (0..<outline.numberOfRows).reversed().lazy.compactMap({ (outline.item(atRow: $0) as? OutlineNode)?.task }).first {
            coordinator.select(lastTask)
            await ui.settle(0.3)
            await ui.key(.down)
            await ui.settle(0.4)
            await check("↓ on the last task keeps it selected", model.selectedTasks == [lastTask] && !ui.isTyping, "\(model.selectedTasks) \(ui.responder)")
        } else {
            await check("a last task in the list", false)
        }
        // The description button: a click selects its task and shows its description.
        model.setDescription(second.id, "What the second step is about.")
        await ui.settle(0.4)
        outline.deselectAll(nil)
        if let note = cell(second.id)?.note, !note.isHidden {
            note.performClick(nil)
            await ui.settle(0.4)
            await check("a click on a card's description button selects its task and shows its description",
                  model.selectedTasks == [second.id] && model.descriptionShownInOutline(second.id), "\(model.selectedTasks)")
            model.toggleDescription(second.id)
            await ui.settle(0.3)
        } else {
            await check("a card with a description shows its button", false)
        }
        // N beside a doing subtask of a filtered story: the filter goes off, the new task shows, its title edited (it was
        // added out of sight and left empty in the vault).
        model.setStatus(third.id, .doing)
        model.setStoryFilter(goal.id, true)
        await endUndoGroup(model)
        await ui.settle(0.6)
        coordinator.select(third.id)
        await ui.settle(0.3)
        await ui.key("n")
        await ui.settle(0.6)
        await check("N beside a doing subtask of a filtered story: its filter goes off, the new task shows, its title edited",
              model.focusedTask.map { $0 != third.id && index($0) >= 0 } == true && ui.isTyping && model.storyFilter.isEmpty,
              "\(String(describing: model.focusedTask)) \(model.storyFilter)")
        let besides = model.focusedTask
        await ui.key(.escape)
        await ui.until(2) { besides.map { model.task($0) == nil } ?? true }
        await check("and Escape drops it, empty", besides.map { model.task($0) == nil } == true,
              besides.flatMap { model.task($0) }.map { "left: title \"\($0.title)\" empty \(model.isEmptyTask($0.id)) shown \(index($0.id)) typing \(ui.isTyping) responder \(String(describing: ui.window.firstResponder)) selected \(model.selectedTasks)" } ?? "-")
        model.setStoryFilter(goal.id, false)
        model.setStatus(third.id, .todo)
        await endUndoGroup(model)
        await ui.settle(0.4)
        // In a task's window, moves keep a subtask in it; Add Subtask from a card's menu edits the new one there, not on the page.
        model.open(.task(goal.id))
        await ui.until(2) { ui.window.attachedSheet != nil }
        await ui.settle(0.8)
        if let sheet = ui.window.attachedSheet, let top = model.taskTree.children(of: goal.id).first {
            model.outdentTasks([top])
            model.shiftTasks([top], by: -1)
            await endUndoGroup(model)
            await ui.settle(0.4)
            await check("in a task's window, ⇧← and ⇧↑ never take a subtask out of it", model.taskTree.parent(of: top) == goal.id && model.modal == .task(goal.id),
                  "parent \(String(describing: model.taskTree.parent(of: top)))")
            if let added = require("a subtask added to the third story", model.addSubtask(to: third.id)) {
                model.outlineFocus = .title(added.id, by: 0)
                await ui.until(2) { (sheet.firstResponder as? NSTextView)?.editedTitle?.task == added.id }
                await check("Add Subtask in a task's window edits the new subtask there, not on the page",
                      (sheet.firstResponder as? NSTextView)?.editedTitle?.task == added.id && (ui.window.firstResponder as? NSTextView)?.editedTitle == nil
                      && model.outlineFocus == nil, "\(String(describing: sheet.firstResponder))")
                model.deleteTasks([added.id])
                await endUndoGroup(model)
            }
        }
        model.closeModal()
        await ui.settle(0.5)
        // The task's window: ↓ on its last subtask goes to the new subtask's card, ↑ back; a double-click on a subtask's
        // title isn't the description's; Escape in the new subtask closes the window.
        model.open(.task(goal.id))
        await ui.until(2) { ui.window.attachedSheet != nil }
        await ui.settle(0.8)
        if let sheet = ui.window.attachedSheet, let scoped = OutlineCoordinator.scoped(goal.id), let inner = ui.find(TaskOutlineView.self, in: sheet.contentView) {
            scoped.selectLast()
            await ui.settle(0.3)
            let lastSub = inner.selectedRow >= 0 ? (inner.item(atRow: inner.selectedRow) as? OutlineNode)?.task : nil
            if let down = keyDown(125) { _ = scoped.key(down) }
            await ui.until(2) { sheet.firstResponder is NSTextView }
            let field = (sheet.firstResponder as? NSTextView)?.delegate as? NSTextField
            await check("↓ on the window's last subtask goes to the new subtask's card", field?.identifier?.rawValue == "new-subtask-field"
                  && inner.selectedRowIndexes.isEmpty, "\(String(describing: sheet.firstResponder))")
            if let field, let editor = sheet.firstResponder as? NSTextView {
                _ = field.delegate?.control?(field, textView: editor, doCommandBy: #selector(NSResponder.moveUp(_:)))
                await ui.settle(0.3)
                await check("↑ from it selects the last subtask", lastSub != nil && inner.selectedRow >= 0
                      && (inner.item(atRow: inner.selectedRow) as? OutlineNode)?.task == lastSub && sheet.firstResponder === inner)
            }
            // A double-click on a subtask's title, as the window's description would see it: not its.
            let firstRow = inner.row(forItem: scoped.node(.task(first.id)))
            if firstRow >= 0, let title = (inner.view(atColumn: 1, row: firstRow, makeIfNecessary: true) as? TaskCell)?.title,
               let area = ui.find(EditOnDoubleClick.CatcherView.self, in: sheet.contentView),
               let event = NSEvent.mouseEvent(with: .leftMouseDown, location: title.convert(NSPoint(x: 4, y: title.bounds.midY), to: nil), modifierFlags: [],
                                              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: sheet.windowNumber, context: nil,
                                              eventNumber: 0, clickCount: 2, pressure: 1) {
                let point = area.convert(event.locationInWindow, from: nil)
                await check("a double-click on a subtask's title isn't taken by the window's description", area.take(event) != nil && !model.modalEditingDescription,
                      "catcher visible \(area.visibleRect.integral) has the point \(area.visibleRect.contains(point))")
            } else {
                await check("a subtask's title and the window's description", false)
            }
            if let fieldView = require("the sheet's first field", ui.find(FocusField.self, in: sheet.contentView)) {
                sheet.makeFirstResponder(fieldView)
                await ui.settle(0.3)
                if let editor = sheet.firstResponder as? NSTextView {
                    _ = fieldView.delegate?.control?(fieldView, textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:)))
                }
                await ui.until(2) { model.modal == nil }
                await check("Escape in the new subtask closes the window", model.modal == nil, String(describing: model.modal))
            }
        } else {
            await check("the task's window and its subtasks", false)
        }
        model.closeModal()
        await ui.settle(0.5)
        // The task's window (T-760): what blocks it in one row under its labels, the reason edited in place, each blocking task
        // with ×; Related tasks keeps After… and what comes after or waits on it.
        for other in [first.id, second.id] where model.task(third.id)?.blockedBy.contains(other) == false { model.addLink(third.id, .blockedBy, other) }
        model.open(.task(third.id))
        await ui.until(2) { ui.window.attachedSheet != nil }
        await ui.settle(0.8)
        await check("the task's window has a Blocked row: a chip per blocking task, Block… and Blocked By…, no reason line",
                    ui.anchor("blocker:\(first.id)") != nil && ui.anchor("blocker:\(second.id)") != nil && ui.anchor("blocked-add:Block…") != nil
                    && ui.anchor("blocked-add:Blocked By…") != nil && ui.anchor("blocked-reason") == nil)
        await check("Related tasks lists them no more and keeps After… alone", ui.anchor("relation:\(first.id)") == nil
                    && ui.anchor("relation-add:Blocked By…") == nil && ui.anchor("relation-add:Block…") == nil && ui.anchor("relation-add:After…") != nil)
        await check("the task's window has More and one main action, Start Session… with no session on it",
                    ui.anchor("task-more") != nil && ui.anchor("task-main-action") != nil)
        // × on a blocker's chip takes that link off, one Undo.
        if let chip = ui.anchorFrame("blocker:\(second.id)") {
            await ui.click(NSPoint(x: chip.maxX - Metric.chipHeight / 2, y: chip.midY), inSheet: true)
        }
        await ui.until(2) { model.task(third.id)?.blockedBy.contains(second.id) == false }
        await check("× on a blocking task's chip takes it off", model.task(third.id)?.blockedBy == [first.id] && model.modal == .task(third.id),
                    "\(model.task(third.id)?.blockedBy ?? [])")
        model.block(third.id, reason: "Waiting on a decision")
        await endUndoGroup(model)
        await ui.until(2) { ui.anchor("blocked-reason") != nil }
        await check("Blocked: the reason in its field, × to unblock, and no Block…", ui.anchor("blocked-reason") != nil
                    && ui.anchor("blocked-unblock") != nil && ui.anchor("blocked-add:Block…") == nil && ui.anchor("blocked-add:Blocked By…") != nil)
        // Edit Reason… in the window puts the keyboard in the reason; typed and Return, it's saved as one Undo step.
        model.reasonFocus = third.id
        await ui.until(2) { (ui.window.attachedSheet?.firstResponder as? NSTextView)?.string == "Waiting on a decision" }
        let editor = { ui.window.attachedSheet?.firstResponder as? NSTextView }
        await check("Edit Reason… in the window puts the keyboard in the reason", editor()?.string == "Waiting on a decision", ui.responder)
        editor()?.insertText("Waiting on Co's answer", replacementRange: NSRange(location: 0, length: editor()?.string.utf16.count ?? 0))
        await ui.key(.return)
        await ui.until(2) { model.task(third.id)?.blockedReason == "Waiting on Co's answer" }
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
        await ui.settle(0.3)
        await check("an emptied reason keeps it blocked, with none", model.task(third.id)?.blocked == true && model.task(third.id)?.blockedReason == nil)
        await ui.click(await ui.steadyAnchor("blocked-unblock"), inSheet: true)
        await ui.until(2) { model.task(third.id)?.blocked == false }
        await check("× beside the reason unblocks it, and Block… comes back", model.task(third.id)?.blocked == false
                    && ui.anchor("blocked-add:Block…") != nil)
        // An icon button takes a click in its middle, not only on its strokes: the status ring, an empty checkbox (T-487).
        let thirdBody = model.task(third.id)?.body ?? ""
        model.setStatus(third.id, .todo)
        model.setDescription(third.id, "- [ ] one")
        await ui.settle(0.5)
        await ui.click(ui.anchor("modal-status"), inSheet: true)
        await ui.until(2) { model.task(third.id)?.status == .doing }
        await check("a click in the middle of the window's status ring moves it to the next status", model.task(third.id)?.status == .doing,
              String(describing: model.task(third.id)?.status))
        await ui.click(ui.anchor("checkbox:0"), inSheet: true)
        await ui.until(2) { model.task(third.id)?.body.contains("- [x] one") == true }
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
        model.closeModal()
        await ui.settle(0.5)
        // The story's window: its subtasks as the list shows them, the same cards, above its related tasks (2026-11-11).
        model.open(.task(goal.id))
        await ui.until(2) { ui.window.attachedSheet != nil }
        await ui.settle(1)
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
        model.closeModal()
        await ui.settle(0.5)
        model.open(.task(goal.id))
        await ui.until(2) { ui.window.attachedSheet != nil }
        await ui.settle(1)
        func trayGap() -> (gap: CGFloat, text: String) {
            guard let sheet = ui.window.attachedSheet, let inner = ui.find(TaskOutlineView.self, in: sheet.contentView),
                  let bottom = inner.cardsView.shapes.map(\.rect.maxY).max(), let new = ui.anchorFrame("new-subtask") else { return (-1, "no outline or card") }
            let drawn = inner.convert(NSRect(x: 0, y: bottom, width: 1, height: 0), to: nil).minY
            return (bottom > inner.bounds.height + 0.5 ? -1 : drawn - new.maxY, "shapes end \(bottom) in \(inner.bounds.height), new card top \(new.maxY), drawn bottom \(drawn)")
        }
        await ui.until(2) { tail.map { OutlineCoordinator.scoped(goal.id)?.shows($0.id) } == true && trayGap().gap >= Metric.taskGap - 0.5 }
        await check("the last subtask's tray ends a card gap above the new subtask's card", tail != nil && trayGap().gap >= Metric.taskGap - 0.5, trayGap().text)
        if let tail { model.deleteTasks([tail.id]) }
        await endUndoGroup(model)
        model.closeModal()
        await ui.settle(0.5)
        await check("closed, the page's outline has its rows again", OutlineCoordinator.owner(of: second.id)?.root == nil)
        model.deleteTasks([goal.id])
        await endUndoGroup(model)
        await ui.settle(0.3)
    }
}
