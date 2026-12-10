import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension UITest {
    /// Every header hand-over, a point at a time, in both of Sessions' places: from the window's top to half a header above
    /// the line, the window draws the same while the next header pushes the pinned one away, so nothing scrolled past
    /// shows there; the toolbar's glass draws over the same band throughout (T-980).
    static func headerHandOvers(_ model: AppModel, _ ui: Driver) async {
        guard let outline = ui.outline, let scroll = outline.enclosingScrollView, let document = scroll.documentView else {
            return fail("the page scrolls")
        }
        let (order, backlog, done, prs) = (model.settings.sectionOrder, model.settings.showBacklog, model.settings.showDone, model.settings.prFilter)
        // A page long enough that no hand-over reaches its end, where the section bar marks the last section.
        model.settings.showBacklog = true
        model.settings.showDone = true
        model.settings.prFilter = .all
        defer {
            model.settings.sectionOrder = order
            model.settings.showBacklog = backlog
            model.settings.showDone = done
            model.settings.prFilter = prs
            scroll.contentView.scroll(to: NSPoint(x: 0, y: -scroll.contentView.contentInsets.top))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        let line = ui.window.contentLayoutRect.maxY, header = Metric.sectionBar, height = ui.window.frame.height
        // The band's strip a pushed header never reaches, from the window's top (image coordinates, points).
        let strip = CGRect(x: 0, y: 0, width: ui.window.frame.width, height: (height - line - header / 2).rounded(.down))
        func move(by: CGFloat) {
            let origin = scroll.contentView.bounds.origin.y
            scroll.contentView.scroll(to: NSPoint(x: 0, y: document.isFlipped ? origin + by : origin - by))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        let moved = PageSection.allCases.filter { $0 != .sessions }
        for sections in [PageSection.allCases, [moved[0], .sessions] + moved.dropFirst()] {
            model.settings.sectionOrder = sections
            await Driver.holdStill(1, drawn: true)
            // Moved, only Sessions arriving: its leaving, drawn over the next one, is the first order's.
            for (from, to) in zip(sections, sections.dropFirst()) where sections == PageSection.allCases || to == .sessions {
                let name = "\(from.rawValue)'s pinned header handing over to \(to.rawValue)'s shows nothing scrolled past over them"
                // Its top a point before it meets the pinned header, then up a point at a time until it's pinned.
                guard let top = ui.anchorFrame("page-section:\(to.rawValue)")?.maxY else { fail(name, "no section"); continue }
                move(by: line - header - 1 - top)
                await Driver.holdStill(1, drawn: true)
                // Who waits breathes on its own glass in the toolbar: left out.
                let faces = ui.anchorFrame("waiting").map { CGRect(x: $0.minX, y: height - $0.maxY, width: $0.width, height: $0.height).insetBy(dx: -2, dy: -2) }
                guard !UITest.skipHidden(name) else { continue }
                guard let capture = await Snapshot.Strip(ui.window, strip), let base = await capture.pixels(except: faces) else {
                    if !UITest.skipHidden(name) { fail(name, "no capture: \(Snapshot.whyNoCapture(ui.window))") }
                    continue
                }
                var worst = (count: 0, at: 0, pixels: base), missed = 0
                var locked = false
                let steps = Int(header) + 3
                for step in 1...steps {
                    move(by: 1)
                    await Driver.holdStill(0.2, drawn: true)
                    locked = locked || Snapshot.screenHidden
                    guard let pixels = await capture.pixels(except: faces) else { missed += 1; continue }
                    let count = base.differing(pixels)
                    if count > worst.count { worst = (count, step, pixels) }
                }
                if UITest.skipHidden(name, wasHidden: locked) { continue }
                let reached = (ui.anchorFrame("page-section:\(to.rawValue)")?.maxY ?? 0) - line
                let shown = scroll.contentView.bounds
                let end = document.isFlipped ? shown.maxY >= document.frame.height - 2 : shown.minY <= 2
                // Where it changed, and both captures beside the run's store.
                var changed = ""
                if worst.count > 0 {
                    let path = (ProcessInfo.processInfo.environment["APP_STORE"] ?? "/tmp/HQ-ui") + "-handover-\(from.rawValue)-\(to.rawValue)"
                    _ = Snapshot.encode(base.image, to: path + "-before.png")
                    _ = Snapshot.encode(worst.pixels.image, to: path + "-at-\(worst.at).png")
                    changed = " in \(base.box(differingFrom: worst.pixels).integral) of the \(Int(strip.width))×\(Int(strip.height)) strip, captures in \(path)-*.png"
                }
                await check(name, worst.count == 0 && missed == 0 && reached > 0,
                            (end && worst.count > 0 ? "the page reached its end, too short for this check: " : "")
                                + "\(worst.count) pixels changed at \(worst.at) of \(steps) points\(changed), \(missed) not captured, its top \(Int(reached)) pt past the line")
            }
        }
    }
}
