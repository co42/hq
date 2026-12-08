import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    /// T-348, T-359, T-358, T-343: the grip moves a task, the rest of its row carries it (onto a task it links; other apps
    /// get its line); Copy, ⌘C and the modals' Copy give items' lines; Remind Me… opens New Reminder about the item.
    static func copyAndRemind(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.outline, let coordinator = outline.coordinator,
              let (collection, _) = ui.grid else { return fail("the outline and the grid are on the page") }
        model.settings.folded = []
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
        func writer() -> NSPasteboardItem? { coordinator.tableView(outline, pasteboardWriterForRow: coordinator.row(of: carried.id)) as? NSPasteboardItem }
        // The whole card drags (2026-11-10): no grip, from its title or anywhere on it the task moves, and other apps get its line.
        _ = outline.canDragRows(with: IndexSet(integer: index), at: cell.title.convert(NSPoint(x: cell.title.bounds.midX, y: cell.title.bounds.midY), to: outline))
        let moved = writer()
        await check("a drag from anywhere on the card moves the task, and gives other apps its line", moved?.string(forType: DragItem.taskType) == "\(carried.id)"
              && moved?.data(forType: DragItem.itemType) == nil && moved?.string(forType: .string) == line, moved?.string(forType: .string) ?? "no line")
        await check("no grip: no open hand over the outline", !outline.trackingAreas.contains { $0.owner === outline && $0.options.contains(.cursorUpdate) })
        // Onto another task: the drop menu's Link to.
        let drag = FakeDrag(tasks: [carried.id], source: outline)
        let pick = DropMenu.pick
        DropMenu.pick = { menu, _ in menu.items.first { $0.title.hasPrefix("Link to") } }
        ui.drop(drag, on: target.id)
        await ui.settle(0.4)
        DropMenu.pick = pick
        await endUndoGroup(model)
        await check("Link to: the task links to the target only, and neither moved", model.isLinked(.task(carried.id), to: target.id)
              && model.taskTree.parent(of: carried.id) == nil && model.outputs(ofTask: target.id).contains(.task(carried.id))
              && !model.outputs(ofTask: carried.id).contains(.task(target.id)))
        await ui.undo()
        await check("Undo unlinks them", !model.isLinked(.task(carried.id), to: target.id))

        // Copy and ⌘C (T-358): the rows', the card's and the open item's lines.
        Pasteboard.copied = nil
        outline.selectRowIndexes([ui.row(carried.id)], byExtendingSelection: false)
        outline.copy(nil)
        await check("⌘C on a selected row copies its line", Pasteboard.copied == line, Pasteboard.copied ?? "nothing")
        if let session = model.gridRoots.first {
            model.selectedSession = session.id
            collection.copy(nil)
            await check("⌘C on a card copies its session's line", Pasteboard.copied == "Session \(session.id): \(session.name)", Pasteboard.copied ?? "nothing")
        }
        // Copy in a modal's header is menuBar's (a task's line, a PR's link); a session has no Remind Me….
        if let session = model.gridRoots.first {
            await ui.open(.session(session.id))
            _ = await ui.steadyAnchor("session-main-action", within: 3)
            await ui.settle()
            await check("a session's modal has no Remind Me…", ui.anchor("item-remind-me") == nil)
            await ui.closeModal()
        }

        // Remind Me… (T-343): the card's menu (no button on the card since 2026-11-10).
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
        // A PR's window: Snooze in its header, Snooze ▸'s times; a time snoozes it at once, Custom… opens New Reminder… (2026-12-08, Co).
        if let pr = model.reviewRequests.first(where: { model.standing($0).away == nil }) {
            await ui.open(.github(pr.url))
            _ = await ui.steadyAnchor("item-snooze", within: 3)
            await check("a PR's window has Snooze in its header, no Remind Me…", ui.anchor("item-snooze") != nil && ui.anchor("item-remind-me") == nil)
            let snoozes = ReminderTime.Preset.available(now: model.now).map(\.title) + ["Custom…"]
            let items = UITest.menu(SnoozeItems(url: pr.url), model).items.filter { !$0.isSeparatorItem }.map(\.title)
            await check("its pull-down lists Snooze ▸'s times, then Custom…", items == snoozes, items.joined(separator: " | "))
            let count = model.notices.count
            await UITest.endUndoGroup(model)
            UITest.perform(UITest.menu(SnoozeItems(url: pr.url), model), "Tomorrow")
            await check("a time snoozes it at once: one reminder, no sheet, the PR in Snoozed", model.notices.count == count + 1
                  && model.modal == .github(pr.url) && model.prGroup(pr) == .snoozed, "\(model.prGroup(pr))")
            await UITest.endUndoGroup(model)
            _ = await ui.undo()
            await check("Undo takes the snooze back", model.notices.count == count && model.prGroup(pr) != .snoozed)
            UITest.perform(UITest.menu(SnoozeItems(url: pr.url), model), "Custom…")
            await ui.until(2) { model.modal == .newReminder }
            await check("Custom… opens New Reminder over the PR, linked to it", model.modalStack.last == .github(pr.url)
                  && ui.anchor("new-reminder-link:github:\(pr.url)") != nil)
            model.back()
            await check("Cancel goes back to the PR", model.modal == .github(pr.url))
            await ui.closeModal()
        } else {
            fail("a review in the seed, not snoozed nor dismissed")
        }
        // The two tasks stay: deleted here, in a test window behind the user's, their rows' slide-out never ends and leaves
        // their views below the outline for the sweep to find (2026-11-09).
    }
}
