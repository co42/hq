import AppKit
import HQKit
@testable import HQCore

extension UITest {
    /// The Projects filter (T-863): the toolbar's button between New and Reminders; View › Projects ▸ with the same items,
    /// Default last, each with its ⌥ Show Only; a project's item hides its cards, Show All brings them back.
    static func projectsButton(_ model: AppModel, _ ui: Driver) async {
        model.closeModal()
        model.settings.projectFilter = .all
        func xs() -> [CGFloat] { ["new", "projects", "reminders"].map { ui.anchor($0)?.x ?? -1 } + [ui.anchor("waiting")?.x ?? .infinity] }
        await check("the toolbar reads New, Projects, Reminders, then who waits (T-920)",
                    !xs().contains(-1) && xs() == xs().sorted() && Set(xs()).count == 4, "\(xs())")
        func menu() -> NSMenu? {
            let view = NSApp.mainMenu?.items.first { $0.title == "View" }?.submenu
            // As when the user opens it: SwiftUI brings its items up to date then.
            if let view { view.delegate?.menuNeedsUpdate?(view); view.delegate?.menuWillOpen?(view); view.update(); view.delegate?.menuDidClose?(view) }
            let menu = view?.items.first { $0.title == "Projects" }?.submenu
            menu?.delegate?.menuNeedsUpdate?(menu!)
            menu?.update()
            return menu
        }
        // The menus follow the model on SwiftUI's next update.
        await ui.until(2) { menu()?.items.contains { $0.title == "HQ" } ?? false }
        let titles = menu()?.items.filter { !$0.isSeparatorItem && !$0.isAlternate }.map(\.title) ?? []
        await check("View › Projects lists Show All, every project, then Default", titles.first == "Show All" && titles.last == model.settings.defaultProjectName
                    && model.projectRows.allSatisfy { titles.contains($0.name) }, "\(titles) mirror \(MenuState.shared.projectRows.map(\.name)) all \(menu()?.items.map(\.title) ?? [])")
        await check("each project has its ⌥ Show Only", menu()?.items.contains { $0.isAlternate && $0.title == "Show Only HQ"
            && $0.keyEquivalentModifierMask.contains(.option) } == true)
        let lookup = model.projectLookup
        // The project of the first card, and its name in the menu.
        let registry = model.gridRoots.first.map { lookup.session($0) } ?? ProjectFilter.defaultKey
        let name = model.projectName(ofKey: registry)
        let hidden = model.gridRoots.filter { lookup.session($0) == registry }
        let kept = model.gridRoots.filter { lookup.session($0) != registry }
        if let menu = require("the Projects menu", menu()), let index = require("the project's item", menu.items.firstIndex(where: { $0.title == name && !$0.isAlternate })) {
            menu.performActionForItem(at: index)
        }
        await check("a project's item hides its cards; the others stay", model.settings.projectFilter == .hiding([registry])
                    && hidden.allSatisfy { ui.anchor("card-face:\($0.id)") == nil } && kept.allSatisfy { ui.anchor("card-face:\($0.id)") != nil },
                    "\(name): \(model.settings.projectFilter), \(hidden.count) hidden, \(kept.count) kept")
        await check("the menu unchecks it", menu()?.items.first { $0.title == name && !$0.isAlternate }?.state == .off)
        if let menu = require("the Projects menu", menu()), let index = require("its Show All item", menu.items.firstIndex(where: { $0.title == "Show All" })) { menu.performActionForItem(at: index) }
        await check("Show All brings them back", model.settings.projectFilter == .all && hidden.allSatisfy { ui.anchor("card-face:\($0.id)") != nil })
        await projectsPopover(model, ui)
        await projectsGlass(model, ui)
        await newTaskInShownProject(model, ui)
    }

    /// New Task… while HQ shows alone starts in HQ: the task stays on the page (T-916).
    private static func newTaskInShownProject(_ model: AppModel, _ ui: Driver) async {
        model.settings.projectFilter = .only([AppModel.projectKey("HQ")])
        model.open(.newTask(.todo))
        await ui.until(2) { ui.anchor("new-task-title") != nil }
        require("the keyboard in New Task…'s title", await ui.keyboardText { ui.window.attachedSheet })?.insertText("In the shown project", replacementRange: NSRange(location: NSNotFound, length: 0))
        await ui.settle(0.3)
        await ui.click(ui.anchor("new-task-add"), inSheet: true)
        await ui.until(2) { model.modal == nil }
        let task = model.tasks.last { $0.title == "In the shown project" }
        await check("New Task… while HQ shows alone adds it in HQ", task?.project == "HQ", task?.project ?? "no task or project")
        if let task { model.deleteTasks([task.id]) }
        model.settings.projectFilter = .all
        await ui.settle(0.3)
    }

    /// The button's popover stays open while projects are picked (T-910): a click or Space on a line toggles it, Only shows one
    /// alone, Escape, Return or the button again closes it.
    private static func projectsPopover(_ model: AppModel, _ ui: Driver) async {
        let links = model.settings.projectLinks
        for name in ["Alpha", "Beta", "Gamma"] { model.settings.projectLinks[AppModel.projectKey(name)] = StoredProject(name: name, links: ProjectLinks()) }
        defer { model.settings.projectLinks = links }
        await ui.settle(0.2)
        let rows = model.projectRows.filter { !$0.isDefault }
        guard rows.count >= 3 else { return fail("the seed has three projects for the popover", "\(rows.map(\.name))") }
        func open() -> Bool { model.projectsOpen && ui.popoverWindow("projects-picker")?.isVisible == true }
        await ui.click(ui.anchor("projects"))
        await check("a click on Projects opens its popover", open(), "open \(model.projectsOpen)")
        await check("no line is highlighted as it opens, so no Only shows", rows.allSatisfy { ui.popoverWindow("project-only:\($0.name)") == nil })
        // ↓ past Show All to the first project, Space; then a click on the next two lines.
        await ui.key(.down, inPopover: "projects-picker")
        await ui.key(.down, inPopover: "projects-picker")
        // Under load a background copy's toolbar popover can take no keys or clicks: its checks then skip, saying why.
        let highlighted = await Driver.poll(within: 1) { ui.popoverWindow("project-only:\(rows[0].name)") != nil ? true : nil } != nil
        let heard = highlighted || !Store.background
        func judge(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") async {
            if heard { await check(name, ok(), detail()) } else { skip(name, because: "its popover took no keys: ↓ highlighted no line, as under load in the background") }
        }
        await ui.key(.space, inPopover: "projects-picker")
        await judge("↓ then Space hides the first project, the popover stays", model.settings.projectFilter == .hiding([rows[0].key]) && open(),
                    "\(model.settings.projectFilter)")
        _ = await ui.clickInPopover("project-line:\(rows[1].name)")
        _ = await ui.clickInPopover("project-line:\(rows[2].name)")
        let shown = model.projectRows.filter(\.shown).count
        await judge("two more clicks hide two more projects, the popover still open", model.settings.projectFilter == .hiding(Set(rows.prefix(3).map(\.key))) && open(),
                    "\(model.settings.projectFilter)")
        await judge("the button's label follows", model.projectFilterLabel == .count(shown), String(describing: model.projectFilterLabel))
        await judge("a hidden project's line has its check off", model.projectRows.first { $0.key == rows[1].key }?.shown == false)
        // Only sits on the highlighted line: the first project, where the keys left it.
        await judge("Only shows on the line under the pointer or the keys, only there", ui.popoverWindow("project-only:\(rows[0].name)") != nil
                    && ui.popoverWindow("project-only:\(rows[1].name)") == nil)
        _ = await ui.clickInPopover("project-only:\(rows[0].name)")
        await judge("Only shows that project alone, the popover stays", model.settings.projectFilter == .only([rows[0].key]) && open()
                    && model.projectFilterLabel == .one(rows[0].name), "\(model.settings.projectFilter)")
        _ = await ui.clickInPopover("projects-show-all")
        await judge("Show All in the popover shows every project", model.settings.projectFilter == .all && open(), "\(model.settings.projectFilter)")
        await ui.key(.escape, inPopover: "projects-picker")
        await judge("Escape closes it", !open() && !model.projectsOpen)
        await ui.click(ui.anchor("projects"))
        await ui.until(2) { open() }
        await ui.key(.return, inPopover: "projects-picker")
        await judge("Return closes it", !open() && !model.projectsOpen)
        await ui.click(ui.anchor("projects"))
        await ui.until(2) { open() }
        await ui.click(ui.anchor("projects"))
        await judge("a click on the button again closes it", !open() && !model.projectsOpen, "open \(model.projectsOpen)")
        model.projectsOpen = false
        model.settings.projectFilter = .all
        await ui.settle(0.3)
    }

    /// New, Projects and Reminders each on a glass of their own, at both widths and in every state; the Projects glyph keeps
    /// its size and place, the gaps between the three stay; a long project name is cut (T-927).
    private static func projectsGlass(_ model: AppModel, _ ui: Driver) async {
        let long = "A project with a name long enough to crowd the toolbar"
        let links = model.settings.projectLinks
        model.settings.projectLinks[AppModel.projectKey(long)] = StoredProject(name: long, links: ProjectLinks())
        defer { model.settings.projectLinks = links }
        // The system's glass an anchored item sits in (AppKit's platter view), in window points.
        func platter(_ name: String) -> NSView? {
            var view = ui.anchorView(name)
            while let current = view, !String(describing: type(of: current)).contains("ToolbarPlatter") { view = current.superview }
            return view
        }
        func frame(_ view: NSView?) -> NSRect { view.map { $0.convert($0.bounds, to: nil) } ?? .zero }
        let hiding = model.projectFilterKeys.first ?? ProjectFilter.defaultKey
        let states: [(String, ProjectFilter)] = [("at rest", .all), ("one hidden", .hiding([hiding])), ("one shown", .only([AppModel.projectKey("HQ")])),
                                                 ("a long name shown", .only([AppModel.projectKey(long)]))]
        // Uncut, the long name alone would be this wide.
        let uncut = (long as NSString).size(withAttributes: [.font: KitType.titleStrong.nsFont]).width
        let original = ui.window.frame
        for width in [1504, 756] as [CGFloat] {
            // Past a narrower screen's left edge if it must, as the snapshots: the toolbar lays out the same.
            let screen = ui.window.screen?.visibleFrame ?? original
            let x = screen.width >= width ? max(screen.minX, min(original.minX, screen.maxX - width)) : screen.maxX - width
            ui.window.setFrame(NSRect(x: x, y: original.minY, width: width, height: original.height), display: true)
            await ui.until(2) { abs(model.windowSize.width - width) < 1 }
            var rest: (glyph: NSRect, gap: CGFloat)?
            for (name, filter) in states {
                model.settings.projectFilter = filter
                await ui.settle(0.6)
                // Read again by each check as it waits: under load the toolbar may still be laying out.
                func new() -> NSRect { frame(platter("new")) }
                func reminders() -> NSRect { frame(platter("reminders")) }
                func button() -> NSRect { ui.anchorFrame("projects") ?? .zero }
                func glyph() -> NSRect { ui.anchorFrame("projects-glyph") ?? .zero }
                func gaps() -> (CGFloat, CGFloat) { (button().minX - new().maxX, reminders().minX - button().maxX) }
                func detail() -> String { "\(String(describing: model.projectFilterLabel)): new \(new()), button \(button()), glyph \(glyph()), reminders \(reminders())" }
                await check("at \(Int(width)) pt, \(name), New and Reminders each have their glass, Projects its own between them",
                            platter("new") != nil && platter("reminders") != nil && platter("new") !== platter("reminders") && platter("projects") == nil
                            && abs(button().height - Metric.toolbarGlass) < 0.5 && abs(button().midY - new().midY) < 0.5 && abs(new().height - Metric.toolbarGlass) < 0.5, detail())
                // The first filter's places, once its glass is laid out, are what the others keep.
                if rest == nil { rest = (glyph(), gaps().0) }
                await check("at \(Int(width)) pt, \(name), the Projects glyph keeps its size and place",
                            glyph().width > 0 && rest.map { abs(glyph().minX - $0.glyph.minX) < 0.5 && abs(glyph().width - $0.glyph.width) < 0.5 && abs(glyph().midY - $0.glyph.midY) < 0.5 } == true,
                            "\(glyph()) at rest \(String(describing: rest?.glyph))")
                await check("at \(Int(width)) pt, \(name), the gaps beside the Projects glass are the same, filtering or not",
                            rest.map { abs(gaps().0 - $0.gap) < 0.5 && abs(gaps().1 - $0.gap) < 0.5 } == true && gaps().0 >= 0, "gaps \(gaps()), \(detail())")
                if ui.anchorFrame("waiting") != nil {
                    func waiting() -> NSRect { ui.anchorFrame("waiting") ?? .zero }
                    func faces() -> [NSRect] { model.counts.waiting.prefix(Metric.waitingShown).compactMap { ui.anchorFrame("waiting:\($0.id)") } }
                    await check("at \(Int(width)) pt, \(name), who waits' glass is as tall as New's, its faces centered in it",
                                abs(waiting().height - new().height) < 0.5 && abs(waiting().midY - new().midY) < 0.5 && !faces().isEmpty
                                && faces().allSatisfy { abs($0.midY - waiting().midY) < 0.5 }, "who waits \(waiting()), new \(new()), faces \(faces())")
                }
                await check("at \(Int(width)) pt, \(name), a long name is cut",
                            button().width <= Metric.toolbarGlass + Space.sm + Metric.projectsLabel + Space.md + 1 && button().width < uncut, detail())
            }
        }
        model.settings.projectFilter = .all
        ui.window.setFrame(original, display: true)
        await ui.settle(0.5)
    }
}
