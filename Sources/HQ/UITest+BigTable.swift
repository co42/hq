import AppKit
import SwiftUI
import HQKit

extension UITest {
    /// A note with a 1,100-row table, as a session's report: it opens at once and scrolls within a frame (T-460).
    static func bigTable(_ model: AppModel, _ ui: Driver) async {
        let header = "| # | Namespace | Kind | Plan | Endpoints | Calls | Status | Last call |\n|--:|:--|:--|:--|--:|--:|:--|:--|\n"
        let rows = (1...1100).map { "| \($0) | `namespace-\($0)` | org | free | \($0 % 7 + 1) | \(1_000_000 / $0) | **succeed** | 2026-11-12 13:\($0 % 60) |" }
        guard let file = model.addFile(title: "Big table", body: "# Big table\n\nEvery caller, sorted by calls.\n\n" + header + rows.joined(separator: "\n") + "\n") else {
            return await check("the note with a big table", false)
        }
        await model.loadFileBody(file.id)
        var scroll: NSScrollView?
        let open = await Stall.measure([{ model.open(.file(file.id)) }], gap: 1.5)
        await ui.until(3) {
            scroll = PerfOpen.sheetScroll(model)
            return (scroll?.documentView?.frame.height ?? 0) > 20_000
        }
        guard let scroll else { return await check("the note with a big table shows", false) }
        let end = min(max((scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height, 0), 4000)
        let steps = Array(stride(from: 0, through: end, by: 40))
        let glide = await Stall.measure((steps + steps.reversed()).map { y in {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
            scroll.reflectScrolledClipView(scroll.contentView)
        } }, gap: 0.017)
        print("  perf: big table open \(open); scroll \(glide)")
        // Judged in the main thread's instructions, which the gate's other runs don't stretch; the clock only bounds them (T-989, T-993).
        await check("a note with a 1,100-row table opens in under 5,200 million instructions, and 700 ms of the clock",
                    open.workWorst < Stall.work(5_200) && open.worst < Stall.budget(700), "\(open)")
        await check("and a 40 pt scroll step runs under 52 million instructions at the median and on average, none over 500 ms of the clock",
                    glide.workMedian < Stall.work(52) && glide.workMean < Stall.work(52) && glide.worst < Stall.budget(500), "\(glide)")
        model.closeModal()
        await ui.settle(0.3)
    }
}
