import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    /// One selection on the page: a click in a section unselects the others, a click on nothing unselects all;
    /// a click on a card's face shows the card's menu.
    static func pageSelection(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.find(TaskOutlineView.self), let coordinator = outline.coordinator,
              let collection = ui.find(SessionGrid.CardCollection.self), let grid = collection.delegate as? SessionGrid.Coordinator,
              let pr = model.reviewRequests.first ?? model.ownPullRequests.first,
              let task = model.addTask(status: .todo, title: "Select me") else { return fail("a task, a card and a PR to select") }
        await endUndoGroup(model)
        await ui.settle(0.4)
        coordinator.select(task.id)
        await ui.settle(0.3)
        await check("a selected row gives the tasks the page's selection", model.selectedSection == .tasks && model.selectedTasks == [task.id],
              "\(String(describing: model.selectedSection))")
        let prKey = ModalRoute.github(pr.url).selectionKey
        await ui.click(ui.anchor("pr:\(pr.number)"))
        await check("a click on a PR selects it, and the task's row unselects", model.selectedItem == prKey && model.selectedSection == .pullRequests
                   && outline.selectedRowIndexes.isEmpty, "\(model.selectedItem ?? "-"), \(outline.selectedRowIndexes.count) rows")
        // What the click does, for a background run, whose SwiftUI rows take no synthetic clicks.
        model.selectedItem = prKey
        model.selectSection(.pullRequests)
        await ui.until { outline.selectedRowIndexes.isEmpty }
        await check("a PR taking the selection unselects the task's row", outline.selectedRowIndexes.isEmpty && model.selectedTasks.isEmpty,
              "\(outline.selectedRowIndexes.count) rows")
        _ = ui.cardPoint(grid.ids[0])
        grid.collectionView(collection, didSelectItemsAt: [IndexPath(item: 0, section: 0)])
        await ui.settle(0.3)
        await check("a card selected unselects the PR", model.selectedSession == grid.ids[0] && model.selectedItem == nil && model.selectedSection == .sessions,
              model.selectedItem ?? "-")
        for (spot, point) in ui.emptySpots(collection) {
            grid.collectionView(collection, didSelectItemsAt: [IndexPath(item: 0, section: 0)])
            await ui.settle(0.3)
            guard let at = point() else { fail("a spot with nothing on it: \(spot)"); continue }
            let off = ui.offThePage(at)
            await check("a click on nothing lands on the page: \(spot)", off == nil, off ?? "")
            // A spot between cards is the grid's, which takes a background click; the others reach no view there.
            let inGrid = collection.convert(collection.bounds, to: nil).contains(at)
            let name = "a click on nothing unselects everything: \(spot)"
            guard ui.canClickTables || inGrid else { skip(name, because: Driver.outsideTables); continue }
            await ui.click(at)
            await check(name, model.selectedSession == nil && model.selectedItem == nil && model.selectedSection == nil && collection.selectionIndexPaths.isEmpty,
                        "\(model.selectedSession ?? "-") \(String(describing: model.selectedSection))")
        }
        model.selectSection(nil)
        await ui.settle(0.3)
        await check("with nothing selected, no card stays selected", model.selectedSession == nil && collection.selectionIndexPaths.isEmpty)
        model.selectedItem = ModalRoute.github(pr.url).chipKey(task: task.id)
        await check("a link chip under a task is selected apart from its row in Pull Requests", model.selectedItem != prKey
              && AppModel.section(ofItem: model.selectedItem ?? "") == .tasks)
        model.selectedItem = nil

        // A click on a card's face focuses its session at once, with no menu.
        var shown: String?
        let showMenu = FaceMenu.show
        FaceMenu.show = { _, id, _, _ in shown = id }
        func facePoint() -> NSPoint? {
            guard let card = collection.item(at: IndexPath(item: 0, section: 0))?.view else { return nil }
            card.scrollToVisible(card.bounds)
            let local = NSPoint(x: Space.md + Metric.faceCard / 2, y: Space.md + Metric.faceCard / 2)
            return card.convert(card.isFlipped ? local : NSPoint(x: local.x, y: card.bounds.height - local.y), to: nil)
        }
        func press(_ point: NSPoint, clicks: Int) async {
            guard let down = ui.mouseDown(point, clicks: clicks),
                  let up = NSEvent.mouseEvent(with: .leftMouseUp, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: ui.window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 0) else { return }
            // The window never saw this press: the release goes to the grid directly, after any it tracked itself.
            NSApp.postEvent(up, atStart: false)
            collection.mouseDown(with: down)
            collection.mouseUp(with: up)
            await ui.settle(0.05)
        }
        if let point = facePoint() {
            let logged = model.ghosttyLog.count
            await press(point, clicks: 1)
            await check("a click on a card's face focuses its session, no menu", shown == nil && model.ghosttyLog.count > logged,
                  "\(shown ?? "no menu"), \(model.ghosttyLog.suffix(1))")
            // In every state, needs-you ones first: their glow and badge must not take the click (T-327).
            if let grid = collection.delegate as? SessionGrid.Coordinator, let id = grid.ids.first, let original = model.session(id) {
                let states: [SessionState] = [.waiting(.question), .waiting(.permission), .waiting(.plan), .failed, .working, .idle, .done]
                var missed: [String] = []
                for state in states {
                    var item = original
                    item.status = SessionStatus(state: state, unread: state == .done, since: .now)
                    model.put(item)
                    await ui.settle(0.4)
                    guard let point = facePoint() else { missed.append("\(state): no face"); continue }
                    // What the window would hand a real click: the grid, not something drawn over the card.
                    if let hit = ui.window.contentView?.hitTest(point), !hit.isDescendant(of: collection) {
                        missed.append("\(state): \(type(of: hit)) takes the click")
                        continue
                    }
                    let logged = model.ghosttyLog.count
                    // In front, a real click through the window, as the user's; in the background, straight to the grid.
                    if ui.canClickTables { await ui.click(point) } else { await press(point, clicks: 1) }
                    await ui.settle(0.3)
                    if model.ghosttyLog.count == logged { missed.append("\(state)") }
                }
                model.put(original)
                await check("a click on a card's face focuses its session in every state", missed.isEmpty, "missed: \(missed.joined(separator: ", "))")
            }
        } else {
            fail("the first card's face")
        }
        FaceMenu.show = showMenu
        model.deleteTasks([task.id])
        await endUndoGroup(model)
    }
}
