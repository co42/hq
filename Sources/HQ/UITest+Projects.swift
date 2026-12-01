import AppKit
import HQKit

extension UITest {
    /// The Projects filter (T-863): the toolbar's button after New; View › Projects ▸ with the same items, Default last, each
    /// with its ⌥ Show Only; a project's item hides its cards, Show All brings them back.
    static func projectsButton(_ model: AppModel, _ ui: Driver) async {
        model.closeModal()
        model.projectFilter = .all
        await ui.settle(0.5)
        let projects = ui.anchor("projects")?.x ?? 0
        await check("the Projects button sits after New, before who waits", projects > (ui.anchor("new")?.x ?? .infinity)
                    && projects < (ui.anchor("waiting")?.x ?? .infinity))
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
        await projectsGlass(model, ui)
    }

    /// The button stays in the bell and New's glass in every state, at both widths; a long project name is cut (T-899).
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
                await check("at \(Int(width)) pt, \(name), the Projects button sits in the bell and New's glass, a long name cut",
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
