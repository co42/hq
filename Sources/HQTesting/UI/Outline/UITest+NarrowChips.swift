import AppKit
import HQKit
@testable import HQCore

/// On a 756 pt window, a top-level card's or a story's title keeps its whole width before its project and tags do: the tags
/// hide first, then the project, and the title's tooltip names them; selected, the chips show again (T-968).
extension UITest {
    static func narrowChips(_ model: AppModel, _ ui: Driver, _ outline: TaskOutlineView, _ coordinator: OutlineCoordinator) async {
        let long = "Retry budget for blob uploads that time out on slow mirrors, with a jitter per part and a cap per push"
        guard let card = model.addTask(status: .todo, title: long),
              let story = model.addTask(status: .todo, title: "Prefetch window for the CDN workers moved to the machines of the new region"),
              model.addSubtask(to: story.id, title: "Measure the window") != nil else { return fail("a card and a story with chips") }
        for id in [card.id, story.id] {
            model.setProject(id, "Registry")
            model.setTags(id, ["perf", "infra"])
        }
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
        /// What breaks the order on a card: a chip beside a cut title, a tag without its project, a hidden chip its tooltip leaves out.
        func faults(_ id: Int) -> [String] {
            guard let cell = cell(id) else { return ["T-\(id): no row"] }
            let font = cell.title.font ?? KitType.title.nsFont
            let natural = ceil((cell.title.stringValue as NSString).size(withAttributes: [.font: font]).width) + Space.sm
            let chips = !cell.project.isHidden || !cell.labels.isHidden
            var found: [String] = []
            if chips, cell.title.frame.width + 0.5 < natural {
                found.append("T-\(id): title \(Int(cell.title.frame.width)) of \(Int(natural)) pt beside its chips")
            }
            if cell.project.isHidden, !cell.labels.isHidden { found.append("T-\(id): tags show without the project") }
            if cell.project.isHidden, cell.title.toolTip?.contains("Registry") != true {
                found.append("T-\(id): its tooltip leaves out the project (\(cell.title.toolTip ?? "none"))")
            }
            return found
        }
        let ids = [card.id, story.id]
        await check("at 756 pt a card's and a story's title keep their width: tags hide, then the project, named in the title's tooltip",
                    ids.allSatisfy { cell($0) != nil } && cell(card.id)?.labels.isHidden == true && ids.flatMap(faults).isEmpty, ids.flatMap(faults).joined(separator: "; "))
        coordinator.select([card.id], keyboard: false)
        let took = "took \(Array(outline.selectedRowIndexes)) in section \(model.selectedSection.map(\.rawValue) ?? "none")"
        func shown(_ id: Int) -> String {
            let row = coordinator.row(of: id)
            let visible = outline.rows(in: outline.visibleRect)
            let cell = cell(id)
            let rowView = cell?.superview as? NSTableRowView
            return "row \(row), visible \(visible.location)..<\(visible.location + visible.length), selected \(Array(outline.selectedRowIndexes)), "
                + "in a row view \(rowView != nil), it selected \(rowView?.isSelected ?? false), title \(cell.map { "\($0.title.frame)" } ?? "none"); "
                + "\(took), now in \(model.selectedSection.map(\.rawValue) ?? "none"), parked \(model.parkedTasks.ids), the page's outline \(ui.outline === outline ? "the same" : "another")"
        }
        await check("selected, its project shows again beside its cut title", cell(card.id).map { !$0.project.isHidden } == true, shown(card.id))
        outline.deselectAll(nil)
        await check("and hides again once it isn't", cell(card.id).map { $0.project.isHidden && $0.labels.isHidden } == true)
        _ = model.deleteTasks([story.id, card.id])
        await ui.settle(0.3)
    }
}
