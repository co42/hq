import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    static func modal(_ model: AppModel, _ ui: Driver) async {
        guard let task = model.addTask(status: .todo, title: "Open me") else { return fail("a task for the modal") }
        model.open(.task(task.id))
        await ui.settle(0.8)
        await check("the task's modal opens as a sheet", ui.window.attachedSheet != nil)
        let session = model.gridSessions[0]
        model.open(.session(session.id), push: true)
        model.open(.task(task.id), push: true)
        await ui.settle(0.4)
        await check("opening from inside the modal keeps the way back", model.modalStack.count == 2)
        model.back()
        model.back()
        await check("Back goes back two levels", model.modal == .task(task.id) && model.modalStack.isEmpty)
        model.closeModal()
        await ui.settle(0.6)
        await check("Close ends the sheet", ui.window.attachedSheet == nil && model.modal == nil)
        model.beginStart(task: task.id)
        await ui.settle(1)
        await check("Start a Session focuses the first message, caret at the end", ui.sheetIsTyping, ui.sheetResponder)
        model.closeModal()
        await ui.settle(0.5)
    }
}
