import AppKit
import HQKit
@testable import HQCore

/// On a 756 pt window, a subtask's title keeps its whole width before its project and tags do: the tags hide first, then
/// the project, and the title's tooltip names them; selected, the chips show again (T-968). A header's chips are on its
/// second line up to its time, its title, PRs and links on its first, so its links never cost its chips (2026-12-07, Co).
extension UITest {
    static func narrowChips(_ model: AppModel, _ ui: Driver, _ outline: TaskOutlineView, _ coordinator: OutlineCoordinator) async {
        let long = "Retry budget for blob uploads that time out on slow mirrors, with a jitter per part and a cap per push"
        guard let story = model.addTask(status: .todo, title: "Prefetch window for the CDN workers moved to the machines of the new region"),
              let card = model.addSubtask(to: story.id, title: long) else { return fail("a story and a subtask with chips") }
        model.setProject(story.id, "CDN")
        model.setProject(card.id, "Registry")
        for id in [card.id, story.id] { model.setTags(id, ["perf", "infra"]) }
        let frame = ui.window.frame
        defer { ui.window.setFrame(frame, display: true) }
        ui.window.setContentSize(NSSize(width: 756, height: 640)) // grid: ok a half-laptop window
        await ui.settle(0.4)
        func cell(_ id: Int) -> TaskCell? {
            let row = coordinator.row(of: id)
            guard row >= 0 else { return nil }
            outline.scrollRowToVisible(row)
            let cell = ui.taskCell(id, in: outline)
            cell?.layoutSubtreeIfNeeded()
            return cell
        }
        /// What breaks the order on a line: a chip beside a cut title, a tag without its project, a hidden chip its tooltip leaves out.
        func faults(_ id: Int) -> [String] {
            guard let cell = cell(id) else { return ["T-\(id): no row"] }
            let font = cell.title.font ?? KitType.title.nsFont
            let natural = ceil((cell.title.stringValue as NSString).size(withAttributes: [.font: font]).width) + Space.sm
            let beside = [cell.project, cell.labels].contains { !$0.isHidden && $0.frame.minY < cell.title.frame.maxY }
            var found: [String] = []
            if beside, cell.title.frame.width + 0.5 < natural {
                found.append("T-\(id): title \(Int(cell.title.frame.width)) of \(Int(natural)) pt beside its chips")
            }
            if cell.project.isHidden, !cell.labels.isHidden { found.append("T-\(id): tags show without the project") }
            if cell.project.isHidden, cell.title.toolTip?.contains(model.task(id)?.project ?? "-") != true {
                found.append("T-\(id): its tooltip leaves out the project (\(cell.title.toolTip ?? "none"))")
            }
            return found
        }
        let ids = [card.id, story.id]
        await check("at 756 pt a subtask's and a header's title keep their width: tags hide, then the project, named in the title's tooltip",
                    ids.allSatisfy { cell($0) != nil } && cell(card.id)?.labels.isHidden == true && ids.flatMap(faults).isEmpty, ids.flatMap(faults).joined(separator: "; "))
        await check("a header's project shows on its second line, under its title", cell(story.id).map { !$0.project.isHidden && $0.project.frame.minY >= $0.title.frame.maxY - 1 } == true)
        // With a PR and links, they stay on its first line, its time and chevron on its middle: its second line keeps its
        // project and tags up to its time.
        model.link(.github("https://github.com/example/registry/pull/418"), to: story.id)
        for url in ["https://example.com/a-first-page", "https://example.com/a-second-page"] { model.link(.web(url), to: story.id) }
        await ui.settle(0.3)
        func endAbove(_ cell: TaskCell) -> Bool {
            let secondLine = cell.gap + TaskCell.secondLineTop
            return [cell.prs, cell.links].allSatisfy { $0.frame.maxY <= secondLine + 0.5 }
                && [cell.progress, cell.project, cell.labels].allSatisfy { $0.isHidden || $0.frame.maxX <= cell.age.frame.minX }
        }
        await check("with its links, a header's PRs and links are on its first line, its project and tags on its second still, before its time",
                    cell(story.id).map { !$0.prs.isHidden && !$0.project.isHidden && !$0.labels.isHidden && endAbove($0) } == true,
                    cell(story.id).map { "prs \($0.prs.frame.integral) links \($0.links.frame.integral) project \($0.project.isHidden ? "hidden" : "\($0.project.frame.integral)") tags \($0.labels.isHidden ? "hidden" : "shown")" } ?? "no row")
        coordinator.select([card.id], keyboard: false)
        await check("selected, the subtask's project shows again beside its cut title", cell(card.id).map { !$0.project.isHidden } == true)
        outline.deselectAll(nil)
        await check("and hides again once it isn't", cell(card.id).map { $0.project.isHidden && $0.labels.isHidden } == true)
        _ = model.deleteTasks([card.id, story.id])
        await ui.settle(0.3)
    }
}
