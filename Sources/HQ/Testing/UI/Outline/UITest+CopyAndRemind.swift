import AppKit
import SwiftUI
import HQKit

extension UITest {
    /// T-348, T-359, T-358, T-343: the grip moves a task, the rest of its row carries it (onto a task or a card it links;
    /// other apps get its line); Copy, ⌘C and the modals' Copy give items' lines; Remind Me… opens New Reminder about the item.
    static func copyAndRemind(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.outline, let coordinator = outline.coordinator,
              let (collection, cards) = ui.grid else { return fail("the outline and the grid are on the page") }
        model.folded = []
        model.search = ""
        guard let carried = model.addTask(status: .todo, title: "Carry me"),
              let target = model.addTask(status: .todo, title: "Link it here") else { return fail("tasks to drag") }
        await endUndoGroup(model)
        await ui.settle(0.5)
        let index = ui.row(carried.id)
        ui.show(row: index, in: outline)
        await ui.settle(0.2)
        guard let faces = ui.facesCell(carried.id), let cell = ui.taskCell(carried.id) else { return fail("the row's cells") }
        faces.layoutSubtreeIfNeeded()
        let line = "Task \(carried.key): Carry me"
        func writer() -> NSPasteboardItem? { coordinator.outlineView(outline, pasteboardWriterForItem: coordinator.node(.task(carried.id))) as? NSPasteboardItem }
        // The whole card drags (2026-11-10): no grip, from its title or anywhere on it the task moves, and other apps get its line.
        _ = outline.canDragRows(with: IndexSet(integer: index), at: cell.title.convert(NSPoint(x: cell.title.bounds.midX, y: cell.title.bounds.midY), to: outline))
        let moved = writer()
        await check("a drag from anywhere on the card moves the task, and gives other apps its line", moved?.string(forType: DragItem.taskType) == "\(carried.id)"
              && moved?.data(forType: DragItem.itemType) == nil && moved?.string(forType: .string) == line, moved?.string(forType: .string) ?? "no line")
        await check("no grip: no open hand over the outline", !outline.trackingAreas.contains { $0.owner === outline && $0.options.contains(.cursorUpdate) })
        // Onto another task: the drop menu (Link to among its choices), never onto itself.
        let drag = FakeDrag(tasks: [carried.id], source: outline)
        let onto = coordinator.node(.task(target.id))
        await check("a task dragged onto another task's card is taken (the drop menu asks)",
              coordinator.outlineView(outline, validateDrop: drag, proposedItem: onto, proposedChildIndex: NSOutlineViewDropOnItemIndex) == .move)
        await check("never onto itself", coordinator.outlineView(outline, validateDrop: drag, proposedItem: coordinator.node(.task(carried.id)),
                                                           proposedChildIndex: NSOutlineViewDropOnItemIndex) == [])
        let pick = OutlineCoordinator.pickDropChoice
        OutlineCoordinator.pickDropChoice = { menu, _ in menu.items.first { $0.title.hasPrefix("Link to") } }
        ui.drop(drag, on: target.id)
        await ui.settle(0.4)
        OutlineCoordinator.pickDropChoice = pick
        await endUndoGroup(model)
        await check("Link to: the task links to the target only, and neither moved", model.isLinked(.task(carried.id), to: target.id)
              && model.taskTree.parent(of: carried.id) == nil && model.outputs(ofTask: target.id).contains(.task(carried.id))
              && !model.outputs(ofTask: carried.id).contains(.task(target.id)))
        await ui.undo()
        await check("Undo unlinks them", !model.isLinked(.task(carried.id), to: target.id))
        // Onto a session's card it links to that session.
        if let session = model.gridRoots.first {
            await check("a task carried onto a card proposes a link onto it", validate(cards, collection, drag, item: 0, operation: .before).0 == .link)
            ui.dropOnGrid(drag, at: 0)
            cards.dragEnded()
            await endUndoGroup(model)
            await check("dropped, the task is linked to that session", model.task(carried.id)?.sessions.contains(session.id) == true)
            await ui.undo()
        }

        // Copy and ⌘C (T-358): the rows', the card's and the open item's lines.
        Pasteboard.copied = nil
        outline.selectRowIndexes([index], byExtendingSelection: false)
        outline.copy(nil)
        await check("⌘C on a selected row copies its line", Pasteboard.copied == line, Pasteboard.copied ?? "nothing")
        if let press = ui.mouseEvent(.leftMouseDown, at: .zero) { cell.key.mouseDown(with: press) }
        await check("a click on the key copies the same line", Pasteboard.copied == line, Pasteboard.copied ?? "nothing")
        if let session = model.gridRoots.first {
            model.selectedSession = session.id
            collection.copy(nil)
            await check("⌘C on a card copies its session's line", Pasteboard.copied == "Session \(session.id): \(session.name)", Pasteboard.copied ?? "nothing")
        }
        var routes: [ModalRoute] = [.task(target.id)]
        routes += model.gridRoots.prefix(1).map { .session($0.id) }
        routes += model.files.prefix(1).map { .file($0.id) }
        routes += model.artifacts.prefix(1).map { .artifact($0.id) }
        routes += (model.github?.items ?? []).filter { $0.kind == .pullRequest }.prefix(1).map { .github($0.url) }
        for route in routes {
            await ui.open(route)
            // Its own page shown and holding still, the header's actions laid out for it: a click before lands on the last
            // item's header (T-518).
            let page = switch route {
            case .task: "task-main-action"
            case .session: "session-main-action"
            case .file: "file-page"
            case .artifact: "artifact-page"
            default: "github-page"
            }
            _ = await ui.steadyAnchor(page, within: 3)
            Pasteboard.copied = nil
            await ui.click(ui.anchor("copy-item"), inSheet: true)
            // An item with a link copies the link, as Copy Link does (T-619).
            let expected = model.link(of: route) ?? route.address ?? model.line(of: route)
            await check("the modal's Copy copies the item's link or line: \(route.selectionKey.prefix { $0 != ":" })", Pasteboard.copied == expected,
                  "\(route.selectionKey): \(Pasteboard.copied ?? "nothing")")
            if case .session = route {
                await ui.settle()
                await check("a session's modal has no Remind Me…", ui.anchor("item-remind-me") == nil)
            } else {
                await check("and Remind Me…", ui.anchor("item-remind-me") != nil)
            }
            await ui.closeModal()
        }

        // Remind Me… (T-343): the card's menu (no button on the card since 2026-11-10), then the PR modal's.
        let targetRow = ui.row(target.id)
        // The task selected: the menu acts on it.
        outline.selectRowIndexes([targetRow], byExtendingSelection: false)
        guard let row = ui.taskCell(target.id), let taskMenu = coordinator.menu(forRow: targetRow) else {
            return fail("the task's card and its menu")
        }
        taskMenu.update()
        guard let remindItem = taskMenu.items.firstIndex(where: { $0.title == "Remind Me…" }) else {
            return fail("the card's menu has Remind Me…", taskMenu.items.map(\.title).joined(separator: ", "))
        }
        await check("no Remind Me… button on the card", !row.subviews.contains { ($0 as? NSButton)?.toolTip?.hasPrefix("Remind me") == true })
        taskMenu.performActionForItem(at: remindItem)
        await check("it opens New Reminder with the task linked", model.modal == .newReminder && ui.anchor("new-reminder-link:task:\(target.id)") != nil)
        let before = model.notices.count
        await ui.click(ui.anchor("new-reminder-add"), inSheet: true)
        await ui.until(2) { model.modal == nil }
        await check("Add Reminder with no words of the user's: the task's title, linked to it", model.notices.count == before + 1
              && model.notices.last?.text == "Link it here" && model.notices.last?.links == ["task:\(target.id)"], "\(String(describing: model.notices.last))")
        if model.notices.count == before + 1, let added = model.notices.last { model.removeNotice(added.id) }
        if let pr = (model.github?.items ?? []).first(where: { $0.kind == .pullRequest }) {
            await ui.open(.github(pr.url))
            await ui.click(ui.anchor("item-remind-me"), inSheet: true)
            await ui.until(2) { model.modal == .newReminder }
            await check("a PR's modal opens it over the PR, linked to it", model.modalStack.last == .github(pr.url)
                  && ui.anchor("new-reminder-link:github:\(pr.url)") != nil)
            model.back()
            await check("Cancel goes back to the PR", model.modal == .github(pr.url))
            await ui.closeModal()
        }
        // The two tasks stay: deleted here, in a test window behind the user's, their rows' slide-out never ends and leaves
        // their views below the outline for the sweep to find (2026-11-09).
        func outside() -> [NSView] {
            outline.subviews.filter { $0 is NSTableRowView && !$0.isHidden
                && !outline.bounds.insetBy(dx: -1, dy: -1).contains(NSPoint(x: $0.frame.midX, y: $0.frame.midY)) }
        }
        await check("the outline fits its rows after the drops, the copies and the reminders", outside().isEmpty,
              "outline \(Int(outline.bounds.height)), outside at \(outside().map { Int($0.frame.minY) })")
    }
}
