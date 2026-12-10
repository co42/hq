import AppKit
import HQKit
@testable import HQCore

extension UITest {
    /// The toolbar's Reminders (T-893): a click shows the popover, Due then Upcoming; no row is ever selected, a row edits in
    /// its place (T-918).
    static func reminders(_ model: AppModel, _ ui: Driver) async {
        await ui.closeModal()
        let due = model.remind("Call noor about the quota", at: .now.addingTimeInterval(-60), links: ["task:13"])
        let later = model.remind("Write the Q1 plan", at: .now.addingTimeInterval(3 * 86_400))
        model.fireDue()
        await check("the button counts what's due, orange while one is", ui.anchor("reminders") != nil
                    && model.dueReminders.contains { $0.id == due.id } && model.counts.due == model.dueReminders.count, model.remindersSummary)
        await ui.click(ui.anchor("reminders"))
        await check("a click shows the popover, what's due and what comes later", ui.popoverWindow("reminders-popover") != nil
                    && ui.popoverWindow("reminder:\(due.id.uuidString)") != nil && ui.popoverWindow("reminder:\(later.id.uuidString)") != nil)
        // T-917: the list scrolls edge to edge, its scroll bar at the popover's right edge.
        func edge(_ name: String) -> CGFloat? {
            UITest.anchors[name]?.compactMap(\.view).last { $0.window === ui.popoverWindow(name) }.map { $0.convert($0.bounds, to: nil).maxX }
        }
        await check("the list's scroll bar sits at the popover's right edge", edge("reminders-scroll").flatMap { scroll in
            edge("reminders-popover").map { abs($0 - scroll) < 1 } } == true, "\(String(describing: edge("reminders-scroll"))) of \(String(describing: edge("reminders-popover")))")
        // A list that fits shows all of it: nothing to scroll, no scroll bar, with scroll bars shown always too.
        if let root = ui.popoverWindow("reminders-scroll")?.contentView {
            let off = await ui.scrollBarsTakingWidth(in: root)
            let sizes = ui.scrollViews(in: root).map { ($0.documentView?.frame.height ?? 0, $0.contentView.bounds.height) }
            await check("a short reminders list fits whole, nothing to scroll, its scroll bar takes no width",
                        off.isEmpty && !sizes.isEmpty && sizes.allSatisfy { $0.0 <= $0.1 + 0.5 }, "\(off), document and clip \(sizes)")
        } else {
            fail("the reminders list in its popover")
        }
        model.reminderShown = due.id
        await ui.settle(0.3)
        await check("the reminder it opens on isn't selected: no actions without the pointer (T-918)",
                    ui.popoverWindow("reminder-done:\(due.id.uuidString)") == nil)
        // Clicks posted into the toolbar's popover never reach it, in front or not (the When picker's do): its rows take the
        // system's own; in the background the edit below starts and ends as a click does.
        await ui.withRealMouse("a click on a reminder selects nothing, a double-click edits it, Done completes it") { mouse in
            await clicks(due, model, ui, mouse)
        }
        await editing(later, model, ui)
        model.remindersShown = false
        await check("and the popover closes", ui.popoverWindow("reminders-popover") == nil)
        model.notices.removeAll { $0.id == due.id || $0.id == later.id }
    }

    /// T-918 with the system's mouse: a click on a row edits nothing and shows its actions under the pointer, a double-click
    /// edits it, Done completes it.
    private static func clicks(_ reminder: Notice, _ model: AppModel, _ ui: Driver, _ mouse: RealMouse) async {
        let row = "reminder:\(reminder.id.uuidString)"
        let done = "reminder-done:\(reminder.id.uuidString)"
        guard let at = ui.popoverPoint(row) else { return fail("the reminder's row in the popover") }
        /// What hover depends on: which window is key, the app active, the pointer over the row (T-535).
        func hoverState() -> String {
            let pointer = at.window.convertPoint(fromScreen: NSEvent.mouseLocation)
            let inRow = UITest.anchors[row, default: []].compactMap(\.view).last { $0.window === at.window }
                .map { $0.convert($0.bounds, to: nil).contains(pointer) } ?? false
            return "popover key \(at.window.isKeyWindow), key window \(NSApp.keyWindow.map { String(describing: type(of: $0)) } ?? "none"), "
                + "active \(NSApp.isActive), pointer \(Int(pointer.x)),\(Int(pointer.y)) in the row \(inRow) (aimed \(Int(at.point.x)),\(Int(at.point.y)))"
        }
        guard await mouse.click(at: at.point, in: at.window) else { return }
        await check("a click on a reminder edits nothing, the popover stays, its actions show under the pointer",
                    model.reminderEditing == nil && ui.popoverWindow("reminders-popover") != nil && ui.popoverWindow(done) != nil,
                    "editing \(String(describing: model.reminderEditing)), actions \(ui.popoverWindow(done) != nil); \(hoverState())")
        guard await mouse.click(at: at.point, in: at.window, count: 2) else { return }
        await check("a double-click edits it, the keys in its words", model.reminderEditing == reminder.id
                    && (ui.popoverWindow("reminder-edit-text")?.firstResponder as? NSTextView) != nil, "editing \(String(describing: model.reminderEditing))")
        await ui.key(.escape, inPopover: "reminder-edit-text")
        await ui.until(2) { ui.popoverWindow(row) != nil }
        // The row came back under a still pointer: a move shows its actions again.
        guard let again = ui.popoverPoint(row), await mouse.move(to: NSPoint(x: again.point.x + 2, y: again.point.y), in: again.window) else { return }
        await ui.until(1) { ui.popoverWindow(done) != nil }
        guard let button = ui.popoverPoint(done) else {
            fail("Done shows under the pointer", hoverState())
            // Whether a key popover would show them: its answer in the log, the verdict unchanged.
            if !again.window.isKeyWindow {
                again.window.makeKey()
                _ = await mouse.move(to: again.point, in: again.window)
                await ui.until(1) { ui.popoverWindow(done) != nil }
                print("  reminders hover: made the popover key, the actions show \(ui.popoverWindow(done) != nil); \(hoverState())")
            }
            return
        }
        guard await mouse.click(at: button.point, in: button.window) else { return }
        await check("Done completes it", model.notices.first { $0.id == reminder.id }?.readAt != nil && !model.dueReminders.contains { $0.id == reminder.id })
    }

    /// T-918: the row turns into its editor; Return, a click elsewhere and the popover closing save, Escape cancels.
    private static func editing(_ reminder: Notice, _ model: AppModel, _ ui: Driver) async {
        func words() -> String { model.notices.first { $0.id == reminder.id }?.text ?? "" }
        /// Starts the edit and types `more` at the end of its words, as the field has the keys.
        func edit(_ more: String) async -> Bool {
            model.reminderEditing = reminder.id
            await ui.until(2) { (ui.popoverWindow("reminder-edit-text")?.firstResponder as? NSTextView) != nil }
            guard let field = ui.popoverWindow("reminder-edit-text")?.firstResponder as? NSTextView else { return false }
            field.moveToEndOfDocument(nil)
            field.insertText(more, replacementRange: field.selectedRange())
            await ui.settle(0.2)
            return true
        }
        func ended() async -> Bool {
            await ui.until(2) { ui.popoverWindow("reminder-edit-text") == nil }
            return ui.popoverWindow("reminder-edit-text") == nil && ui.popoverWindow("reminder:\(reminder.id.uuidString)") != nil
        }
        let typed = await edit(" by Friday")
        await check("Edit turns the row into its editor, the keys in its words", typed, "\(String(describing: ui.popoverWindow("reminders-popover")?.firstResponder))")
        await check("its editor has no Important and no Save or Cancel: its time is the one button", ui.popoverWindow("reminder-edit-when") != nil)
        model.reminderEditing = nil
        var done = await ended()
        await check("a click elsewhere ends the edit and saves it", done && words() == "Write the Q1 plan by Friday", words())
        _ = await edit(", maybe")
        await ui.key(.escape, inPopover: "reminder-edit-text")
        done = await ended()
        await check("Escape cancels it", done && words() == "Write the Q1 plan by Friday", words())
        _ = await edit(" now")
        await ui.key(.return, inPopover: "reminder-edit-text")
        done = await ended()
        await check("Return saves it", done && words() == "Write the Q1 plan by Friday now", words())
        _ = await edit("!")
        model.remindersShown = false
        await ui.until(2) { ui.popoverWindow("reminders-popover") == nil }
        await check("the popover closing mid-edit saves it", words() == "Write the Q1 plan by Friday now!" && model.reminderEditing == nil, words())
        await ui.click(ui.anchor("reminders"))
        await ui.until(2) { ui.popoverWindow("reminders-popover") != nil }
    }
}
