import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    /// A file dragged onto a task's row links it there; a PR takes the same drop.
    static func linkDrops(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.outline, let coordinator = outline.coordinator,
              let target = model.addTask(status: .todo, title: "Drop a link here"),
              let file = model.addFile(title: "Dragged note", body: "# Dragged note\n", session: nil, task: nil) else {
            return fail("a task and a file to drop on it")
        }
        await endUndoGroup(model)
        await ui.settle(0.4)
        let row = OutlineDrop.onto(target.id)
        let drag = FakeDrag(item: ModalRoute.file(file.id).selectionKey, source: nil)
        let proposed = coordinator.validateDrop(drag, at: row)
        await check("a file dragged onto a task's row proposes a link", proposed == .link)
        ui.drop(drag, on: target.id)
        await endUndoGroup(model)
        await check("dropped, it links to that task and shows under its row", model.isLinked(.file(file.id), to: target.id)
              && model.outputs(ofTask: target.id).contains(.file(file.id)))
        await check("dragged there again, it's refused", coordinator.validateDrop(drag, at: row) == [])
        await ui.undo()
        await check("Undo unlinks it", !model.isLinked(.file(file.id), to: target.id))
        model.link(.file(file.id), to: target.id)
        await endUndoGroup(model)
        await ui.settle(0.4)
        // Each change to its links and PRs shows on its card a main-loop turn after it, nothing left due, also on a card the
        // table made between refreshes: hidden by a search, it comes back as it comes into view (T-1198).
        let pr = (model.github?.items ?? []).first { $0.kind == .pullRequest }.map { ModalRoute.github($0.url) }
        let routes: [ModalRoute] = [.file(file.id)] + (pr.map { [$0] } ?? [])
        model.search = "no task has these words"
        await ui.settle(0.3)
        model.search = ""
        await ui.settle(0.3)
        ui.show(row: ui.row(target.id), in: outline)
        var misses: [String] = []
        for round in 0..<24 {
            for route in routes { if round % 2 == 0 { model.unlink(route, from: target.id) } else { model.link(route, to: target.id) } }
            await Self.nextTurn()
            let cell = ui.taskCell(target.id, make: false)
            let shown = Set(((cell?.prs.tokens ?? []) + (cell?.links.tokens ?? [])).flatMap(\.routes))
            let wanted = Set(model.outputs(ofTask: target.id).filter { $0.taskID == nil })
            if cell?.id != target.id || shown != wanted || coordinator.follow.pending {
                misses.append("round \(round): cell \(cell.map { "T-\($0.id ?? 0)" } ?? "none") shows \(shown), model's \(wanted), due \(coordinator.follow.pending)")
                coordinator.refresh()
                misses.append("after a refresh it shows \(((cell?.prs.tokens ?? []) + (cell?.links.tokens ?? [])).flatMap(\.routes))")
            }
        }
        await endUndoGroup(model)
        await check("each change to a task's links and PRs shows on its card a turn after it", pr != nil && misses.isEmpty,
                    pr == nil ? "no PR in the seed" : misses.prefix(4).joined(separator: "; "))
        if let pr { model.unlink(pr, from: target.id) }
        await endUndoGroup(model)
        let chip = ModalRoute.file(file.id).chipKey(task: target.id)
        // A right-click on the file's link on the card shows the link's menu.
        func linkPoint() -> NSPoint? { ui.taskCell(target.id, make: false)?.links.windowPoint(of: .file(file.id)) }
        // Under the pointer, where the card's links show.
        let hovered = ui.outline.flatMap { outline -> OutlineRowView? in
            ui.show(row: ui.row(target.id), in: outline)
            return ui.rowView(target.id, in: outline)
        }
        if let hovered { enter(hovered, true, ui) }
        defer { if let hovered { enter(hovered, false, ui) } }
        await ui.settle(0.3)
        var pressed = "no point"
        let shown = await ui.capturingFaceMenu {
            if let outline = ui.outline, let point = linkPoint() {
                pressed = linkPress(outline, ui, target.id, point)
                ui.press(outline, at: point, on: .links, right: true)
            } else {
                let cell = ui.taskCell(target.id, make: false)
                pressed = "no point: outline \(ui.outline != nil), row \(ui.row(target.id)), cell \(cell.map { "T-\($0.id ?? 0)" } ?? "none"), card's links \(cell?.links.tokens.map(\.routes) ?? []), "
                    + "hidden \(cell?.links.isHidden ?? true), model's \(model.outputs(ofTask: target.id)), refresh due \(ui.outline?.coordinator?.follow.pending ?? false)"
            }
        }
        if pressed.hasPrefix("no point") {
            let start = Date.now
            await ui.until(2) { linkPoint() != nil }
            pressed += String(format: "; the link showed %.2f s later", Date.now.timeIntervalSince(start))
        }
        shown?.menu.update()
        await check("a right-click on a link on its task's card shows the link's menu", shown?.id == chip
                   && shown?.menu.items.contains { $0.title == "Unlink from T-\(target.id)" } == true,
              shown?.id ?? "no menu: \(pressed)")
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
        model.deleteTasks([target.id])
        await endUndoGroup(model)
        await ui.settle(0.3)
    }

    /// Once what this main-loop turn queued has run: a refresh a change made due comes before it.
    static func nextTurn() async {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }

    /// Where a press on a task's link lands, as the table sees it: the row it hits against the task's, and its card's cell.
    private static func linkPress(_ outline: TaskOutlineView, _ ui: Driver, _ id: Int, _ point: NSPoint) -> String {
        let hit = outline.row(at: outline.convert(point, from: nil))
        let cell = ui.taskCell(id, make: false)
        let cellRow = cell.map { outline.row(for: $0) } ?? -2
        let rect = ui.row(id) >= 0 ? outline.convert(outline.rect(ofRow: ui.row(id)), to: nil) : .zero
        let frame = cell.map { $0.convert($0.bounds, to: nil) } ?? .zero
        return "at \(point): hit row \(hit), task's row \(ui.row(id)), its cell's row \(cellRow), row rect \(rect), cell \(frame), "
            + "links hidden \(cell?.links.isHidden ?? true), needs layout \(outline.needsLayout), rows \(outline.numberOfRows)"
    }
}
