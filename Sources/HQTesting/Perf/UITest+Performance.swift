import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    static func performance(_ model: AppModel, _ ui: Driver) async {
        // A baseline: the small page scrolled the same way, before the large seed.
        var baseline: Stall.Result?
        if let outline = ui.outline, let scroll = outline.enclosingScrollView {
            let end = max((scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height, 0)
            let steps = Array(stride(from: 0, through: end, by: 160))
            baseline = await Stall.measure((steps + steps.reversed()).map { y in {
                scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
                scroll.reflectScrolledClipView(scroll.contentView)
            } }, gap: 0.03)
            scroll.contentView.scroll(to: .zero)
        }
        let repairs = OutlineCoordinator.repairs
        seedLarge(model)
        model.settings.showBacklog = false
        await ui.settle(3)
        guard let outline = ui.outline, let scroll = outline.enclosingScrollView else {
            return fail("the outline with the large seed")
        }
        func scrollPage(to y: CGFloat) {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        var bottom: CGFloat { max((scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height, 0) }
        func visibleRowsDrawn() -> Bool {
            // Drawn: at full opacity.
            let rows = outline.rows(in: outline.visibleRect)
            return rows.length > 0 && (rows.location..<rows.location + rows.length).allSatisfy { row in
                abs((outline.rowView(atRow: row, makeIfNecessary: false)?.alphaValue ?? 0) - 1) < 0.01
            }
        }

        // The backlog and done tasks shown below the fold, then scrolled to.
        scrollPage(to: bottom)
        await ui.settle(0.3)
        model.settings.showBacklog = true
        model.settings.showDone = true
        await ui.settle(0.1)
        scrollPage(to: bottom)
        await ui.settle(1.2)
        await check("backlog and done tasks shown below the fold draw their rows when scrolled to", visibleRowsDrawn(), "\(outline.visibleRect)")
        scrollPage(to: 6000)
        await ui.settle(0.5)
        var built = 0
        outline.enumerateAvailableRowViews { _, _ in built += 1 }
        await check("the outline builds only the rows in view", built > 0 && built < 120, "\(built) row views for \(outline.numberOfRows) rows")
        scrollPage(to: 0)
        await ui.settle(0.5)

        // A session's tool calls change no row: none is laid out again nor makes its story bar again (T-891).
        if var item = model.gridSessions.first, let page = scroll.documentView {
            // The outline's first rows in view, its stories' bars among them.
            scrollPage(to: outline.convert(outline.bounds, to: page).minY)
            await ui.settle(0.5)
            let hosts = PerfCount.counts["row host"] ?? 0, layouts = PerfCount.counts["row layout"] ?? 0, dresses = PerfCount.counts["row dress"] ?? 0
            let roots = PerfCount.counts["hosted root"] ?? 0
            for round in 0..<20 {
                item.tool = "Bash"
                item.toolInput = "ui check \(round)"
                model.put(item)
                // As SwiftUI's update does: a background copy's window, covered, may get none.
                outline.coordinator?.refresh()
                try? await Task.sleep(for: .milliseconds(30))
            }
            await ui.settle(0.3)
            let made = (PerfCount.counts["row host"] ?? 0) - hosts, laid = (PerfCount.counts["row layout"] ?? 0) - layouts
            let dressed = (PerfCount.counts["row dress"] ?? 0) - dresses
            await check("20 tool calls dress the rows in view but lay out none again and make no story bar again", dressed > 0 && made == 0 && laid == 0,
                        "\(made) made, \(laid) laid out, \(dressed) dressed")
            // Each root set again would invalidate the window's constraints, mid-layout when SwiftUI updates the outline (T-971).
            let rooted = (PerfCount.counts["hosted root"] ?? 0) - roots
            await check("20 tool calls set no hosted view's root again: the header row's nor a glow's", rooted == 0, "\(rooted) roots set")
        }

        // A working session's tool calls as they come, SwiftUI's updates alone: they redraw no page, toolbar or row (T-891).
        let sessions = model.gridSessions
        if let id = (sessions.first { $0.isRunning && !$0.status.needsYou } ?? sessions.first { $0.isRunning } ?? sessions.first)?.id {
            let before = PerfCount.counts
            let calls = await Stall.measure((1...30).map { n in {
                guard var item = model.session(id) else { return }
                item.tool = "Bash"
                item.toolInput = "ui page \(n)"
                model.put(item)
            } }, gap: 0.1)
            func added(_ name: String) -> Int { (PerfCount.counts[name] ?? 0) - (before[name] ?? 0) }
            let redrawn = ["page body", "toolbar body", "PR row body", "item row body", "row layout"].filter { added($0) > 0 }
            print("  perf: 30 tool calls \(calls)")
            // Under 20, SwiftUI updated no card: the redraws judged nothing.
            await check("30 tool calls update the session's card 20 times or more", added("grid apply") >= 20, "\(added("grid apply")) updates")
            // The outline follows what it read: a row in view that shows the session, else nothing of it.
            let rows = outline.rows(in: outline.visibleRect)
            let shown = (rows.location..<rows.location + rows.length).contains { row in
                outline.coordinator?.snapshot.row(at: row)?.task.map { model.sessions(on: $0, includeEnded: true).contains { $0.id == id } } == true
            }
            await check("30 tool calls refresh the outline when a row in view shows the session, never else",
                        shown ? added("outline refresh") >= 20 : added("outline refresh") == 0,
                        "\(added("outline refresh")) refreshes, \(shown ? "a row in view shows it" : "no row in view shows it")")
            await check("30 tool calls redraw no page, toolbar, PR row, file row nor row layout", redrawn.isEmpty,
                        redrawn.map { "\($0) \(added($0))" }.joined(separator: ", "))
            // About 110M on release (2026-12-04): the budget fails when the work doubles.
            await check("a tool call with 500 tasks runs under 220 million instructions at the median, and 100 ms of the clock",
                        calls.workMedian < Stall.work(220) && calls.median < Stall.budget(100), "\(calls)")
        }

        // SwiftUI's updates past a few in one turn, a layout feeding itself: the outline refreshes once more in the next
        // turn, logged, never in a loop AppKit ends by throwing (T-971).
        if let coordinator = outline.coordinator {
            let limit = OutlineCoordinator.updatesPerTurn
            AppLog.expected.append("outline: \(limit) updates in one turn, the next one waits")
            let before = PerfCount.counts["outline refresh"] ?? 0
            for _ in 0..<(limit * 3) { coordinator.update() }
            let inTurn = (PerfCount.counts["outline refresh"] ?? 0) - before
            await ui.settle(0.2)
            let after = (PerfCount.counts["outline refresh"] ?? 0) - before - inTurn
            await check("\(limit * 3) updates in one turn refresh the outline \(limit) times then once in the next turn", inTurn == limit && after >= 1,
                        "\(inTurn) in the turn, \(after) after")
        }

        // Every description shown, scrolled, hidden, back to the top: no row keeps a description it no longer shows.
        let described = model.tasks.filter { !$0.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map(\.id)
        let descriptions = await Stall.measure([{ model.shownDescriptions = Set(described) }], gap: 1)
        // Test copies draw what the user's HQ draws: an anchor records a frame, never a view of its own (T-967).
        if let page = scroll.documentView {
            let own = UITest.ownProbes(in: page)
            await check("no anchor on the page makes an AppKit view of its own, descriptions shown", own.isEmpty, "\(own.count): \(own.prefix(8))")
        }
        scrollPage(to: 3000)
        await ui.settle(0.5)
        model.shownDescriptions = []
        await ui.settle(0.8)
        // The outline's first rows, out of view while the descriptions went.
        scrollPage(to: outline.convert(NSPoint.zero, to: scroll.documentView).y)
        await ui.settle(0.5)
        var stale = 0, cards = 0
        outline.enumerateAvailableRowViews { rowView, _ in
            guard let cell = rowView.view(atColumn: 1) as? TaskCell else { return }
            cards += 1
            if cell.descriptionHost != nil { stale += 1 }
        }
        await check("rows out of view drop the descriptions that were hidden", cards > 0 && stale == 0, "\(stale) of \(cards) cards")
        // The measures below run with the outline's first rows in view, as the user sees them.

        let search = await Stall.measure(["r", "re", "reg", "regi", "reg", "re", "r", ""].map { text in { model.search = text } })
        let folded = tops(model).filter { !model.taskTree.children(of: $0).isEmpty }.prefix(8)
        let fold = await Stall.measure(folded.map { id in { model.setFold(id, .hidden) } } + folded.map { id in { model.setFold(id, .all) } })
        let move = await Stall.measure(tops(model).prefix(8).map { id in {
            if let index = model.tasks.firstIndex(where: { $0.id == id }) { model.tasks[index].order += 2.5 }
        } })
        print("  perf: scrolling")
        // A fast trackpad scroll through the outline: 48 pt a frame, down 4000 pt and back.
        let start = outline.convert(NSPoint.zero, to: scroll.documentView).y
        let down = Array(stride(from: start, through: min(start + 4000, bottom), by: 48))
        scrollPage(to: start)
        await ui.settle(0.5)
        let scrolls = await Stall.measure((down + down.reversed()).map { y in { scrollPage(to: y) } }, gap: 0.016)
        scrollPage(to: bottom)
        await check("rows scrolled into view are drawn, to the last one", visibleRowsDrawn()
              && outline.rowView(atRow: outline.numberOfRows - 1, makeIfNecessary: false) != nil, "\(outline.visibleRect)")
        // The lists' cards are layers under the rows, the GPU's to draw: a scroll redraws nothing for them (T-337).
        func bodies() -> [CALayer] { (outline.cardsView.layer?.sublayers ?? []).filter { !($0 is CAShapeLayer) } }
        func shapes() -> Int { outline.cardsView.shapes.count }
        await check("the cards and trays are layers under the rows, a body and a far shadow each", outline.subviews.first === outline.cardsView
              && shapes() > 0 && bodies().count == 2 * shapes() && bodies().allSatisfy { $0.shadowPath != nil },
              "\(bodies().count) layers for \(shapes()) cards and trays, first subview \(outline.subviews.first.map { String(describing: type(of: $0)) } ?? "none")")
        scrollPage(to: 0)

        print("  perf: baseline scroll of the small page \(baseline?.description ?? "-")")
        print("  perf: show every description \(descriptions); search \(search); fold \(fold); move \(move); scroll \(scrolls); \(built) row views")
        // Judged in the main thread's instructions, which the gate's other runs don't stretch; the clock only bounds them (T-993).
        await check("showing every description of 500 tasks runs under 900 million instructions, and 400 ms of the clock",
                    descriptions.workWorst < Stall.work(900) && descriptions.worst < Stall.budget(400), "\(descriptions)")
        // In view, about 720M at the median and 1,780M at worst; fold 410M, move 145M and 305M (2026-12-04): each fails when the work doubles.
        await check("a search keystroke with 500 tasks, its rows in view, runs under 1,440 million instructions at the median, none over 3,560, nor 400 ms of the clock",
                    search.workMedian < Stall.work(1_440) && search.workWorst < Stall.work(3_560) && search.worst < Stall.budget(400), "\(search)")
        await check("folding a task with 500 tasks, its rows in view, runs under 830 million instructions, and 150 ms of the clock",
                    fold.workWorst < Stall.work(830) && fold.worst < Stall.budget(150), "\(fold)")
        await check("a move with 500 tasks, its rows in view, runs under 290 million instructions at the median, none over 610, nor 250 ms of the clock",
                    move.workMedian < Stall.work(290) && move.workWorst < Stall.work(610) && move.worst < Stall.budget(250), "\(move)")
        // A scroll judges its steps together: a step slowed beside the gate lands its frame in the next one, the sum unchanged.
        await check("a scroll step with 500 tasks runs under 120 million instructions at the median and on average, none over 500 ms of the clock",
                    scrolls.workMedian < Stall.work(120) && scrolls.workMean < Stall.work(120) && scrolls.worst < Stall.budget(500), "\(scrolls)")
        await typingKeepsRows(model, ui, since: repairs)
        await bigTable(model, ui)
    }

    /// Typing anywhere on the page never leaves the outline shorter than its rows: the rows below stay.
    static func typingKeepsRows(_ model: AppModel, _ ui: Driver, since repairs: Int) async {
        // On the large seed, where the page once gave the outline half its rows' height after a search.
        guard let outline = ui.outline, let coordinator = outline.coordinator,
              let container = outline.superview as? OutlineContainer else { return fail("the outline is on the page") }
        var short: [String] = []
        func holds() -> Bool {
            let last = outline.numberOfRows - 1
            let bottom = last >= 0 ? outline.rect(ofRow: last).maxY + coordinator.plan.trailing : 0
            return container.frame.height + 0.5 >= container.contentHeight && container.frame.height + 0.5 >= bottom && outline.frame.height + 0.5 >= bottom
        }
        // The page takes the rows' new height on its next layout, which a settle at its limit can come before: judged once it did.
        func fits(_ step: String) async {
            await ui.until(2) { holds() }
            if !holds() { short.append("\(step): frame \(Int(container.frame.height)) outline \(Int(outline.frame.height)) rows \(Int(container.contentHeight)), 2 s on") }
        }
        model.settings.showBacklog = true
        await ui.settle(0.6)
        await fits("open")
        guard let parent = model.addTask(status: .todo, title: "Typing parent"), let child = model.addSubtask(to: parent.id, title: "First child") else {
            return fail("tasks to type in")
        }
        await endUndoGroup(model)
        await ui.settle(0.6)
        await fits("added")
        // A new subtask's title, as the user types one.
        coordinator.select([child.id])
        ui.window.makeFirstResponder(outline)
        await ui.key("n", code: 45)
        await ui.settle(0.5)
        for (index, letter) in "Everything below stays".enumerated() {
            await ui.key(String(letter))
            if index % 4 == 0 { await ui.settle(0.15) }
            await fits("title \(index)")
        }
        await ui.key(.return)
        await ui.settle(0.6)
        await fits("title saved")
        await ui.key(.escape)
        await ui.settle(0.4)
        // A description, line after line.
        await ui.editTitle(child.id)
        await ui.key(.return, .shift)
        await ui.settle(0.8)
        for line in 0..<6 {
            await ui.type("Line \(line) of the description")
            await ui.key(.return)
            await ui.settle(0.2)
            await fits("description \(line)")
        }
        await ui.key(.escape)
        await ui.settle(0.6)
        await fits("description saved")
        // The lists' searches and the toolbar's.
        for (index, text) in ["T", "Ty", "Typ", "Typi", "Typ", "", "zz", ""].enumerated() {
            model.taskSearch = text
            await ui.settle(0.15)
            await fits("list search \(index)")
        }
        for (index, text) in ["c", "cd", "cdn", "cd", "", "x", ""].enumerated() {
            model.search = text
            await ui.settle(0.15)
            await fits("search \(index)")
        }
        await ui.settle(0.6)
        await fits("end")
        await check("typing never leaves the outline shorter than its rows", short.isEmpty, short.prefix(6).joined(separator: "; "))
        await check("the outline's rows always matched its snapshot", OutlineCoordinator.repairs == repairs, "\(OutlineCoordinator.repairs - repairs) repairs")
        model.deleteTasks([parent.id])
        model.settings.showBacklog = false
        await endUndoGroup(model)
        await ui.settle(0.4)
    }
}
