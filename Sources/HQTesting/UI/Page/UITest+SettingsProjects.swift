import AppKit
import SwiftUI
@testable import HQCore

/// Settings › Projects, hosted as Settings hosts it: a name typed in the Name field renames once the field is left, no
/// Return needed (T-1067).
extension UITest {
    static func settingsProjects(_ model: AppModel, _ ui: Driver) async {
        let host = NSHostingView(rootView: ProjectsSettings().environment(model))
        let window = TestWindow(NSSize(width: Metric.settingsProjectsWidth, height: Metric.settingsProjectsHeight))
        window.contentView = host
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        await ui.settle(0.3)
        guard let first = require("Settings › Projects' first project", model.projectRows.first) else { return }
        let old = model.projectName(ofKey: first.key)
        func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
        let fields = { (window.contentView.map(views) ?? []).compactMap { $0 as? NSTextField }.filter(\.isEditable) }
        guard let field = require("its Name field, showing \(old)", fields().first { $0.stringValue == old }) else { return }
        window.makeFirstResponder(field)
        await ui.settle()
        let typed = "\(old) renamed"
        guard let editor = require("the Name field's editor", field.currentEditor() as? NSTextView) else { return }
        editor.selectAll(nil)
        editor.insertText(typed, replacementRange: editor.selectedRange())
        await ui.settle()
        window.makeFirstResponder(nil)
        await check("a name typed in Settings › Projects renames once the field is left, without Return", model.allProjects.contains(typed)
                    && !model.allProjects.contains(old), "\(model.allProjects)")
        if model.allProjects.contains(typed) { model.undoManager?.undo() }
        await check("and Undo puts the old name back", model.allProjects.contains(old), "\(model.allProjects)")
    }
}
