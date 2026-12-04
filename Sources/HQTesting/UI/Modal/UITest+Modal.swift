import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    static func modal(_ model: AppModel, _ ui: Driver) async {
        guard let task = model.addTask(status: .todo, title: "Open me") else { return fail("a task for the modal") }
        await ui.open(.task(task.id))
        await check("the task's modal opens as a sheet", ui.window.attachedSheet != nil)
        await ui.closeModal()
        await check("Close ends the sheet", ui.window.attachedSheet == nil && model.modal == nil)
        model.beginStart(task: task.id)
        await check("Start a Session focuses the first message, caret at the end", ui.sheetIsTyping, ui.sheetResponder)
        await ui.closeModal()
    }
}
