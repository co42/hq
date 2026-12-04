import AppKit
import SwiftUI
import HQKit
@testable import HQCore

extension UITest {
    static func performance(_ model: AppModel, _ ui: Driver) async {
        // A baseline: the small page scrolled the same way, before the large seed.
        var baseline: Stall.Result?
        if let outline = ui.find(TaskOutlineView.self), let scroll = outline.enclosingScrollView {
            let end = max((scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height, 0)
            let steps = Array(stride(from: 0, through: end, by: 160))
            baseline = await Stall.measure((steps + steps.reversed()).map { y in {
                scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
                scroll.reflectScrolledClipView(scroll.contentView)
            } }, gap: 0.03)
            scroll.contentView.scroll(to: .zero)
        }
        seedLarge(model)
        model.showBacklog = false
        await ui.settle(3)
        guard let outline = ui.find(TaskOutlineView.self), let scroll = outline.enclosingScrollView else {
            return fail("the outline with the large seed")
        }
        func scrollPage(to y: CGFloat) {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        var bottom: CGFloat { max((scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height, 0) }
        func visibleRowsDrawn() -> Bool {
            // Drawn: at full opacity, or faded with its card when the selection doesn't light it.
            let rows = outline.rows(in: outline.visibleRect)
            return rows.length > 0 && (rows.location..<rows.location + rows.length).allSatisfy { row in
                let task = (outline.item(atRow: row) as? OutlineNode)?.task
                let expected: CGFloat = task.map { outline.lit?.contains($0) == false } == true ? Motion.dimmedOpacity : 1
                return abs((outline.rowView(atRow: row, makeIfNecessary: false)?.alphaValue ?? 0) - expected) < 0.01
            }
        }

        // The backlog and done tasks shown below the fold, then scrolled to.
        scrollPage(to: bottom)
        await ui.settle(0.3)
        model.showBacklog = true
        model.showDone = true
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
        scrollPage(to: 0)
        await ui.settle(0.5)
        var stale = 0
        outline.enumerateAvailableRowViews { rowView, _ in
            if let cell = rowView.view(atColumn: 1) as? TaskCell, cell.descriptionHost != nil { stale += 1 }
        }
        await check("rows out of view drop the descriptions that were hidden", stale == 0, "\(stale) rows")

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
        await ui.settle(0.5)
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
        await check("a search keystroke with 500 tasks runs under 1,000 million instructions at the median, none over 2,100, nor 400 ms of the clock",
                    search.workMedian < Stall.work(1_000) && search.workWorst < Stall.work(2_100) && search.worst < Stall.budget(400), "\(search)")
        await check("folding a task with 500 tasks runs under 340 million instructions, and 150 ms of the clock",
                    fold.workWorst < Stall.work(340) && fold.worst < Stall.budget(150), "\(fold)")
        await check("a move with 500 tasks runs under 170 million instructions at the median, none over 360, nor 250 ms of the clock",
                    move.workMedian < Stall.work(170) && move.workWorst < Stall.work(360) && move.worst < Stall.budget(250), "\(move)")
        // A scroll judges its steps together: a step slowed beside the gate lands its frame in the next one, the sum unchanged.
        await check("a scroll step with 500 tasks runs under 120 million instructions at the median and on average, none over 500 ms of the clock",
                    scrolls.workMedian < Stall.work(120) && scrolls.workMean < Stall.work(120) && scrolls.worst < Stall.budget(500), "\(scrolls)")
        await bigTable(model, ui)
    }
}
