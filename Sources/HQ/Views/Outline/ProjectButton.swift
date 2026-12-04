import AppKit
import HQKit
import SwiftUI

/// The task's project as its chip, or a quiet project icon when the task is in none: a click picks the project.
final class ProjectButton: LabelStripView {
    private(set) var project: String?
    var projects: () -> [String] = { [] }
    var onPick: (String?) -> Void = { _ in }
    private var popover: NSPopover?

    /// The project's chip, or the icon alone.
    func show(_ project: String?, color: LabelColor?) {
        self.project = project
        labels = [LabelStripView.Label(text: project ?? "", color: color, icon: Self.projectIcon)]
        toolTip = project.map { "\($0): click to change the project" } ?? "Pick a project"
    }

    override func hitTest(_ point: NSPoint) -> NSView? { !labels.isEmpty && frame.contains(point) ? self : nil }
    override func mouseDown(with event: NSEvent) {
        HoverPlateView.pressing(self) {
            showMenu()
            takeRelease()
        }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// None, the projects, the current one checked, then New Project…, under the chip.
    func showMenu() {
        let menu = NSMenu()
        func add(_ title: String, _ value: String?, action: Selector = #selector(pick(_:))) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = value
            item.state = value != nil && value == project ? .on : .off
            menu.addItem(item)
        }
        add("None", nil)
        menu.items.last?.isEnabled = project != nil
        menu.items.last?.state = project == nil ? .on : .off
        menu.addItem(.separator())
        for name in projects() { add(name, name) }
        menu.addItem(.separator())
        add("New Project…", nil, action: #selector(newProject))
        menu.autoenablesItems = false
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.maxY + Space.xs), in: self)
    }

    @objc private func pick(_ item: NSMenuItem) { onPick(item.representedObject as? String) }

    @objc private func newProject() {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: NewProjectField { [weak self] name in
            self?.popover?.close()
            self?.popover = nil
            if let name { self?.onPick(name) }
        })
        self.popover = popover
        popover.show(relativeTo: bounds, of: self, preferredEdge: .maxY)
    }
}
