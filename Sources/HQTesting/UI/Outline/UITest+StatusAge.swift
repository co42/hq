import AppKit
import HQKit
@testable import HQCore

/// Every card shows its time in its status, quiet, at its first line's end: minutes and hours on its first day, then days and
/// weeks; its tooltip says since when and when it was made; HQ's clock refreshes a row only when its text changes.
extension UITest {
    static func statusAge(_ model: AppModel, _ ui: Driver) async {
        guard let story = model.addTask(status: .doing, title: "Doing a while"),
              let sub = model.addSubtask(to: story.id, title: "A doing subtask"),
              let line = model.addTask(status: .doing, title: "A one-line card doing a while"),
              let fresh = model.addTask(status: .doing, title: "Doing since this morning"),
              let waiting = model.addTask(status: .todo, title: "Todo for weeks"),
              let old = model.addTask(status: .todo, title: "Todo since it was made") else {
            return fail("tasks for the status ages")
        }
        // One time for the seeds, the rows and the checks, on a whole minute as the notes keep it; HQ's own clock held.
        TestRun.clockHeld = true
        defer { TestRun.clockHeld = false }
        let now = NoteDate.kept(.now)
        let calendar = Calendar.current
        func back(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: now) ?? now }
        let threeDays = back(3)
        // 59 minutes: “59m”, then “1h” a minute later.
        let hourAgo = now.addingTimeInterval(-3540)
        model.setStatus(sub.id, .doing)
        for id in [story.id, sub.id, line.id] { model.changeTask(id, "Seed") { $0.doing = threeDays } }
        model.changeTask(fresh.id, "Seed") { $0.doing = hourAgo }
        model.changeTask(waiting.id, "Seed") { $0.todo = back(40) }
        let made = back(75)
        model.changeTask(old.id, "Seed") { $0.created = made; $0.todo = made }
        for url in ["https://example.com/a-first-page", "https://example.com/a-second-page"] { model.link(.web(url), to: line.id) }
        await endUndoGroup(model)
        // What a rescan or a relaunch would read: each note from disk tells the same age as HQ's copy.
        await readBack(model, [story.id, sub.id, line.id, fresh.id, waiting.id, old.id], at: now)
        // From a day back, so the age clock lands on `now` whatever it last read.
        model.tick(now.addingTimeInterval(-86_400))
        model.tick(now)
        func age(_ id: Int) -> TimePill? { cell(ui, id)?.age }
        func shown(_ id: Int) -> String? { age(id).flatMap { $0.isHidden || $0.window == nil ? nil : $0.text } }
        func tip(_ id: Int) -> String { age(id)?.toolTip ?? "no tooltip" }
        let since = "Doing for 3 days, since " + RowDate.day(threeDays, now: now) + " at "
        for (id, name) in [(story.id, "a story's header"), (line.id, "a one-line card"), (sub.id, "a subtask")] {
            await check("\(name) doing 3 days shows “3d”, its tooltip “Doing for 3 days, since” and when it was made",
                        shown(id) == "3d" && tip(id).hasPrefix(since) && tip(id).hasSuffix("\nCreated today, " + RowDate.day(now, now: now)),
                        "\(shown(id) ?? "hidden") / \(tip(id))")
            await check("\(name): on its pill, as wide as every time, left of the chevron, right of the rest, centered on its header or its line", cell(ui, id).map { cell in
                let end = cell.bounds.width - Metric.cardEndControl - Space.sm
                let rest = [cell.title, cell.labels, cell.project, cell.prs, cell.links, cell.blockers, cell.blockedCount, cell.progress].filter { !$0.isHidden }
                let mid = cell.gap + (cell.stack.size == .root ? Metric.rootHeader / 2 : TaskCell.lineTop(.line) + Metric.cardLine / 2)
                return abs(cell.age.frame.width - TimePill.width) < 0.5 && cell.age.frame.maxX <= end + 0.5 && rest.allSatisfy { $0.frame.maxX <= cell.age.frame.minX }
                    && abs(cell.age.frame.midY - mid) <= 1
            } ?? false, cell(ui, id).map { "\($0.age.frame.integral) in \($0.bounds.integral), title \($0.title.frame.integral), links \($0.links.frame.integral)" } ?? "no card")
        }
        // Hidden at rest; under the pointer it shows in its column, with the card's links (2026-12-07, Co).
        ui.outline?.deselectAll(nil)
        if let card = cell(ui, line.id), let row = ui.rowView(line.id) {
            func opacity() -> Float { card.age.superview === card.zone ? card.zone.layer?.opacity ?? -1 : -1 }
            await ui.settle(0.2)
            let rest = opacity()
            enter(row, true, ui)
            await ui.settle(0.2)
            let hovered = opacity()
            enter(row, false, ui)
            await ui.settle(0.2)
            await check("its time is hidden at rest, shows under the pointer, and hides again", rest == 0 && hovered == 1 && opacity() == 0,
                        "at rest \(rest), hovered \(hovered), after \(opacity())")
        } else {
            fail("a one-line card's row on the page")
        }
        await check("on its first day, minutes: “59m”, “Doing for 59 minutes, since today at …”", shown(fresh.id) == "59m"
                    && tip(fresh.id).hasPrefix("Doing for 59 minutes, since today at "), "\(shown(fresh.id) ?? "hidden") / \(tip(fresh.id))")
        await check("todo for 40 days reads “5w”, its tooltip “Todo for 5 weeks, since”", shown(waiting.id) == "5w"
                    && tip(waiting.id).hasPrefix("Todo for 5 weeks, since " + RowDate.day(back(40), now: now)),
                    "\(shown(waiting.id) ?? "hidden") / \(tip(waiting.id))")
        await check("in its status since it was made: “2mo”, its tooltip says so in one line", shown(old.id) == "2mo"
                    && tip(old.id).hasPrefix("Todo for 2 months, since it was created, " + RowDate.day(made, now: now)) && !tip(old.id).contains("\n"),
                    "\(shown(old.id) ?? "hidden") / \(tip(old.id))")

        // The task window says it in words.
        model.open(.task(waiting.id))
        await ui.until(3) { ui.anchorFrame("modal-title") != nil }
        await check("its window shows since when it's in its status", ui.anchorFrame("modal-since") != nil)
        await ui.closeModal()

        // Its own column: as the line narrows, the links hide and it stays.
        if let card = cell(ui, line.id) {
            let full = card.frame.size
            var kept = true, linksHid = false
            var width = full.width
            while width > 200 {
                card.setFrameSize(NSSize(width: width, height: full.height))
                card.layoutSubtreeIfNeeded()
                if card.age.isHidden { kept = false }
                if card.links.isHidden { linksHid = true }
                width -= 10
            }
            card.setFrameSize(full)
            card.layoutSubtreeIfNeeded()
            await check("on a short line it keeps its column while the links hide", kept && linksHid, "kept \(kept), links hid \(linksHid)")
        }

        // A tick before any task's text changes dresses no row; the one at the change shows it.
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
        let next = model.nextAgeChange()
        model.tick(model.ageNow.addingTimeInterval(min(30, next.timeIntervalSince(model.ageNow) / 2)))
        let after = await dressedWhenQuiet()
        await check("a clock tick that changes no task's text dresses no row", after == dresses, "\(after - dresses) dressed")
        model.removeNotice(reminder.id)
        model.tick(hourAgo.addingTimeInterval(3600))
        await check("at its change the clock moves: “59m” turns “1h”, “3d” stays", shown(fresh.id) == "1h" && shown(line.id) == "3d",
                    "\(shown(fresh.id) ?? "hidden") / \(shown(line.id) ?? "hidden")")
        model.tick(now)

        model.setStatus(line.id, .todo)
        await check("moved to todo, it starts over: “<1m”", shown(line.id) == "<1m" && model.task(line.id)?.doing == nil, shown(line.id) ?? "")
        model.deleteTasks([story.id, line.id, fresh.id, waiting.id, old.id])
        await endUndoGroup(model)
    }

    /// Each task's note, read from disk, gives the same age and words as HQ's copy at `now`.
    private static func readBack(_ model: AppModel, _ ids: [Int], at now: Date) async {
        model.flushNoteWrites()
        let off = ids.compactMap { id -> String? in
            let task = model.task(id), read = task?.path.flatMap { Vault.task(at: URL(fileURLWithPath: $0), modified: .now) }
            let mine = task.flatMap { TaskAge($0, now: now) }, disk = read.flatMap { TaskAge($0, now: now) }
            return mine != nil && mine == disk ? nil : "T-\(id): \(mine?.help ?? "none") / read back \(disk?.help ?? "none")"
        }
        await check("read back from their notes, the tasks tell the same ages", off.isEmpty, off.joined(separator: "; "))
    }

    /// The task's card, scrolled into view.
    private static func cell(_ ui: Driver, _ id: Int) -> TaskCell? {
        guard let outline = ui.outline, ui.row(id) >= 0 else { return nil }
        ui.show(row: ui.row(id), in: outline)
        return ui.taskCell(id)
    }
}
