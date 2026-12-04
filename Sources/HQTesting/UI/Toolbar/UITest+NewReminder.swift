import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    /// New Reminder… is its own sheet, the keyboard in its text; Add Reminder puts it with what comes later (T-893).
    static func newReminder(_ model: AppModel, _ ui: Driver) async {
        model.closeModal()
        await ui.settle(0.5)
        model.beginReminder()
        await ui.until(2) { model.modal == .newReminder }
        await ui.settle(0.6)
        await check("New Reminder… opens its sheet with the keyboard in the text", model.modal == .newReminder
              && ui.anchor("new-reminder-text") != nil && ui.window.attachedSheet?.firstResponder is NSText,
              "\(String(describing: model.modal)), \(ui.sheetResponder)")
        if let editor = ui.window.attachedSheet?.firstResponder as? NSTextView {
            editor.insertText("Look at the canary again", replacementRange: editor.selectedRange())
            await ui.settle(0.2)
        }
        let before = model.notices.count
        await ui.click(await ui.steadyAnchor("new-reminder-add"), inSheet: true)
        await ui.until(2) { model.modal == nil }
        await check("Add Reminder puts it with what comes later and closes the sheet", model.notices.count == before + 1
              && model.upcomingReminders.contains { $0.text == "Look at the canary again" } && model.modal == nil,
              "\(model.notices.count - before) added, \(String(describing: model.modal))")
        model.notices.removeAll { $0.text == "Look at the canary again" }
        await ui.settle(0.3)
    }
}
