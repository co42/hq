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
        let lookup = ProjectLookup(model)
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
        // The button goes back into New's glass with an animation: the checks after the group see the toolbar at rest.
        await ui.settle(0.5)
    }
}
