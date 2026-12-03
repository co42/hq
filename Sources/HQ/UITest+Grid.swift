import AppKit
import SwiftUI
import HQKit

extension UITest {
    // MARK: Session grid

    static func grid(_ model: AppModel, _ ui: Driver) async {
        await ui.settle(0.5)
        guard let collection = ui.find(SessionGrid.CardCollection.self),
              let coordinator = collection.delegate as? SessionGrid.Coordinator else { return await check("the session grid is on the page", false) }
        guard let first = await require("a card on the grid", within: 2, { model.gridRoots.first }) else { return }
        // A card's name line is whole or cut (a ViewThatFits), its state capsule anchored on both: the capsule stays
        // anchored however often the line switches, back to a place it held before (T-993).
        if var renamed = model.session(first.id) {
            let name = renamed.customName
            var lost: [String] = []
            for (round, long) in [true, false, true, false].enumerated() {
                renamed.customName = long ? String(repeating: "A session name too long for its card ", count: 4) : name
                model.put(renamed)
                await ui.settle(0.3)
                if await ui.found({ ui.anchor("card-state:\(first.id)") }) == nil { lost.append("\(round + 1) (\(long ? "cut" : "whole"))") }
            }
            await check("a card's state capsule keeps its anchor as its name line goes cut and whole, twice", lost.isEmpty, "lost in switches \(lost)")
        }
        // The cards sit in the page's column, not across the page's scroll view.
        let grid = collection.superview?.bounds ?? .zero
        let frames = (0..<collection.numberOfItems(inSection: 0)).compactMap { collection.item(at: IndexPath(item: $0, section: 0))?.view.frame }
        await check("the cards stay inside the grid's column", collection.frame.size == grid.size && !frames.isEmpty && frames.allSatisfy { $0.maxX <= grid.width + 0.5 },
              "grid \(Int(grid.width)), collection \(Int(collection.frame.width)), right edges \(frames.map { Int($0.maxX) })")
        // Every face takes its click: a card past the grid's edge shows, but AppKit sends it nothing.
        let missed = (0..<collection.numberOfItems(inSection: 0)).filter { index in
            guard let card = collection.item(at: IndexPath(item: index, section: 0))?.view else { return true }
            card.scrollToVisible(card.bounds.insetBy(dx: 0, dy: -Driver.overlayClearance))
            ui.window.layoutIfNeeded()
            let face = SessionGrid.CardView.face
            let point = card.convert(NSPoint(x: face.midX, y: card.isFlipped ? face.midY : card.bounds.height - face.midY), to: nil)
            return ui.hitView(point) !== card
        }
        await check("every card's face takes its click", missed.isEmpty, "missed cards \(missed)")
        await check("cards take the click that brings HQ forward", ui.takesFirstClick(ui.cardPoint(first.id)))
        await ui.click(ui.cardPoint(first.id))
        await ui.settle(0.5)
        await tableCheck(ui, "a click on a card selects it and opens nothing", model.modal == nil && model.selectedSession == first.id,
                   "\(String(describing: model.modal))")
        guard let running = await require("a running card with a terminal", within: 2, { model.gridRoots.first { $0.tty != nil && $0.isRunning } }) else { return }
        let before = model.ghosttyLog.count
        await ui.click(ui.cardPoint(running.id), count: 2)
        await ui.settle(0.6)
        await tableCheck(ui, "a double-click on a card opens its modal, not Ghostty", model.modal == .session(running.id) && model.ghosttyLog.count == before,
                   "\(model.ghosttyLog.count - before) calls, modal \(String(describing: model.modal))")
        model.closeModal()

        // Reorder: the card dropped before the first one goes first, the others keep their order.
        let order = model.gridRoots.map(\.id)
        guard order.count > 3 else { return record("the grid has four cards to reorder", false, "\(order.count) cards") }
        let moving = order[3]
        let info = FakeDrag(session: moving, source: collection, at: cardEdge(0, after: false, collection, coordinator))
        let accepted = validate(coordinator, collection, info, item: 0, operation: .before)
        await check("a card dragged over the grid is a move", accepted.0 == .move)
        await endUndoGroup(model)
        _ = coordinator.collectionView(collection, acceptDrop: info, indexPath: IndexPath(item: 0, section: 0), dropOperation: .on)
        await endUndoGroup(model)
        await ui.settle(0.4)
        await check("a dropped card lands where it was dropped", model.gridRoots.map(\.id) == [moving] + order.filter { $0 != moving },
              "\(model.gridRoots.map { $0.id.prefix(4) })")
        await check("the grid shows the new order without a reload", coordinator.ids == model.gridRoots.map(\.id))
        model.undoManager?.undo()
        await ui.settle(0.4)
        await check("Undo Move Session puts it back", model.gridRoots.map(\.id) == order)

        // A task dropped on a card links to that session.
        guard let task = model.addTask(status: .todo, title: "Link me") else { return await check("a task to drop", false) }
        await endUndoGroup(model)
        await ui.settle(0.3)
        let taskDrag = FakeDrag(tasks: [task.id], source: nil)
        let link = validate(coordinator, collection, taskDrag, item: 1, operation: .before)
        await check("a task over a card proposes a link onto it", link.0 == .link && link.1 == .on)
        collection.draggingExited(taskDrag)
        await check("a task dragged off the grid leaves no card highlighted", coordinator.dropTarget == nil)
        _ = validate(coordinator, collection, taskDrag, item: 1, operation: .before)
        _ = coordinator.collectionView(collection, acceptDrop: taskDrag, indexPath: IndexPath(item: 1, section: 0), dropOperation: .on)
        await endUndoGroup(model)
        await check("a task dropped on a card works on its session", model.task(task.id)?.sessions == [model.gridRoots[1].id])
        let action = model.undoManager?.undoActionName ?? "-"
        model.undoManager?.undo()
        await ui.settle(0.2)
        await check("Undo unlinks it", model.task(task.id)?.sessions.isEmpty == true, "undid \(action)")
        coordinator.dragEnded()

        // A running session stays on the grid: its menu has no Hide.
        let cardMenu = coordinator.menu(at: ui.cardLocal(collection, 0))
        cardMenu?.update()
        let titles = cardMenu?.items.map(\.title) ?? []
        await check("a card has a context menu, with no Hide", titles.first == "Focus" && !titles.contains { $0.hasPrefix("Hide") }, titles.joined(separator: ", "))
        model.deleteTasks([task.id])
    }
}
