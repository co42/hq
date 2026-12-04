import AppKit
import SwiftUI
@testable import HQCore

/// The page's section order, set in Settings › Appearance (T-924): the page, the section bar and View's Show and Hide follow
/// it; Settings' list takes a drag.
extension UITest {
    static func sectionOrder(_ model: AppModel, _ ui: Driver) async {
        let order: [PageSection] = [.files, .tasks, .sessions, .pullRequests]
        model.sectionOrder = order
        await ui.settle(0.3)
        /// The sections top to bottom as the page lays them out, and left to right in the section bar.
        func page() -> [PageSection] {
            PageSection.allCases.compactMap { section in ui.anchorFrame("page-section:\(section.rawValue)").map { (section, $0.maxY) } }
                .sorted { $0.1 > $1.1 }.map(\.0)
        }
        func bar() -> [PageSection] {
            PageSection.allCases.compactMap { section in ui.anchorFrame("bar:\(section.rawValue)").map { (section, $0.minX) } }
                .sorted { $0.1 < $1.1 }.map(\.0)
        }
        await ui.until(2) { page() == order }
        await check("the page lays its sections out in the order set", page() == order, "\(page())")
        await check("the section bar follows it", !model.wideWindow || bar() == order, "\(bar())")
        let toggles = Set(PageSection.allCases.flatMap { ["Hide \($0.title)", "Show \($0.title)"] })
        for menu in (NSApp.mainMenu?.items ?? []).compactMap(\.submenu) { menu.delegate?.menuNeedsUpdate?(menu); menu.update() }
        let items: [NSMenuItem] = (NSApp.mainMenu?.items ?? []).flatMap { $0.submenu?.items ?? [] }
        let menu = items.map(\.title).filter(toggles.contains)
        await check("View's Show and Hide follow it", menu == order.map { "Hide \($0.title)" }, "\(menu)")

        // Settings › Appearance's list, hosted as Settings hosts it: in the order set, a dragged section dropped on its rows.
        let host = NSHostingView(rootView: Form { AppearanceSettings() }.formStyle(.grouped).environment(model).frame(width: Metric.settingsWidth, height: 900))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Metric.settingsWidth, height: 900), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        await ui.settle(0.3)
        let listed = order.compactMap { section in UITest.anchors["order-\(section.rawValue)", default: []].compactMap(\.view).last { $0.window === window }.map { (section, $0.convert($0.bounds, to: nil).maxY) } }
            .sorted { $0.1 > $1.1 }.map(\.0)
        await check("Settings lists the sections in the order set", listed == order, "\(listed)")
        func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
        let drops = (window.contentView.map(views) ?? []).filter { !$0.registeredDraggedTypes.isEmpty }.map { $0.convert($0.bounds, to: nil) }
        let rows = order.compactMap { section in UITest.anchors["order-\(section.rawValue)", default: []].compactMap(\.view).last { $0.window === window } }
        let takers = rows.filter { row in let frame = row.convert(row.bounds, to: nil); return drops.contains { $0.contains(NSPoint(x: frame.midX, y: frame.midY)) } }
        await check("each of its rows takes a dragged section", rows.count == order.count && takers.count == rows.count, "\(takers.count) of \(rows.count) rows, \(drops.count) drop views")
        model.dropSection(.files, onto: .pullRequests)
        await ui.until(2) { page() == [.tasks, .sessions, .pullRequests, .files] }
        await check("a section moved in Settings moves on the page", page() == [.tasks, .sessions, .pullRequests, .files], "\(page())")
    }
}
