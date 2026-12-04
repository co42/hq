import AppKit
import HQKit
import SwiftUI

/// A menu item that runs a closure.
final class MenuAction: NSObject {
    let run: () -> Void

    init(_ run: @escaping () -> Void) {
        self.run = run
    }

    @objc func perform(_ sender: Any?) { run() }

    static func item(_ title: String, enabled: Bool = true, _ run: @escaping () -> Void) -> NSMenuItem {
        let action = MenuAction(run)
        let item = NSMenuItem(title: title, action: #selector(perform(_:)), keyEquivalent: "")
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
