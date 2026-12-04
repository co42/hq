import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    /// A file or a PR dragged onto a task's row links it there.
    static func linkDrops(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.outline, let coordinator = outline.coordinator,
              let target = model.addTask(status: .todo, title: "Drop a link here"),
              let file = model.addFile(title: "Dragged note", body: "# Dragged note\n", session: nil, task: nil) else {
            return fail("a task and a file to drop on it")
        }
        await endUndoGroup(model)
        await ui.settle(0.4)
        let row = coordinator.node(.task(target.id))
        let drag = FakeDrag(item: ModalRoute.file(file.id).selectionKey, source: nil)
        let proposed = coordinator.outlineView(outline, validateDrop: drag, proposedItem: row, proposedChildIndex: NSOutlineViewDropOnItemIndex)
        await check("a file dragged onto a task's row proposes a link", proposed == .link)
        ui.drop(drag, on: target.id)
        await endUndoGroup(model)
        await check("dropped, it links to that task and shows under its row", model.isLinked(.file(file.id), to: target.id)
              && model.outputs(ofTask: target.id).contains(.file(file.id)))
        await check("dragged there again, it's refused", coordinator.outlineView(outline, validateDrop: drag, proposedItem: row,
                                                                          proposedChildIndex: NSOutlineViewDropOnItemIndex) == [])
        await ui.undo()
        await check("Undo unlinks it", !model.isLinked(.file(file.id), to: target.id))
        // A click on a link's chip under the row shows its menu: Open, Unlink, Delete for a file.
        model.link(.file(file.id), to: target.id)
        await endUndoGroup(model)
        await ui.settle(0.4)
        let menu = model.linkMenu(.file(file.id), task: target.id)
        menu.update()
        let titles = menu.items.map(\.title)
        await check("a linked file's menu has Open, Unlink and Delete", titles.contains("Open") && titles.contains("Unlink from T-\(target.id)")
              && titles.contains("Delete"), titles.joined(separator: ", "))
        let chip = ModalRoute.file(file.id).chipKey(task: target.id)
        // A right-click on the file's link on the card shows the link's menu.
        func linkPoint() -> NSPoint? { ui.taskCell(target.id, make: false)?.links.windowPoint(of: .file(file.id)) }
        if let outline = ui.outline {
            ui.show(row: ui.row(target.id), in: outline)
            await ui.settle(0.3)
        }
        let shown = await ui.capturingFaceMenu {
            if let outline = ui.outline, let point = linkPoint(), let down = ui.mouseEvent(.rightMouseDown, at: point) { outline.rightMouseDown(with: down) }
        }
        shown?.menu.update()
        await check("a right-click on a link on its task's card shows the link's menu", shown?.id == chip
                   && shown?.menu.items.contains { $0.title == "Unlink from T-\(target.id)" } == true,
              shown?.id ?? "no menu at \(String(describing: linkPoint()))")
        // A Control-click on the link gives the link's menu too; on the title, the task's.
        if let outline = ui.outline, let cell = ui.taskCell(target.id, make: false) {
            func menu(at point: NSPoint?) -> [String] {
                guard let point, let down = ui.mouseEvent(.rightMouseDown, at: point), let menu = outline.menu(for: down) else { return [] }
                menu.update()
                return menu.items.map(\.title)
            }
            await check("a Control-click on a link gives the link's menu", menu(at: linkPoint()).contains("Unlink from T-\(target.id)"))
            let title = menu(at: cell.title.convert(NSPoint(x: cell.title.bounds.midX, y: cell.title.bounds.midY), to: nil))
            await check("on the task's title, the task's menu", !title.isEmpty && !title.contains("Unlink from T-\(target.id)"), title.joined(separator: ", "))
        }
        // A click opens it, on the press (2026-11-10).
        await ui.click(linkPoint())
        await check("a click on a link on the card opens it", model.modal == .file(file.id), String(describing: model.modal))
        await ui.closeModal()
        // Deleted while the task's modal lists it, the file leaves the list.
        await ui.open(.task(target.id))
        let listed = "row:" + ModalRoute.file(file.id).selectionKey
        await check("the task's modal lists its linked file", ui.anchor(listed) != nil)
        model.deleteFile(file.id)
        await endUndoGroup(model)
        await check("a file deleted while the task's modal is open leaves its list", ui.anchor(listed) == nil)
        await ui.undo()
        // Deleted from its own modal, opened from the task's: the task's modal shows again, without it.
        model.open(.file(file.id), push: true)
        await ui.settle(0.6)
        model.deleteFile(file.id)
        await endUndoGroup(model)
        await ui.settle(0.6)
        await check("a file deleted from its modal goes back to the task's", model.modal == .task(target.id) && model.modalStack.isEmpty
              && ui.anchor(listed) == nil, String(describing: model.modal))
        await ui.closeModal()
        if let pr = model.ownPullRequests.first {
            let prDrag = FakeDrag(item: ModalRoute.github(pr.url).selectionKey, source: nil)
            _ = coordinator.outlineView(outline, validateDrop: prDrag, proposedItem: row, proposedChildIndex: NSOutlineViewDropOnItemIndex)
            ui.drop(prDrag, on: target.id)
            await check("a PR dropped on a task's row links it", model.task(target.id)?.links.map(\.absoluteString).contains(pr.url) == true)
        }
        model.deleteTasks([target.id])
        await endUndoGroup(model)
        await ui.settle(0.3)
    }
}
