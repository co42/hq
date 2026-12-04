import AppKit
import HQKit
import SwiftUI

/// A menu item that runs a closure.
final class MenuAction: NSObject {
    let run: () -> Void

    init(_ run: @escaping () -> Void) {
        self.run = run
    }

    @objc func fire(_ sender: Any?) { run() }

    static func item(_ title: String, enabled: Bool = true, _ run: @escaping () -> Void) -> NSMenuItem {
        attach(run, to: NSMenuItem(title: title, action: nil, keyEquivalent: ""), enabled: enabled)
    }

    /// An item named by a link's or a task's title, cut to one line (`NSMenuItem(cutting:)`).
    static func item(cutting title: String, middle: Bool = false, _ run: @escaping () -> Void) -> NSMenuItem {
        attach(run, to: NSMenuItem(cutting: title, middle: middle, action: nil), enabled: true)
    }

    private static func attach(_ run: @escaping () -> Void, to item: NSMenuItem, enabled: Bool) -> NSMenuItem {
        let action = MenuAction(run)
        item.action = #selector(MenuAction.fire(_:))
        item.target = action
        // The item keeps its action alive: a target is weak.
        item.representedObject = action
        item.isEnabled = enabled
        return item
    }

    /// A session's name in a menu, cut at 30 characters so the menu stays narrow.
    static func short(_ name: String) -> String {
        name.count > MenuBarMenu.nameLimit ? name.prefix(MenuBarMenu.nameLimit - 1).trimmingCharacters(in: .whitespaces) + "…" : name
    }
}
