import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    /// A row's description toggle sits after its title, the hover actions don't repeat it; the grip and the dot keep apart.
    static func rowControls(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.outline, let coordinator = outline.coordinator else { return fail("the outline is on the page") }
        model.settings.folded = []
        model.search = ""
        guard let plain = model.addTask(status: .todo, title: "No description"),
              let noted = model.addTask(status: .todo, title: "With a description, and a title long enough to run under its buttons at the end of its card, whatever the width of the window, on and on until it is cut", body: "Some words.") else { return fail("tasks for the toggle") }
        await endUndoGroup(model)
        await ui.settle(0.5)
        func row(_ id: Int) async -> (row: OutlineRowView, cell: TaskCell, faces: FacesCell)? {
            let index = ui.row(id)
            guard index >= 0 else { return nil }
            ui.show(row: index, in: outline)
            await ui.settle(0.2)
            guard let row = ui.rowView(id), let cell = ui.taskCell(id, make: false), let faces = ui.facesCell(id, make: false) else { return nil }
            return (row, cell, faces)
        }
        guard let quiet = await row(plain.id), let full = await row(noted.id) else { return fail("the rows are on the page") }
        // At rest a card shows no button; under the pointer, its description button when it has a description (2026-12-07, Co).
        func buttons(_ cell: TaskCell) -> [NSButton] {
            let shown = cell.subviews.compactMap { $0 as? NSButton }.filter { !$0.isHidden && ($0.layer?.opacity ?? 1) > 0 }
            return shown + (cell.zone.shown ? cell.zone.subviews.compactMap { $0 as? NSButton }.filter { !$0.isHidden } : [])
        }
        let atRest = buttons(full.cell) + buttons(quiet.cell)
        enter(full.row, true, ui)
        enter(quiet.row, true, ui)
        let hovered = (buttons(full.cell).map { $0 === full.cell.note }, buttons(quiet.cell).isEmpty)
        enter(full.row, false, ui)
        enter(quiet.row, false, ui)
        await check("at rest a card shows no button; under the pointer, its description button when it has a description",
              atRest.isEmpty && hovered.0 == [true] && hovered.1, atRest.compactMap(\.toolTip).joined(separator: ", "))
        // Its buttons keep no room: under the pointer they sit over the title's end, which fades out under them; a click there
        // goes to the button, or in the fade to the card, never to the covered title (2026-12-07, Co).
        enter(full.row, true, ui)
        await ui.settle(0.3)
        let cell = full.cell
        func press(_ x: CGFloat) -> TaskOutlineView.Press { outline.press(at: cell.convert(NSPoint(x: x, y: cell.note.frame.midY), to: nil)) }
        let over = cell.title.frame.maxX > cell.note.frame.minX
        let onButton = press(cell.note.frame.midX)
        let inFade = press(cell.note.frame.minX - Space.sm - Metric.zoneFade / 2)
        let masked = cell.title.layer?.mask != nil
        enter(full.row, false, ui)
        await ui.settle(0.3)
        let unmasked = cell.title.layer?.mask == nil
        var buttonHit = false
        if case .control(let view) = onButton { buttonHit = view === cell.note }
        await check("its description button sits over its title's end, which fades under it; a click there takes the button, in the fade the card",
                    over && masked && buttonHit && inFade.kind == .row && unmasked,
                    "over \(over), masked \(masked), button \(onButton.kind), fade \(inFade.kind), unmasked after \(unmasked)")
        // One face per row, the same open or folded: the task's own session, never a subtask's (T-346).
        let ranked = model.byImportance(model.gridSessions)
        if let top = ranked.first, let low = ranked.last, top.id != low.id, let sub = model.addSubtask(to: plain.id, title: "Under it") {
            model.link(task: plain.id, session: low.id)
            model.link(task: sub.id, session: top.id)
            model.setFold(plain.id, .all)
            await endUndoGroup(model)
            // Each judged on the row as it stands, the subtask's row shown or folded away first.
            var face: String?
            await check("a task shows its own session's face, open", face ?? "-") {
                face = await row(plain.id)?.faces.shownSession
                return ui.row(sub.id) >= 0 && face == low.id
            }
            // The session alone changes, no task: the row's face follows, as the outline follows what its rows read.
            if var renamed = model.session(low.id) {
                renamed.customName = "Renamed under its face"
                model.put(renamed)
                func label() -> String { ui.facesCell(plain.id, make: false)?.subviews.compactMap(\.toolTip).joined(separator: " ") ?? "-" }
                await check("a row's face follows a change to its session alone", label()) { label().contains("Renamed under its face") }
                model.put(low)
            }
            model.setFold(plain.id, .hidden)
            await check("and folded", face ?? "-") {
                face = await row(plain.id)?.faces.shownSession
                return ui.row(sub.id) < 0 && face == low.id
            }
            // Its parent's session too: every card shows its face (T-452).
            model.setFold(plain.id, .all)
            model.unlink(task: sub.id, session: top.id)
            model.link(task: sub.id, session: low.id)
            await endUndoGroup(model)
            await check("a subtask shows its session's face when it's its parent's too (T-452)", face ?? "-") {
                face = await row(sub.id)?.faces.shownSession
                return face == low.id
            }
            model.unlink(task: sub.id, session: low.id)
            model.unlink(task: plain.id, session: low.id)
            model.deleteTasks([sub.id])
            await endUndoGroup(model)
            await ui.settle(0.4)
        } else {
            fail("two sessions and a subtask for the face check")
        }
        // Rows hold still until AppKit ends a drag, also once the button is up: a drop elsewhere changes the model before the
        // drag's end, and AppKit then closes its drop gap on the rows it had (T-353, a crash).
        // The button as the test says, never the user's own mouse beside the run.
        DragHold.buttonDown = { false }
        let rowsBefore = outline.numberOfRows
        coordinator.dragBegan([plain.id])
        let added = model.addTask(status: .todo, title: "Added mid-drag")
        await ui.settle(0.8)
        await check("rows hold still while a drag ends, the button up", outline.numberOfRows == rowsBefore && coordinator.dragged == [plain.id],
              "\(rowsBefore) → \(outline.numberOfRows) rows, dragged \(coordinator.dragged)")
        coordinator.dragEnded()
        await check("and move once it ended", outline.numberOfRows > rowsBefore && added.map { ui.row($0.id) >= 0 } == true)
        // A drag whose end never comes lets the rows go 3 s after the button is up.
        coordinator.dragBegan([plain.id])
        AppLog.expected.append("a drag of [\(plain.id)] never ended")
        if let late = model.addTask(status: .todo, title: "Added after a lost drag") {
            await ui.wait(1)
            let held = !coordinator.dragged.isEmpty
            await ui.until(4) { coordinator.dragged.isEmpty }
            await check("a drag that never ends holds the rows 3 s, no more",
                        held && coordinator.dragged.isEmpty && ui.row(late.id) >= 0 && AppLog.expected.isEmpty)
            AppLog.expected = []
            model.deleteTasks([late.id])
        }
        DragHold.buttonDown = { NSEvent.pressedMouseButtons & 1 != 0 }
        if let added { model.deleteTasks([added.id]) }
        await endUndoGroup(model)
        await ui.settle(0.4)
        // A title being edited takes the row's width at once, also when the keyboard goes straight from another title (T-351).
        coordinator.beginEditing(noted.id)
        await ui.settle(0.3)
        if let target = require("the plain task's row", await row(plain.id)) {
            ui.window.makeFirstResponder(target.cell.title)
            await ui.settle(0.3)
            if let edited = require("the plain task's row, its title edited", await row(plain.id)) {
                let room = edited.cell.bounds.width - TaskCell.titleX(edited.cell.stack.size)
                await check("a title edited straight after another takes the row's width", edited.cell.title.currentEditor() != nil
                      && edited.cell.title.frame.width > room / 2, "\(edited.cell.title.frame.width) of \(room)")
            }
            // ⌥Return in a title being edited: no line break (T-780).
            if let editor = require("the plain task's title editor", (await row(plain.id))?.cell.title.currentEditor() as? NSTextView) {
                editor.doCommand(by: #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)))
                await ui.settle(0.2)
                await check("⌥Return in a title being edited puts no line break (T-780)", !editor.string.contains(where: \.isNewline), editor.string)
            }
        }
        ui.window.makeFirstResponder(outline)
        await ui.settle(0.3)
        // Link… on a row: the link picker opens under it, in its own popover (T-298). The row is on screen, as when right-clicked.
        _ = await row(plain.id)
        model.showLinkPicker(plain.id)
        await check("Link… on a task's row opens the link picker under it", ui.popoverWindow("link-picker") != nil && outline.selectedRowIndexes.count == 1,
              "row \(ui.row(plain.id)), \(UITest.anchors["link-picker", default: []].compactMap(\.view).count) pickers, selected \(outline.selectedRowIndexes.count), modal \(String(describing: model.modal))")
        ui.popoverWindow("link-picker")?.close()
        await ui.settle(0.3)
        // Blocked By…: ↓ past the rows in view scrolls the highlighted one into view (T-1069).
        let many = (1...12).compactMap { model.addTask(status: .todo, title: "Hold scroll \($0)")?.id }
        await endUndoGroup(model)
        model.showHoldPicker(plain.id, .blockedBy)
        if let picker = require("Blocked By…'s picker", await ui.found { ui.popoverWindow("hold-picker") }) {
            if let search = require("the keyboard in Blocked By…'s search", await ui.keyboardText { picker }) {
                search.insertText("Hold scroll", replacementRange: NSRange(location: 0, length: 0))
                await ui.settle(0.3)
                let matches = HoldPicker.matches(model, task: plain.id, kind: .blockedBy, query: "Hold scroll")
                for _ in 1..<matches.count { await ui.key(.down, inPopover: "hold-picker") }
                await check("Blocked By…'s highlighted row stays in view as ↓ moves it (T-1069)", {
                    guard let last = matches.last, let row = UITest.anchors["hold-match:T-\(last)", default: []].compactMap(\.view).first(where: { $0.window === picker }),
                          let scroll = row.enclosingScrollView else { return false }
                    return scroll.convert(scroll.bounds, to: nil).insetBy(dx: -1, dy: -1).contains(row.convert(row.bounds, to: nil))
                }(), "\(matches.count) matches")
            }
            picker.close()
        }
        model.deleteTasks(many)
        await ui.settle(0.3)
        // A reminder that links the task: its mark before the title, the title after it (T-311).
        let reminder = model.remind("Look at it again", at: .now.addingTimeInterval(3600), links: [ModalRoute.task(plain.id).selectionKey])
        await ui.until(3) { ui.taskCell(plain.id, make: false)?.reminderMark.isHidden == false }
        if let listed = await row(plain.id) {
            let mark = listed.cell.reminderMark
            // After the key, on the first line, before the title.
            let cell = listed.cell
            let placed = abs(mark.frame.midY - cell.key.frame.midY) < 1 && cell.title.frame.minX >= mark.frame.maxX
            await check("a reminder that links a task shows after its key, on its first line", !mark.isHidden && mark.frame.minX >= cell.key.frame.maxX && placed
                  && (mark.toolTip ?? "").contains("Look at it again"), "\(mark.isHidden) \(mark.frame) key \(cell.key.frame) title \(cell.title.frame)")
        } else {
            fail("the task's row for its reminder")
        }
        model.removeNotice(reminder.id)
        await ui.settle(0.4)
        if let listed = await row(plain.id) { await check("and leaves with the reminder", listed.cell.reminderMark.isHidden) } else { fail("the task's row after its reminder left") }
        model.deleteTasks([plain.id, noted.id])
        await endUndoGroup(model)
        await ui.settle(0.3)
    }
}
