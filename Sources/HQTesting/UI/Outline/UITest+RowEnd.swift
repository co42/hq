import AppKit
import HQKit
@testable import HQCore

/// A row's end under the pointer, selected and kept (2026-12-10, Co): the links and buttons sit before what's blocked, the
/// progress and the PRs, over the title's end, and cover none of them; a task with no subtasks keeps no room for a progress.
extension UITest {
    static func rowEnd(_ model: AppModel, _ ui: Driver) async {
        let gh = "https://github.com/acme/"
        let long = "and a title long enough to run under its links and buttons at the end of its line, whatever the window's width"
        guard let story = model.addTask(status: .doing, title: "A story with links, " + long, body: "Its words."),
              let block = model.addSubtask(to: story.id, title: "A block with links, " + long),
              let leaf = model.addSubtask(to: block.id, title: "Under the block"),
              let held = model.addSubtask(to: block.id, title: "Blocked under the block"),
              let plain = model.addSubtask(to: story.id, title: "No subtasks, beside a block"),
              let file = model.addFile(title: "Row end note", body: "# Row end note\n"),
              let artifact = model.artifacts.first?.id else {
            return fail("a story, a block with subtasks, a task without, a file and an artifact")
        }
        model.setStatus(leaf.id, .doing)
        model.block(held.id, reason: "Waits on the CDN")
        model.changeTask(block.id, "Seed") { $0.body = "Its words." }
        for id in [story.id, block.id] {
            for route: ModalRoute in [.github(gh + "registry/pull/418"), .github(gh + "static-cdn/pull/520"), .file(file.id), .artifact(artifact),
                                      .web(SeedData.webLink), .web("https://example.com/a-second-page")] {
                model.link(route, to: id)
            }
        }
        model.link(.github(gh + "registry/pull/405"), to: plain.id)
        model.setFold(story.id, .all)
        model.setFold(block.id, .all)
        await endUndoGroup(model)
        guard let outline = ui.outline else { return fail("the outline on the page") }
        let frame = ui.window.frame
        // At its narrowest, so a header's links and buttons reach back over its second line.
        ui.window.setContentSize(NSSize(width: Metric.windowMin.width, height: frame.height))
        await ui.settle(0.5)
        defer { ui.window.setFrame(frame, display: true) }

        /// What tells the story, each shown whole: no zone button over it, no fade on it.
        func covered(_ cell: TaskCell) -> [String] {
            let story: [(String, NSView)] = [("progress", cell.progress), ("blocked count", cell.blockedCount), ("PRs", cell.prs)]
            let zone = [cell.links, cell.note, cell.filter].filter { !$0.isHidden }
            return (cell.zone.shown ? [] : ["links and buttons hidden"]) + story.compactMap { name, view in
                if view.isHidden { return "\(name) hidden" }
                let faded = view.layer?.mask != nil
                let under = zone.contains { $0.frame.intersects(view.frame) }
                return faded || under ? name + (faded ? " faded" : "") + (under ? " under the zone" : "") : nil
            }
        }
        func placed(_ cell: TaskCell) -> String {
            func span(_ view: NSView) -> String { view.isHidden ? "hidden" : "\(Int(view.frame.minX))–\(Int(view.frame.maxX))" }
            return "links \(span(cell.links)), note \(span(cell.note)), filter \(span(cell.filter)), progress \(span(cell.progress)), "
                + "blocked \(span(cell.blockedCount)), PRs \(span(cell.prs)), title from \(Int(cell.title.frame.minX))"
        }
        /// A task's row in view and its card in it: the row view the pointer enters is the one drawn.
        func drawn(_ id: Int) async -> (row: OutlineRowView, cell: TaskCell)? {
            ui.show(row: ui.row(id, in: outline), in: outline)
            await ui.settle(0.2)
            guard let row = ui.rowView(id), let cell = ui.taskCell(id, make: false), cell.superview === row else { return nil }
            return (row, cell)
        }
        func states(_ id: Int, _ name: String) async {
            outline.deselectAll(nil)
            guard let (row, _) = await drawn(id) else { return fail("\(name)'s row in view, its card in it") }
            enter(row, true, ui)
            await ui.settle(0.3)
            if let cell = taskCell(ui, id) {
                await check("hovered, \(name) keeps its progress, blocked count and PRs: its links and buttons sit before them",
                            covered(cell).isEmpty, (covered(cell) + [placed(cell)]).joined(separator: ", "))
            }
            enter(row, false, ui)
            outline.selectRowIndexes([ui.row(id, in: outline)], byExtendingSelection: false)
            await ui.settle(0.3)
            if let cell = taskCell(ui, id) {
                await check("selected, \(name) keeps them too", covered(cell).isEmpty, (covered(cell) + [placed(cell)]).joined(separator: ", "))
            }
            outline.selectRowIndexes([ui.row(id, in: outline), ui.row(plain.id, in: outline)], byExtendingSelection: false)
            await ui.settle(0.3)
            if let cell = taskCell(ui, id) {
                await check("kept among several, \(name) keeps them too", covered(cell).isEmpty, (covered(cell) + [placed(cell)]).joined(separator: ", "))
            }
            outline.deselectAll(nil)
        }
        await states(story.id, "a story's header")
        await states(block.id, "a block's line")

        // No subtasks beside a sibling with a progress: under the pointer, no hole between its PRs and its time.
        if let (row, _) = await drawn(plain.id) {
            enter(row, true, ui)
            await ui.settle(0.3)
            if let cell = taskCell(ui, plain.id), let sibling = taskCell(ui, block.id) {
                let gap = cell.age.frame.minX - cell.prs.frame.maxX
                await check("hovered, a task with no subtasks beside one with leaves no room for a progress", cell.zone.shown && cell.progress.isHidden
                            && !cell.prs.isHidden && abs(gap - Space.sm) < 0.5 && abs(cell.age.frame.minX - sibling.age.frame.minX) < 0.5,
                            "PRs end \(Int(cell.prs.frame.maxX)), time starts \(Int(cell.age.frame.minX)), its sibling's \(Int(sibling.age.frame.minX))")
            }
            enter(row, false, ui)
        } else {
            fail("the task without subtasks in view, its card in it")
        }
        model.deleteTasks([story.id])
        await endUndoGroup(model)
        if let page = TestReset.pageScroll(ui.window) {
            page.contentView.scroll(to: NSPoint(x: 0, y: -page.contentView.contentInsets.top))
            page.reflectScrolledClipView(page.contentView)
        }
    }
}
