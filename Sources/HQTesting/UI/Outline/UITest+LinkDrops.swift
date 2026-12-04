import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    /// A file or a PR dragged onto a task's row links it there.
    static func linkDrops(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.find(TaskOutlineView.self), let coordinator = outline.coordinator,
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
        _ = coordinator.outlineView(outline, acceptDrop: drag, item: row, childIndex: NSOutlineViewDropOnItemIndex)
        await endUndoGroup(model)
        await ui.settle(0.4)
        await check("dropped, it links to that task and shows under its row", model.isLinked(.file(file.id), to: target.id)
              && model.outputs(ofTask: target.id).contains(.file(file.id)))
        await check("dragged there again, it's refused", coordinator.outlineView(outline, validateDrop: drag, proposedItem: row,
                                                                          proposedChildIndex: NSOutlineViewDropOnItemIndex) == [])
        model.undoManager?.undo()
        await ui.settle(0.3)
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
        var shown: String?
        var shownMenu: NSMenu?
        let showMenu = FaceMenu.show
        FaceMenu.show = { menu, id, _, _ in shown = id; shownMenu = menu }
        // A right-click on the file's link on the card shows the link's menu.
        func linkPoint() -> NSPoint? {
            guard let outline = ui.find(TaskOutlineView.self), let coordinator = outline.coordinator,
                  let cell = outline.view(atColumn: 1, row: outline.row(forItem: coordinator.node(.task(target.id))), makeIfNecessary: false) as? TaskCell else { return nil }
            return cell.links.windowPoint(of: .file(file.id))
        }
        if let outline = ui.find(TaskOutlineView.self), let coordinator = outline.coordinator {
            ui.show(row: outline.row(forItem: coordinator.node(.task(target.id))), in: outline)
            await ui.settle(0.3)
        }
        if let outline = ui.find(TaskOutlineView.self), let point = linkPoint(),
           let down = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                         windowNumber: ui.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
            outline.rightMouseDown(with: down)
        }
        shownMenu?.update()
        await check("a right-click on a link on its task's card shows the link's menu", shown == chip
                   && shownMenu?.items.contains { $0.title == "Unlink from T-\(target.id)" } == true,
              shown ?? "no menu at \(String(describing: linkPoint()))")
        // A Control-click on the link gives the link's menu too; on the title, the task's.
        if let outline = ui.find(TaskOutlineView.self), let coordinator = outline.coordinator,
           let cell = outline.view(atColumn: 1, row: outline.row(forItem: coordinator.node(.task(target.id))), makeIfNecessary: false) as? TaskCell {
            func menu(at point: NSPoint?) -> [String] {
                guard let point, let down = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                                               windowNumber: ui.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
                      let menu = outline.menu(for: down) else { return [] }
                menu.update()
                return menu.items.map(\.title)
            }
            await check("a Control-click on a link gives the link's menu", menu(at: linkPoint()).contains("Unlink from T-\(target.id)"))
            let title = menu(at: cell.title.convert(NSPoint(x: cell.title.bounds.midX, y: cell.title.bounds.midY), to: nil))
            await check("on the task's title, the task's menu", !title.isEmpty && !title.contains("Unlink from T-\(target.id)"), title.joined(separator: ", "))
        }
        FaceMenu.show = showMenu
        // A click opens it, on the press (2026-11-10).
        await ui.click(linkPoint())
        await check("a click on a link on the card opens it", model.modal == .file(file.id), String(describing: model.modal))
        model.closeModal()
        await ui.settle(0.5)
        // Deleted while the task's modal lists it, the file leaves the list.
        model.open(.task(target.id))
        await ui.settle(0.8)
        let listed = "row:" + ModalRoute.file(file.id).selectionKey
        await check("the task's modal lists its linked file", ui.anchor(listed) != nil)
        model.deleteFile(file.id)
        await endUndoGroup(model)
        await ui.settle(0.6)
        await check("a file deleted while the task's modal is open leaves its list", ui.anchor(listed) == nil)
        model.undoManager?.undo()
        await ui.settle(0.5)
        // Deleted from its own modal, opened from the task's: the task's modal shows again, without it.
        model.open(.file(file.id), push: true)
        await ui.settle(0.6)
        model.deleteFile(file.id)
        await endUndoGroup(model)
        await ui.settle(0.6)
        await check("a file deleted from its modal goes back to the task's", model.modal == .task(target.id) && model.modalStack.isEmpty
              && ui.anchor(listed) == nil, String(describing: model.modal))
        model.closeModal()
        await ui.settle(0.6)
        if let pr = model.ownPullRequests.first {
            let prDrag = FakeDrag(item: ModalRoute.github(pr.url).selectionKey, source: nil)
            _ = coordinator.outlineView(outline, validateDrop: prDrag, proposedItem: row, proposedChildIndex: NSOutlineViewDropOnItemIndex)
            _ = coordinator.outlineView(outline, acceptDrop: prDrag, item: row, childIndex: NSOutlineViewDropOnItemIndex)
            await ui.settle(0.3)
            await check("a PR dropped on a task's row links it", model.task(target.id)?.links.map(\.absoluteString).contains(pr.url) == true)
        }
        model.deleteTasks([target.id])
        await endUndoGroup(model)
        await ui.settle(0.3)
    }
}
