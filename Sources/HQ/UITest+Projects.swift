import AppKit
import HQKit

extension UITest {
    /// The Projects filter (T-863): the toolbar's button between New and Reminders; View › Projects ▸ with the same items,
    /// Default last, each with its ⌥ Show Only; a project's item hides its cards, Show All brings them back.
    static func projectsButton(_ model: AppModel, _ ui: Driver) async {
        model.closeModal()
        model.projectFilter = .all
        await ui.settle(0.5)
        let xs = ["new", "projects", "reminders"].map { ui.anchor($0)?.x ?? -1 } + [ui.anchor("waiting")?.x ?? .infinity]
        await check("the toolbar reads New, Projects, Reminders, then who waits (T-920)",
                    !xs.contains(-1) && xs == xs.sorted() && Set(xs).count == 4, "\(xs)")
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
        for _ in 0..<40 where !(menu()?.items.contains { $0.title == "HQ" } ?? false) { try? await Task.sleep(for: .milliseconds(50)) }
        let titles = menu()?.items.filter { !$0.isSeparatorItem && !$0.isAlternate }.map(\.title) ?? []
        await check("View › Projects lists Show All, every project, then Default", titles.first == "Show All" && titles.last == model.defaultProjectName
                    && model.projectRows.allSatisfy { titles.contains($0.name) }, "\(titles) mirror \(MenuState.shared.projectRows.map(\.name)) all \(menu()?.items.map(\.title) ?? [])")
        await check("each project has its ⌥ Show Only", menu()?.items.contains { $0.isAlternate && $0.title == "Show Only HQ"
            && $0.keyEquivalentModifierMask.contains(.option) } == true)
        let lookup = model.projectLookup
        // The project of the first card, and its name in the menu.
        let registry = model.gridRoots.first.map { lookup.session($0) } ?? ProjectFilter.defaultKey
        let name = model.projectName(ofKey: registry)
        let hidden = model.gridRoots.filter { lookup.session($0) == registry }
        let kept = model.gridRoots.filter { lookup.session($0) != registry }
        if let menu = menu(), let index = menu.items.firstIndex(where: { $0.title == name && !$0.isAlternate }) {
            menu.performActionForItem(at: index)
        }
        await ui.until(2) { model.projectFilter.isFiltering && hidden.allSatisfy { ui.anchor("card-face:\($0.id)") == nil } }
        await check("a project's item hides its cards; the others stay", model.projectFilter == .hiding([registry])
                    && hidden.allSatisfy { ui.anchor("card-face:\($0.id)") == nil } && kept.allSatisfy { ui.anchor("card-face:\($0.id)") != nil },
                    "\(name): \(model.projectFilter), \(hidden.count) hidden, \(kept.count) kept")
        await check("the menu unchecks it", menu()?.items.first { $0.title == name && !$0.isAlternate }?.state == .off)
        if let menu = menu(), let index = menu.items.firstIndex(where: { $0.title == "Show All" }) { menu.performActionForItem(at: index) }
        await ui.until(2) { hidden.allSatisfy { ui.anchor("card-face:\($0.id)") != nil } }
        await check("Show All brings them back", model.projectFilter == .all && hidden.allSatisfy { ui.anchor("card-face:\($0.id)") != nil })
        await projectsPopover(model, ui)
        await projectsGlass(model, ui)
        await newTaskInShownProject(model, ui)
    }

    /// New Task… while HQ shows alone starts in HQ: the task stays on the page (T-916).
    private static func newTaskInShownProject(_ model: AppModel, _ ui: Driver) async {
        model.projectFilter = .only([AppModel.projectKey("HQ")])
        model.open(.newTask(.todo))
        await ui.until(2) { ui.anchor("new-task-title") != nil }
        (ui.window.attachedSheet?.firstResponder as? NSTextView)?.insertText("In the shown project", replacementRange: NSRange(location: NSNotFound, length: 0))
        await ui.settle(0.3)
        await ui.click(await ui.steadyAnchor("new-task-add"), inSheet: true)
        await ui.until(2) { model.modal == nil }
        let task = model.tasks.last { $0.title == "In the shown project" }
        await check("New Task… while HQ shows alone adds it in HQ", task?.project == "HQ", task?.project ?? "no task or project")
        if let task { model.deleteTasks([task.id]) }
        model.projectFilter = .all
        await ui.settle(0.3)
    }

    /// The button's popover stays open while projects are picked (T-910): a click or Space on a line toggles it, Only shows one
    /// alone, Escape, Return or the button again closes it.
    private static func projectsPopover(_ model: AppModel, _ ui: Driver) async {
        let links = model.projectLinks
        for name in ["Alpha", "Beta", "Gamma"] { model.projectLinks[AppModel.projectKey(name)] = StoredProject(name: name, links: ProjectLinks()) }
        defer { model.projectLinks = links }
        await ui.settle(0.2)
        let rows = model.projectRows.filter { !$0.isDefault }
        guard rows.count >= 3 else { return await check("the seed has three projects for the popover", false, "\(rows.map(\.name))") }
        func open() -> Bool { model.projectsOpen && ui.popoverWindow("projects-picker")?.isVisible == true }
        await ui.click(ui.anchor("projects"))
        await ui.until(2) { open() }
        await check("a click on Projects opens its popover", open(), "open \(model.projectsOpen)")
        await check("no line is highlighted as it opens, so no Only shows", rows.allSatisfy { ui.popoverWindow("project-only:\($0.name)") == nil })
        // ↓ past Show All to the first project, Space; then a click on the next two lines.
        await ui.key(.down, inPopover: "projects-picker")
        await ui.key(.down, inPopover: "projects-picker")
        await ui.key(.space, inPopover: "projects-picker")
        await check("↓ then Space hides the first project, the popover stays", model.projectFilter == .hiding([rows[0].key]) && open(),
                    "\(model.projectFilter)")
        _ = await ui.clickInPopover("project-line:\(rows[1].name)")
        _ = await ui.clickInPopover("project-line:\(rows[2].name)")
        let shown = model.projectRows.filter(\.shown).count
        await check("two more clicks hide two more projects, the popover still open", model.projectFilter == .hiding(Set(rows.prefix(3).map(\.key))) && open(),
                    "\(model.projectFilter)")
        await check("the button's label follows", model.projectFilterLabel == "\(shown) of \(model.projectRows.count)", model.projectFilterLabel ?? "no label")
        await check("a hidden project's line has its check off", model.projectRows.first { $0.key == rows[1].key }?.shown == false)
        // Only sits on the highlighted line: the first project, where the keys left it.
        await check("Only shows on the line under the pointer or the keys, only there", ui.popoverWindow("project-only:\(rows[0].name)") != nil
                    && ui.popoverWindow("project-only:\(rows[1].name)") == nil)
        _ = await ui.clickInPopover("project-only:\(rows[0].name)")
        await check("Only shows that project alone, the popover stays", model.projectFilter == .only([rows[0].key]) && open()
                    && model.projectFilterLabel == rows[0].name, "\(model.projectFilter)")
        _ = await ui.clickInPopover("projects-show-all")
        await check("Show All in the popover shows every project", model.projectFilter == .all && open(), "\(model.projectFilter)")
        await ui.key(.escape, inPopover: "projects-picker")
        await ui.until(2) { !open() }
        await check("Escape closes it", !open() && !model.projectsOpen)
        await ui.click(ui.anchor("projects"))
        await ui.until(2) { open() }
        await ui.key(.return, inPopover: "projects-picker")
        await ui.until(2) { !open() }
        await check("Return closes it", !open() && !model.projectsOpen)
        await ui.click(ui.anchor("projects"))
        await ui.until(2) { open() }
        await ui.click(ui.anchor("projects"))
        await ui.settle(0.5)
        await check("a click on the button again closes it", !open() && !model.projectsOpen, "open \(model.projectsOpen)")
        model.projectsOpen = false
        model.projectFilter = .all
        await ui.settle(0.3)
    }

    /// The button stays in New and Reminders' glass in every state, at both widths; a long project name is cut (T-899).
    private static func projectsGlass(_ model: AppModel, _ ui: Driver) async {
        let long = "A project with a name long enough to crowd the toolbar"
        let links = model.projectLinks
        model.projectLinks[AppModel.projectKey(long)] = StoredProject(name: long, links: ProjectLinks())
        defer { model.projectLinks = links }
        // The toolbar's glass group an anchored item sits in (AppKit's platter view).
        func platter(_ name: String) -> NSView? {
            var view = UITest.anchors[name]?.compactMap(\.view).last { $0.window === ui.window }
            while let current = view, !String(describing: type(of: current)).contains("ToolbarPlatter") { view = current.superview }
            return view
        }
        let hiding = model.projectFilterKeys.first ?? ProjectFilter.defaultKey
        let states: [(String, ProjectFilter)] = [("at rest", .all), ("one hidden", .hiding([hiding])), ("one shown", .only([AppModel.projectKey("HQ")])),
                                                 ("a long name shown", .only([AppModel.projectKey(long)]))]
        // Uncut, the long name alone would be this wide.
        let uncut = (long as NSString).size(withAttributes: [.font: KitType.titleStrong.nsFont]).width
        let original = ui.window.frame
        for width in [1504, 756] as [CGFloat] {
            guard let screen = ui.window.screen?.visibleFrame, screen.width >= width else {
                skip("the Projects button stays in the toolbar's glass at \(Int(width)) pt", because: "the screen is narrower")
                continue
            }
            ui.window.setFrame(NSRect(x: max(screen.minX, min(original.minX, screen.maxX - width)), y: original.minY, width: width, height: original.height), display: true)
            await ui.until(2) { abs(model.windowSize.width - width) < 1 }
            for (name, filter) in states {
                model.projectFilter = filter
                await ui.settle(0.6)
                let frame = UITest.anchors["projects"]?.compactMap(\.view).last { $0.window === ui.window }?.frame ?? .zero
                // The button: its words, their padding and the menu's own inset, a toolbar item's height.
                await check("at \(Int(width)) pt, \(name), the Projects button sits in New and Reminders' glass, a long name cut",
                            platter("projects") != nil && platter("projects") === platter("reminders") && platter("reminders") === platter("new")
                            && frame.width <= Metric.projectsLabel + 2 * Space.sm + Metric.sectionBarItem && frame.width < uncut,
                            "\(model.projectFilterLabel ?? "no label"), \(Int(frame.width)) pt wide, platters \(String(describing: platter("reminders")?.frame)) \(String(describing: platter("projects")?.frame))")
            }
        }
        model.projectFilter = .all
        ui.window.setFrame(original, display: true)
        await ui.settle(0.5)
    }
}
