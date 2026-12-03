import AppKit
import SwiftUI
import HQKit

extension UITest {
    // MARK: Performance

    /// 500 tasks and 30 sessions: the outline builds only what's in view, rows stay true to the
    /// model when scrolled to, and no update or scroll holds the main thread for long.
    /// Working faces sway and cards breathe on the render server: HQ's main thread rests meanwhile.
    static func idle(_ model: AppModel, _ ui: Driver) async {
        model.selectSection(nil)
        await ui.settle(1)
        let wide = model.windowSize.width >= Metric.sectionBarWindow
        await check("the section bar is in the toolbar when the window has room for it, and gone when it hasn't",
              (ui.anchorFrame("section-bar") != nil) == wide && ui.anchorFrame("section-bar").map { $0.midY > ui.window.contentLayoutRect.maxY } ?? true, "\(Int(model.windowSize.width)) pt")
        func faces() -> [FaceLayer] { ui.findAll(FaceView.self).map(\.face) + ui.findAll(FaceStackView.self).flatMap(\.faceLayers) }
        func working() -> [FaceLayer] { faces().filter(\.isWorking) }
        await check("working faces are on the page", !working().isEmpty, "\(faces().count) faces")
        await check("each working face sways on the render server", working().allSatisfy(\.sways), "\(working().filter { !$0.sways }.count) of \(working().count) still")
        func breathing() -> [BreathingView] { ui.findAll(BreathingView.self) }
        await check("a card that needs the user breathes on the render server", !breathing().isEmpty && breathing().allSatisfy(\.breathes),
              "\(breathing().count) breathing, \(breathing().filter { !$0.breathes }.count) without their animation")
        // A zoom step draws every glow again at its size, the toolbar's waiting face's too; a root shown again with the same
        // key at another zoom is drawn again, whatever remakes the view around it (T-971).
        func glows() -> [BreathingView] {
            func search(_ view: NSView) -> [BreathingView] { ((view as? BreathingView).map { [$0] } ?? []) + view.subviews.flatMap(search) }
            return ui.window.contentView?.superview.map(search) ?? []
        }
        let inToolbar = { glows().contains { glow in ui.window.contentView.map { !glow.isDescendant(of: $0) } ?? false } }
        model.zoom = 1.15
        await check("after a zoom step every glow, the waiting face's among them, is drawn at the new zoom",
                    inToolbar() && glows().allSatisfy { $0.drawnZoom == 1.15 }, "\(glows().map { $0.drawnZoom ?? 0 }), toolbar \(inToolbar())")
        let glow = BreathingView()
        let roots = PerfCount.counts["hosted root"] ?? 0
        Zoom.factor = 1
        glow.show("same") { AnyView(Color.clear) }
        glow.show("same") { AnyView(Color.clear) }
        Zoom.factor = 1.15
        glow.show("same") { AnyView(Color.clear) }
        let drawn = (PerfCount.counts["hosted root"] ?? 0) - roots
        await check("a glow shown again with the same key is drawn again only at another zoom", drawn == 2, "\(drawn) drawn")
        model.zoom = 1
        await ui.settle(0.5)
        // Running checks' rings and Refresh while it asks turn on the render server, and hold still in a test copy (T-870).
        func rings() -> [SpinningIconView] { ui.findAll(SpinningIconView.self) }
        await check("a running checks ring holds still in a test copy", !rings().isEmpty && !rings().contains(where: \.spins), "\(rings().count) rings")
        let wasStill = Motion.still
        Motion.still = false
        model.githubPolling = true
        await check("Refresh turns on the render server while HQ asks GitHub", rings().contains(where: \.spins), "\(rings().count) rings")
        // T-978: a working session's capsule turns its ring too, as running checks do.
        let shown = model.gridSessions.first { $0.isRunning && $0.status.state != .working }
        if var working = shown {
            let before = rings().filter(\.spins).count
            working.status = SessionStatus(state: .working, since: .now)
            model.put(working)
            await check("a working session's capsule turns its ring as running checks do", rings().filter(\.spins).count > before,
                        "\(before) turning before, \(rings().filter(\.spins).count) after")
            if let shown { model.put(shown) }
        } else {
            await check("the seed has a running session on the grid", false)
        }
        let before = ThreadWork.instructions()
        await ui.wait(2)
        let rested = Double(ThreadWork.instructions() &- before) / 1_000_000
        model.githubPolling = false
        Motion.still = wasStill
        print(String(format: "  perf: at rest %.1fM instructions in 2 s", rested))
        await check("the main thread rests while faces sway, cards breathe and rings turn: under 150 million instructions in 2 s (T-993)",
                    ThreadWork.counted && rested < Stall.work(150), String(format: "%.0fM instructions in 2 s", rested))
    }
}
