import AppKit

/// The menu a drop onto a card asks with: tasks onto a task, a session onto a session. It pops up at the drop, once
/// AppKit's drag is over.
enum DropMenu {
    /// What was dropped, for the UI test's pick.
    enum Dropped { case movedTasks, carriedTasks, session }

    /// The UI test picks from the menu instead of opening it.
    static var pick: ((NSMenu, Dropped) -> NSMenuItem?)?

    static func show(_ menu: NSMenu, _ dropped: Dropped, at point: NSPoint, in view: NSView) {
        if let pick {
            if let item = pick(menu, dropped) { menu.performActionForItem(at: menu.index(of: item)) }
        } else {
            menu.popUp(positioning: nil, at: point, in: view)
        }
    }
}
