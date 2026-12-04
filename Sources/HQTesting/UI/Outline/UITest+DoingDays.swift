import AppKit
import HQKit
@testable import HQCore

/// T-934: a doing top-level task's card shows its days in doing, quiet, at its first line's end before its controls;
/// nothing on its first day, on a subtask or once it leaves doing; it hides first on a short line and rolls over at midnight.
extension UITest {
    static func doingDays(_ model: AppModel, _ ui: Driver) async {
        guard let story = model.addTask(status: .doing, title: "Doing a while"),
              let sub = model.addSubtask(to: story.id, title: "A doing subtask"),
              let line = model.addTask(status: .doing, title: "A one-line card doing a while"),
              let fresh = model.addTask(status: .doing, title: "Doing since today") else {
            return fail("tasks for the days in doing")
        }
        let threeDays = Calendar.current.date(byAdding: .day, value: -3, to: .now) ?? .now
        model.setStatus(sub.id, .doing)
        for id in [story.id, sub.id, line.id] { model.changeTask(id, "Seed") { $0.doing = threeDays } }
        for url in ["https://example.com/a-first-page", "https://example.com/a-second-page"] { model.link(.web(url), to: line.id) }
        await endUndoGroup(model)
        await ui.settle(0.5)
        func age(_ id: Int) -> NSTextField? { cell(ui, id)?.age }
        func shown(_ id: Int) -> String? { age(id).flatMap { $0.isHidden || $0.window == nil ? nil : $0.stringValue } }
        let since = "Doing since " + threeDays.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        await ui.until { shown(story.id) == "3d" && shown(line.id) == "3d" }
        for (id, name) in [(story.id, "a story's header"), (line.id, "a one-line card")] {
            await check("\(name) doing 3 days shows “3d”, its tooltip “Doing since” and its day", shown(id) == "3d" && age(id)?.toolTip == since,
                        "\(shown(id) ?? "hidden") / \(age(id)?.toolTip ?? "no tooltip")")
            await check("\(name): in secondary, at its first line's end, left of its controls and right of the rest", cell(ui, id).map { cell in
                let end = cell.bounds.width - 2 * Metric.cardEndControl
                let rest = [cell.title, cell.labels, cell.project, cell.links, cell.blockers, cell.progress].filter { !$0.isHidden && $0.frame.minY < cell.glyph.frame.maxY }
                return cell.age.textColor == Ink.secondaryTextNS && cell.age.frame.maxX <= end && rest.allSatisfy { $0.frame.maxX <= cell.age.frame.minX }
                    && abs(cell.age.frame.midY - cell.glyph.frame.midY) <= 1
            } ?? false, cell(ui, id).map { "\($0.age.frame.integral) in \($0.bounds.integral), title \($0.title.frame.integral), links \($0.links.frame.integral)" } ?? "no card")
        }
        await check("nothing on a subtask, nor on a task's first day", shown(sub.id) == nil && shown(fresh.id) == nil,
                    "\(shown(sub.id) ?? "none") / \(shown(fresh.id) ?? "none")")

        // It hides first: as the line narrows, it goes while the links still show whole.
        if let card = cell(ui, line.id) {
            let full = card.frame.size
            var hidFirst = false, never = true
            AppLog.expected.append("T-\(line.id): its links hide")
            var width = full.width
            while width > 200 {
                card.setFrameSize(NSSize(width: width, height: full.height))
                card.layoutSubtreeIfNeeded()
                let linksWhole = !card.links.isHidden && !card.links.compact
                if !card.age.isHidden, !linksWhole { never = false }
                if card.age.isHidden, linksWhole { hidFirst = true }
                width -= 10
            }
            AppLog.expected.removeAll { $0 == "T-\(line.id): its links hide" }
            card.setFrameSize(full)
            card.layoutSubtreeIfNeeded()
            await check("on a short line it hides before the links shorten or hide", hidFirst && never, "hid first \(hidFirst), never with links cut \(never)")
        }

        // A tick within the day: the count reads the day and a reminder's mark the wall clock, so no row is dressed again (T-1016).
        let reminder = model.remind("Look at it later", at: .now.addingTimeInterval(7200), links: [ModalRoute.task(line.id).selectionKey])
        await ui.until { cell(ui, line.id)?.reminderMark.isHidden == false }
        // The rows dressed once none was for 0.3 s, which a settle can return before.
        func dressedWhenQuiet() async -> Int {
            var dresses = PerfCount.counts["row dress"] ?? 0, quiet = Date.now
            let end = quiet.addingTimeInterval(3)
            while Date.now < end, Date.now.timeIntervalSince(quiet) < 0.3 {
                try? await Task.sleep(for: .milliseconds(20))
                if let now = PerfCount.counts["row dress"], now != dresses { (dresses, quiet) = (now, .now) }
            }
            return dresses
        }
        let dresses = await dressedWhenQuiet()
        model.tick(.now.addingTimeInterval(30))
        let after = await dressedWhenQuiet()
        await check("a clock tick within the day dresses no row", after == dresses, "\(after - dresses) dressed")
        model.removeNotice(reminder.id)

        // Midnight: the count rolls over with HQ's clock.
        model.tick(Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now)
        await ui.until { shown(line.id) == "4d" && shown(fresh.id) == "1d" }
        await check("at midnight it counts one more, and a task started today shows “1d”", shown(line.id) == "4d" && shown(fresh.id) == "1d",
                    "\(shown(line.id) ?? "hidden") / \(shown(fresh.id) ?? "hidden")")
        model.tick(.now)

        model.setStatus(line.id, .todo)
        await ui.settle(0.3)
        await check("once it leaves doing, nothing", shown(line.id) == nil && model.task(line.id)?.doing == nil, shown(line.id) ?? "")
        model.deleteTasks([story.id, line.id, fresh.id])
        await endUndoGroup(model)
    }

    /// The task's card, made if it's scrolled away.
    private static func cell(_ ui: Driver, _ id: Int) -> TaskCell? {
        guard let outline = ui.find(TaskOutlineView.self), let coordinator = outline.coordinator else { return nil }
        let row = outline.row(forItem: coordinator.node(.task(id)))
        guard row >= 0 else { return nil }
        ui.show(row: row, in: outline)
        return outline.view(atColumn: 1, row: row, makeIfNecessary: true) as? TaskCell
    }
}
