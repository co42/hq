import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    // MARK: Outline drops

    static func outlineDrops(_ model: AppModel, _ ui: Driver) async {
        await linkDrops(model, ui)
        let ids = await makeTree(model)
        model.showBacklog = true
        await ui.settle(0.8)
        guard let outline = ui.find(TaskOutlineView.self), let coordinator = outline.coordinator,
              let a = ids["A"], let a1 = ids["A1"], let b = ids["B"], let c = ids["C"], let d = ids["D"], let e = ids["E"] else {
            return fail("the outline for drops")
        }
        let tree = { model.taskTree }
        // The Task menu acts on the selected row; a task goes to the backlog in its place, its subtasks still nested.
        coordinator.select(a)
        await ui.settle(0.3)
        await check("the Task menu targets the selected row", MenuState.shared.tasks == [a], "\(MenuState.shared.tasks)")
        let family = tree().children(of: a)
        model.toggleBacklog(MenuState.shared.tasks)
        await endUndoGroup(model)
        await check("a task goes to the backlog in its place, its subtasks still nested", model.task(a)?.status == .backlog && tree().top().first == a
                    && tree().children(of: a) == family, "\(tree().top()) \(tree().children(of: a))")
        model.undoManager?.undo()
        await ui.settle(0.3)
        await check("one Undo brings it back", tops(model) == [a, b, c], "\(tops(model))")
        outline.deselectAll(nil)
        func drop(_ moving: [Int], on item: OutlineNode.Kind?, index: Int) async -> (NSDragOperation, Bool) {
            let info = FakeDrag(tasks: moving, source: outline)
            let parent = item.map { coordinator.node($0) }
            let operation = coordinator.outlineView(outline, validateDrop: info, proposedItem: parent, proposedChildIndex: index)
            guard operation == .move else { return (operation, false) }
            let accepted = coordinator.outlineView(outline, acceptDrop: info, item: parent, childIndex: index)
            coordinator.dragEnded()
            await endUndoGroup(model)
            return (operation, accepted)
        }
        _ = await drop([c], on: .header, index: 0)
        await ui.settle(0.3)
        await check("a drop between rows lands there", tops(model) == [c, a, b])
        let name = model.undoManager?.undoActionName ?? "-"
        let orders = model.tasks.map { "\($0.id):\($0.order)" }
        model.undoManager?.undo()
        await ui.settle(0.3)
        await check("Undo puts it back", tops(model) == [a, b, c], "undid \(name), \(orders) → \(model.tasks.map { "\($0.id):\($0.order)" }) redo \(model.undoManager?.redoActionName ?? "-")")
        _ = await drop([b], on: .task(a), index: NSOutlineViewDropOnItemIndex)
        await ui.settle(0.3)
        await check("a drop on a row makes it the last child", tree().children(of: a).last == b)
        model.undoManager?.undo()
        await ui.settle(0.3)
        _ = await drop([a], on: .header, index: NSOutlineViewDropOnItemIndex)
        await ui.settle(0.3)
        await check("a drop on the list's header goes to its end, with its subtasks", tree().top().last == a && tree().parent(of: a1) == a)
        model.undoManager?.undo()
        await ui.settle(0.3)
        _ = await drop([d], on: .header, index: 1)
        await ui.settle(0.3)
        await check("a backlog task dropped among the others lands between rows, still in the backlog", tree().top() == [a, d, b, c, e]
                    && model.task(d)?.status == .backlog, "\(tree().top())")
        model.undoManager?.undo()
        await ui.settle(0.3)
        // With the backlog hidden, a drop between two cards lands right before the card under the line, wherever hidden ones sit.
        model.showBacklog = false
        model.toggleBacklog([b])
        await endUndoGroup(model)
        await ui.settle(0.4)
        _ = await drop([e], on: .header, index: 1)
        await ui.settle(0.3)
        await check("over hidden tasks, a drop lands right before the card under the line", tree().top() == [a, b, e, c, d], "\(tree().top())")
        model.undoManager?.undo()
        await ui.settle(0.3)
        let refused = await drop([a], on: .task(a1), index: NSOutlineViewDropOnItemIndex)
        await check("a drop into its own subtree is refused", refused.0 == [] && tree().parent(of: a) == nil)
        // A drag that ends outside the window leaves no drop target behind.
        coordinator.dragEnded()
        await check("a cancelled drag leaves no row marked as a drop target", (0..<outline.numberOfRows).allSatisfy { !(outline.rowView(atRow: $0, makeIfNecessary: false)?.isTargetForDropOperation ?? false) })
        model.showBacklog = false
    }
}
