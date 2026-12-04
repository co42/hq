import AppKit
import SwiftUI
import HQKit
@testable import HQCore

/// The page's sections on the keyboard: Tab and ⇧Tab round them from the tasks, and into Tasks with no row selected.
extension UITest {
    static func outlineSections(_ model: AppModel, _ ui: Driver) async {
        let ids = await makeTree(model)
        guard let outline = ui.outline, let coordinator = outline.coordinator, let a = ids["A"], let b = ids["B"], let c = ids["C"],
              let new = model.addTask(after: b, title: "Fix push")?.id else { return fail("the outline's tasks") }
        await endUndoGroup(model)
        await ui.settle(0.8)
        let rows = { ui.window.firstResponder === outline }
        let state = { "selected \(model.selectedTasks) focused \(String(describing: model.focusedTask)) responder \(ui.responder)" }
        coordinator.select(b)
        ui.window.makeFirstResponder(outline)
        await ui.settle(0.3)
        await check("the outline shows A, B, a new task and C, B selected", tops(model) == [a, b, new, c] && model.selectedTasks == [b] && rows(), state())
        await ui.key(.down)
        await check("Down on rows selects the next task", model.selectedTasks == [new] && rows(), state())
        let sections = PageSection.allCases.filter { model.hasRows($0) }
        var left = PageSection.tasks
        for section in sections.drop(while: { $0 != .tasks }).dropFirst() + sections.prefix(while: { $0 != .tasks }) {
            await ui.key(.tab)
            // The next section takes the keyboard after an update; a busy run takes longer.
            await ui.until {
                switch section {
                case .pullRequests: model.selectedItem?.hasPrefix("github:") == true
                case .sessions: ui.window.firstResponder is SessionGrid.CardCollection
                case .files: model.selectedItem?.hasPrefix("file:") == true || model.selectedItem?.hasPrefix("artifact:") == true
                case .tasks: rows()
                }
            }
            switch left {
            case .tasks: await check("Tab out of the tasks unselects their rows", model.selectedTasks.isEmpty, state())
            case .sessions: await check("Tab out of the sessions unselects the card", model.selectedSession == nil, model.selectedSession ?? "-")
            case .pullRequests, .files: break
            }
            left = section
            switch section {
            case .pullRequests:
                await check("Tab takes the keyboard to Pull Requests, first row selected", model.selectedItem?.hasPrefix("github:") == true && !rows(), state())
                let first = model.selectedItem
                await ui.key(.down)
                await check("Down selects the next pull request", model.selectedItem != first && model.selectedItem?.hasPrefix("github:") == true,
                      model.selectedItem ?? "-")
            case .sessions:
                await check("Tab takes the keyboard to the session cards", ui.window.firstResponder is SessionGrid.CardCollection && model.selectedSession != nil,
                      ui.responder)
            case .files:
                await check("Tab takes the keyboard to Files and Artifacts", model.selectedItem?.hasPrefix("file:") == true
                      || model.selectedItem?.hasPrefix("artifact:") == true, model.selectedItem ?? "-")
            case .tasks:
                break
            }
        }
        await ui.key(.tab)
        await check("Tab round the page comes back to the tasks, the row still selected", model.selectedTasks == [new] && rows(), state())
        await ui.key(.tab, .shift)
        await check("Shift-Tab goes to the section before", !rows() && model.selectedItem != nil, state())
        await ui.key(.tab)
        await check("and Tab back to the row", model.selectedTasks == [new] && rows(), state())
        // ⇧Tab goes round the page the other way, through every section.
        func reached(_ section: PageSection) -> Bool {
            switch section {
            case .pullRequests: model.selectedItem?.hasPrefix("github:") == true && model.selectedSection == .pullRequests
            case .sessions: ui.window.firstResponder is SessionGrid.CardCollection && model.selectedSession != nil
            case .files: (model.selectedItem?.hasPrefix("file:") == true || model.selectedItem?.hasPrefix("artifact:") == true) && model.selectedSection == .files
            case .tasks: rows()
            }
        }
        for section in (sections.drop(while: { $0 != .tasks }).dropFirst() + sections.prefix(while: { $0 != .tasks })).reversed() {
            await ui.key(.tab, .shift)
            await check("Shift-Tab takes the keyboard back to \(section), the section left unselected", reached(section) && model.selectedTasks.isEmpty, state())
        }
        await ui.key(.tab, .shift)
        await check("Shift-Tab round the page comes back to the tasks, the row still selected", model.selectedTasks == [new] && rows()
              && model.selectedSession == nil && model.selectedItem == nil, state())
        // Tab into Tasks with no row selected there, from each section put just before it, Sessions not first: the outline
        // takes the keyboard and selects a row. The page's scroll comes back after, for the checks below.
        let page = outline.enclosingScrollView?.contentView
        let scrolled = page?.bounds.origin
        for before in sections where before != .tasks {
            let others = [PageSection.files, .pullRequests, .sessions].filter { $0 != before }
            for order in [others + [before, .tasks], [others[0], before, .tasks, others[1]]] {
                model.sectionOrder = order
                outline.deselectAll(nil)
                model.selectSection(nil)
                model.focusedTask = nil
                await ui.settle(0.3)
                model.selectSection(before)
                model.sectionFocus = before
                await check("the keyboard in \(before), no task selected, sections \(order.map(\.rawValue))", reached(before) && model.selectedTasks.isEmpty, state())
                await ui.key(.tab)
                await check("Tab from \(before) into Tasks with no task selected gives the outline the keyboard and a row, sections \(order.map(\.rawValue))",
                      rows() && model.selectedTasks.count == 1 && model.selectedSection == .tasks, state())
            }
        }
        model.sectionOrder = PageSection.allCases
        coordinator.select(new)
        await ui.settle(0.3)
        if let page, let scrolled { page.scroll(to: scrolled) }
        await ui.settle(0.3)
    }
}
