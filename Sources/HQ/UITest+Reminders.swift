import AppKit
import HQKit

extension UITest {
    /// The toolbar's Reminders (T-893): a click shows the popover, Due then Upcoming; a click on a row selects it and shows
    /// its actions; Done completes it.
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
        model.reminderSelection = due.id
        await ui.until(2) { ui.popoverWindow("reminder-done:\(due.id.uuidString)") != nil }
        await check("a selected row shows its actions", ui.popoverWindow("reminder-done:\(due.id.uuidString)") != nil)
        // Clicks posted into the toolbar's popover don't reach it from a test copy, in front or not (the When picker's do):
        // the self-test acts on its rows through the model.
        skip("a click on a reminder selects it and Done completes it", because: "posted clicks don't reach the toolbar's popover")
        model.remindersShown = false
        await ui.until(2) { ui.popoverWindow("reminders-popover") == nil }
        await check("and the popover closes", ui.popoverWindow("reminders-popover") == nil)
        model.notices.removeAll { $0.id == due.id || $0.id == later.id }
    }
}
