import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension UITest {
    /// A card dropped while the search filters the grid lands right before the card it was dropped before.
    static func filteredGridDrag(_ model: AppModel, _ ui: Driver) async {
        guard let (collection, coordinator) = ui.grid else { return fail("the session grid") }
        // Two top-level cards say main; the first card doesn't.
        model.search = "main"
        await ui.until(2) { coordinator.ids == model.shownRoots.map(\.id) }
        let shown = model.shownRoots.map(\.id)
        let all = model.gridRoots.map(\.id)
        guard shown.count >= 2, let first = all.firstIndex(of: shown[0]), first > 0, let moving = shown.last else {
            return fail("a search that hides a card before the first one it shows", "\(shown.count) of \(all.count)")
        }
        let info = FakeDrag(session: moving, source: collection, at: cardEdge(0, after: false, collection, coordinator))
        _ = validate(coordinator, collection, info, item: 0, operation: .before)
        await endUndoGroup(model)
        ui.dropOnGrid(info, at: 0)
        await endUndoGroup(model)
        coordinator.dragEnded()
        var expected = all.filter { $0 != moving }
        expected.insert(moving, at: expected.firstIndex(of: shown[0]) ?? 0)
        await check("a card dropped on a filtered grid lands right before the card it was dropped before",
              model.gridRoots.map(\.id) == expected, "\(model.gridRoots.map { $0.id.suffix(2) }) for \(expected.map { $0.suffix(2) })")
        await check("and the grid shows the model's order", coordinator.ids == model.shownRoots.map(\.id))
    }

    /// The cards hold still under a drag: a session that ends mid-drag leaves once it's over, and a drop goes where AppKit
    /// said; an index past the cards puts the card last.
    static func gridHoldsUnderDrag(_ model: AppModel, _ ui: Driver) async {
        guard let (collection, coordinator) = ui.grid, let task = model.addTask(status: .todo, title: "Drop me on a card") else { return fail("the grid and a task") }
        // AppKit brings a drag only to a view registered for one of its types: a task chip drags as an item (T-1069).
        let takers: [(String, NSView?)] = [("the grid", collection), ("the task list", ui.outline)]
        await check("every view a task drops on takes it by its grip and from a row or chip", takers.allSatisfy { _, view in
            view.map { Set(DragItem.taskTypes).isSubset(of: $0.registeredDraggedTypes) } ?? false
        }, takers.map { "\($0.0): \($0.1?.registeredDraggedTypes.map(\.rawValue) ?? [])" }.joined(separator: "; "))
        await endUndoGroup(model)
        await ui.settle(0.4)
        let before = coordinator.ids
        guard before.count >= 3 else { return fail("three cards") }
        let target = before[1], leaving = before[0]
        let drag = FakeDrag(tasks: [task.id], source: nil)
        _ = validate(coordinator, collection, drag, item: 1, operation: .before)
        model.sessions.removeAll { $0.id == leaving }
        await ui.settle(0.4)
        await check("the cards hold still while a drag is over the grid", coordinator.ids == before, "\(coordinator.ids.count) of \(before.count)")
        ui.dropOnGrid(drag, at: 1)
        await endUndoGroup(model)
        await check("a task dropped on a card links the session it was over, not its new neighbour", model.task(task.id)?.sessions == [target],
              "\(model.task(task.id)?.sessions ?? [])")
        coordinator.dragEnded()
        await check("the drag over, the card whose session ended leaves", coordinator.ids == model.shownRoots.map(\.id) && !coordinator.ids.contains(leaving))

        // Let go past the last card, whatever index AppKit gives: the card goes last, nothing traps.
        let moving = coordinator.ids[0]
        let info = FakeDrag(session: moving, source: collection, at: cardEdge(coordinator.ids.count - 1, after: true, collection, coordinator))
        _ = validate(coordinator, collection, info, item: 0, operation: .before)
        ui.dropOnGrid(info, at: coordinator.ids.count + 3)
        await endUndoGroup(model)
        coordinator.dragEnded()
        await check("a card let go past the last one goes last", model.gridRoots.last?.id == moving && coordinator.ids.last == moving)

        // A drag whose end never comes: the cards go 3 s after the button is up, with no change after it (T-1069).
        DragHold.buttonDown = { false }
        defer { DragHold.buttonDown = { NSEvent.pressedMouseButtons & 1 != 0 } }
        let held = coordinator.ids
        _ = validate(coordinator, collection, drag, item: 0, operation: .before)
        AppLog.expected.append("grid: a drag never ended")
        model.sessions.removeAll { $0.id == held[0] }
        await ui.settle(0.4)
        let stayed = coordinator.ids == held
        await check("a drag that never ends holds the cards until the button has been up 3 s, then lets them go",
                    stayed && coordinator.ids == model.shownRoots.map(\.id) && AppLog.expected.isEmpty,
                    "stayed \(stayed), \(coordinator.ids.count) cards of \(model.shownRoots.count)", within: 5)
        AppLog.expected = []
        coordinator.dragEnded()
    }
}
