import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    /// Last, as they move the page and the keyboard: a task whose last subtask goes loses its chevron; Tab scrolls into view.
    static func lateChecks(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.outline, let coordinator = outline.coordinator else { return fail("the outline is on the page") }
        // Every section folds to its header: Tab passes a folded one, Tasks keeps only its header.
        if model.hasRows(.files) {
            model.folded = [.files]
            await ui.until { !model.hasRows(.files) }
            let next = model.moveSection(from: .tasks, by: 1)
            await check("a folded section has no rows for Tab", !model.hasRows(.files) && next != .files, String(describing: next))
            model.folded = []
            await ui.settle(0.3)
        }
        model.folded = [.tasks]
        let header = coordinator.node(.header)
        await check("folded, Tasks shows its header and no rows", outline.row(forItem: header) >= 0 && outline.numberOfChildren(ofItem: header) == 0)
        if let added = require("a task added while folded", model.addTask(status: .todo, title: "Added while folded")) {
            model.show(newTask: added.id)
            await ui.settle(0.5) // T-954: a change right after it leaves rows off their place
            await check("a task New Task… adds unfolds Tasks", !model.folded.contains(.tasks) && outline.numberOfChildren(ofItem: header) > 0)
            model.deleteTasks([added.id])
        }
        model.selectSection(nil)
        await ui.settle(0.3)
        if let parent = require("a parent task", model.addTask(status: .todo, title: "Parent of one")), let child = require("its only child", model.addSubtask(to: parent.id, title: "Only child")) {
            await endUndoGroup(model)
            await ui.settle(0.5)
            let had = outline.isExpandable(coordinator.node(.task(parent.id)))
            model.deleteTasks([child.id])
            await endUndoGroup(model)
            await ui.settle(0.5) // T-954
            await check("a task whose last subtask is deleted loses its chevron", had && !outline.isExpandable(coordinator.node(.task(parent.id))) && coordinator.snapshot.foldable.contains(parent.id) == false)
            model.deleteTasks([parent.id])
            await endUndoGroup(model)
        }
        // As wide as the screen and back: every card's line stays at its card's left (once seen in its middle at full screen).
        func offCards() -> [String] {
            var off: [String] = [], seen = 0, views = 0
            outline.enumerateAvailableRowViews { _, row in
                views += 1
                guard let cell = outline.view(atColumn: 1, row: row, makeIfNecessary: false) as? TaskCell, let superview = cell.superview else { return }
                seen += 1
                let shown = outline.convert(cell.frame, from: superview), wanted = outline.frameOfCell(atColumn: 1, row: row)
                if abs(shown.minX - wanted.minX) > 1 || abs(shown.width - wanted.width) > 1 { off.append("row \(row): \(Int(shown.minX)) for \(Int(wanted.minX))") }
            }
            return seen == 0 ? ["no card in view (\(views) row views of \(outline.numberOfRows) rows, \(outline.visibleRect))"] : off
        }
        // Cards to judge, a story's tray among them, in view.
        let cards = [model.addTask(status: .todo, title: "A card"), model.addTask(status: .todo, title: "A story")].compactMap(\.self)
        let step = cards.last.flatMap { model.addSubtask(to: $0.id, title: "Its step") }
        await endUndoGroup(model)
        await ui.settle(0.5)
        ui.show(row: 0, in: outline)
        await ui.settle(0.3)
        let original = ui.window.frame
        if require("a card and a story with its step to judge", cards.count == 2 ? step : nil) != nil, let screen = require("the window's screen", ui.window.screen?.visibleFrame) {
            ui.window.setFrame(NSRect(x: screen.minX, y: original.minY, width: screen.width, height: original.height), display: true, animate: true)
            await ui.settle(0.8)
            let wide = offCards()
            ui.window.setFrame(original, display: true, animate: true)
            await ui.settle(0.8)
            let back = offCards()
            await check("as wide as the screen and back, every card's line stays at its card's left", wide.isEmpty && back.isEmpty,
                  (wide + back).prefix(4).joined(separator: "; "))
        }
        model.deleteTasks(cards.map(\.id) + [step?.id].compactMap(\.self))
        await endUndoGroup(model)
        // Shift-Tab from Tasks to Pull Requests, far down the page, brings the selected row into view.
        if let scroll = require("the outline's scroll view", outline.enclosingScrollView) {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: max((scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height, 0)))
            scroll.reflectScrolledClipView(scroll.contentView)
            await ui.settle(0.3)
            model.parkedItems[.pullRequests] = nil
            model.selectedItem = nil
            model.moveSection(from: .tasks, by: -1)
            await ui.until { model.selectedItem?.hasPrefix("github:") == true }
            func view() -> NSView? {
                let row = model.selectedItem.flatMap { key in model.githubItem(String(key.dropFirst("github:".count))) }
                return row.flatMap { ui.anchorView("pr:\($0.number)") }
            }
            await check("Shift-Tab to Pull Requests from far down the page scrolls its selected row into view", view().map { !$0.visibleRect.isEmpty } == true,
                  model.selectedItem ?? "-")
            // The keyboard goes back to the outline, as the next checks expect.
            model.selectSection(nil)
            ui.window.makeFirstResponder(outline)
            await ui.settle(0.3)
        }
    }
}
