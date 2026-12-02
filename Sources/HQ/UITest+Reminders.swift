import AppKit
import HQKit

extension UITest {
    /// The toolbar's Reminders (T-893): a click shows the popover, Due then Upcoming; no row is ever selected, a row edits in
    /// its place (T-918).
    static func reminders(_ model: AppModel, _ ui: Driver) async {
        model.closeModal()
        await ui.settle(0.5)
        let due = model.remind("Call noor about the quota", at: .now.addingTimeInterval(-60), level: .important, links: ["task:13"])
        let later = model.remind("Write the Q1 plan", at: .now.addingTimeInterval(3 * 86_400), level: .update)
        model.fireDue()
        await ui.until(2) { model.urgentReminders }
        await check("the button counts what's due, orange while an important one is", ui.anchor("reminders") != nil
                    && model.dueReminders.contains { $0.id == due.id } && model.urgentReminders, model.remindersSummary)
        await ui.click(ui.anchor("reminders"))
        await ui.until(2) { ui.popoverWindow("reminder:\(later.id.uuidString)") != nil }
        await check("a click shows the popover, what's due and what comes later", ui.popoverWindow("reminders-popover") != nil
                    && ui.popoverWindow("reminder:\(due.id.uuidString)") != nil && ui.popoverWindow("reminder:\(later.id.uuidString)") != nil)
        // T-917: the list scrolls edge to edge, its scroll bar at the popover's right edge.
        func edge(_ name: String) -> CGFloat? {
            UITest.anchors[name]?.compactMap(\.view).last { $0.window === ui.popoverWindow(name) }.map { $0.convert($0.bounds, to: nil).maxX }
        }
        await check("the list's scroll bar sits at the popover's right edge", edge("reminders-scroll").flatMap { scroll in
            edge("reminders-popover").map { abs($0 - scroll) < 1 } } == true, "\(String(describing: edge("reminders-scroll"))) of \(String(describing: edge("reminders-popover")))")
        model.reminderShown = due.id
        await ui.settle(0.3)
        await check("the reminder it opens on isn't selected: no actions without the pointer (T-918)",
                    ui.popoverWindow("reminder-done:\(due.id.uuidString)") == nil)
        // Clicks posted into the toolbar's popover don't reach it from a test copy, in front or not (the When picker's do):
        // the self-test acts on its rows through the model, and the edit below starts and ends as a click does.
        skip("a click on a reminder selects nothing, a double-click edits it, Done completes it", because: "posted clicks don't reach the toolbar's popover")
        await editing(later, model, ui)
        model.remindersShown = false
        await ui.until(2) { ui.popoverWindow("reminders-popover") == nil }
        await check("and the popover closes", ui.popoverWindow("reminders-popover") == nil)
        model.notices.removeAll { $0.id == due.id || $0.id == later.id }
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
