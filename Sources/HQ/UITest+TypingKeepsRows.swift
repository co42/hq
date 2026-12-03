import AppKit
import SwiftUI
import HQKit

extension UITest {
    /// Typing anywhere on the page never leaves the outline shorter than its rows: the rows below stay.
    static func typingKeepsRows(_ model: AppModel, _ ui: Driver) async {
        let repairs = OutlineCoordinator.repairs
        // On the large seed, where the page once gave the outline half its rows' height after a search.
        seedLarge(model)
        await ui.settle(3)
        guard let outline = ui.find(TaskOutlineView.self), let coordinator = outline.coordinator,
              let container = outline.superview as? OutlineContainer else { return await check("the outline is on the page", false) }
        var short: [String] = []
        func holds() -> Bool {
            let last = outline.numberOfRows - 1
            let bottom = last >= 0 ? outline.rect(ofRow: last).maxY + coordinator.plan.trailing : 0
            return container.frame.height + 0.5 >= container.contentHeight && container.frame.height + 0.5 >= bottom && outline.frame.height + 0.5 >= bottom
        }
        // The page takes the rows' new height on its next layout, which a settle at its limit can come before: judged once it did.
        func fits(_ step: String) async {
            await ui.until(2) { holds() }
            if !holds() { short.append("\(step): frame \(Int(container.frame.height)) outline \(Int(outline.frame.height)) rows \(Int(container.contentHeight)), 2 s on") }
        }
        model.showBacklog = true
        await ui.settle(0.6)
        await fits("open")
        guard let parent = model.addTask(status: .todo, title: "Typing parent"), let child = model.addSubtask(to: parent.id, title: "First child") else {
            return await check("tasks to type in", false)
        }
        await endUndoGroup(model)
        await ui.settle(0.6)
        await fits("added")
        // A new subtask's title, as the user types one.
        coordinator.select(child.id)
        ui.window.makeFirstResponder(outline)
        await ui.key("n", code: 45)
        await ui.settle(0.5)
        for (index, letter) in "Everything below stays".enumerated() {
            await ui.key(String(letter))
            if index % 4 == 0 { await ui.settle(0.15) }
            await fits("title \(index)")
        }
        await ui.key(.return)
        await ui.settle(0.6)
        await fits("title saved")
        await ui.key(.escape)
        await ui.settle(0.4)
        // A description, line after line.
        await ui.editTitle(child.id)
        await ui.key(.return, .shift)
        await ui.settle(0.8)
        for line in 0..<6 {
            await ui.type("Line \(line) of the description")
            await ui.key(.return)
            await ui.settle(0.2)
            await fits("description \(line)")
        }
        await ui.key(.escape)
        await ui.settle(0.6)
        await fits("description saved")
        // The lists' searches and the toolbar's.
        for (index, text) in ["T", "Ty", "Typ", "Typi", "Typ", "", "zz", ""].enumerated() {
            model.taskSearch = text
            await ui.settle(0.15)
            await fits("list search \(index)")
        }
        for (index, text) in ["c", "cd", "cdn", "cd", "", "x", ""].enumerated() {
            model.search = text
            await ui.settle(0.15)
            await fits("search \(index)")
        }
        await ui.settle(0.6)
        await fits("end")
        await check("typing never leaves the outline shorter than its rows", short.isEmpty, short.prefix(6).joined(separator: "; "))
        await check("the outline's rows always matched its snapshot", OutlineCoordinator.repairs == repairs, "\(OutlineCoordinator.repairs - repairs) repairs")
        model.deleteTasks([parent.id])
        model.showBacklog = false
        await endUndoGroup(model)
        await ui.settle(0.4)
    }
}
