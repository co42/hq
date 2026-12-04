import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension UITest {
    /// A key pressed in the sheet, as AppKit gives it to the key window: its key equivalents first (a button's shortcut),
    /// then its first responder. A background run's sheet is never key, so the window gets it directly.
    private static func sheetKey(_ ui: Driver, _ characters: String, _ flags: NSEvent.ModifierFlags = [], code: UInt16) async {
        guard let sheet = ui.window.attachedSheet,
              let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: sheet.windowNumber, context: nil, characters: characters,
                                           charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { return }
        if !sheet.performKeyEquivalent(with: event) { sheet.sendEvent(event) }
        await ui.settle(0.4)
    }

    /// Text typed into the field that has the sheet's keyboard, as its editor takes it.
    private static func typeInSheet(_ ui: Driver, _ text: String) async {
        (ui.window.attachedSheet?.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        await ui.settle(0.2)
    }

    /// PR, file and artifact rows show their date in one column (T-939): the same distance from their card's right edge.

    /// A row clicked in the modal selects there: the page's selection is still the one thing selected once it closes.
    static func modalSelection(_ model: AppModel, _ ui: Driver) async {
        guard let pr = model.reviewRequests.first ?? model.ownPullRequests.first, let file = model.addFile(title: "Linked note"),
              let task = model.addTask(status: .todo, title: "Has a note") else { return fail("a PR, a file and a task") }
        model.link(.file(file.id), to: task.id)
        await endUndoGroup(model)
        await ui.settle(0.4)
        let prKey = ModalRoute.github(pr.url).selectionKey
        let fileKey = ModalRoute.file(file.id).selectionKey
        await ui.click(ui.anchor("pr:\(pr.number)"))
        await check("a click selects the PR", model.selectedItem == prKey, model.selectedItem ?? "none")
        model.open(.task(task.id))
        await ui.until(2) { ui.window.attachedSheet != nil }
        await ui.settle(0.6)
        // A background run's sheet takes no click on a row: the click's own path stands in.
        if ui.canClickTables {
            await ui.click(await ui.steadyAnchor("row:\(fileKey)"), inSheet: true)
        } else {
            model.select(fileKey, in: nil, inModal: true)
        }
        await check("a click on a link's row in the modal selects it there", model.modalSelection == fileKey, model.modalSelection ?? "none")
        await check("and leaves the page's selection as it was", model.selectedItem == prKey, model.selectedItem ?? "none")
        await ui.click(ui.anchor("modal-close"), inSheet: true)
        await ui.until(2) { ui.window.attachedSheet == nil }
        await check("closed, one thing is selected on the page, and the menus act on it: the PR",
              model.selectedItem == prKey && model.modalSelection == nil && model.menuRoute == .github(pr.url),
              "\(model.selectedItem ?? "none"), modal's \(model.modalSelection ?? "none")")
    }

    /// New File… and Import Artifact… are sheets: they work with Files folded, and over a task go back to it.
    static func fileSheets(_ model: AppModel, _ ui: Driver) async {
        model.folded.insert(.files)
        await ui.settle(0.4)
        // File › New File… (⌃⌘N): the menu's action.
        model.beginNewFile()
        await ui.until(2) { ui.sheetIsTyping }
        await check("New File… with Files folded opens its sheet, the keyboard in its title", model.modal == .newFile && ui.sheetIsTyping,
              ui.sheetResponder)
        await typeInSheet(ui, "Sheet note")
        await ui.click(await ui.steadyAnchor("new-file-create"), inSheet: true)
        // Looked up again at each try: under load the note comes after the click.
        func note() -> FileItem? { model.files.first { $0.title == "Sheet note" } }
        await check("Create writes the note and opens it in its editor; Files unfolds with its row selected",
              note() != nil && model.modal == note().map { .file($0.id) } && model.editingFile == note()?.id && !model.folded.contains(.files)
              && model.selectedItem == note().map { ModalRoute.file($0.id).selectionKey }, "\(String(describing: model.modal)) \(model.selectedItem ?? "none")")
        model.editingFile = nil
        model.closeModal()
        await ui.until(2) { ui.window.attachedSheet == nil }

        // Import Artifact… with Files folded: a sheet; the artifact imported is selected on the page.
        model.folded.insert(.files)
        await ui.settle(0.4)
        model.beginImport()
        await ui.until(2) { ui.sheetIsTyping }
        await check("Import Artifact… with Files folded opens its sheet with the keyboard", model.modal == .importArtifact && ui.sheetIsTyping,
              ui.sheetResponder)
        let link = "https://claude.ai/artifact/0f0f0f0f-aaaa-4bbb-8ccc-0123456789ab"
        let fields = textFields(ui.window.attachedSheet?.contentView)
        let titleField = fields.first { ($0.placeholderString ?? $0.placeholderAttributedString?.string) == "HQ Notification Center" } ?? fields.last
        for (field, text) in [(fields.first { $0 !== titleField }, link), (titleField, "Imported page")] {
            guard let field else { continue }
            ui.window.attachedSheet?.makeFirstResponder(field)
            (ui.window.attachedSheet?.firstResponder as? NSTextView)?.selectAll(nil)
            await typeInSheet(ui, text)
        }
        await ui.click(await ui.steadyAnchor("import-add"), inSheet: true)
        await ui.until(2) { model.modal == nil }
        let key = URL(string: link).map { ModalRoute.artifact($0).selectionKey }
        await check("Import adds it, the sheet goes and its row is selected in Files and Artifacts",
              model.artifacts.contains { $0.title == "Imported page" } && model.modal == nil && model.selectedItem == key
              && model.selectedSection == .files && !model.folded.contains(.files),
              "\(model.selectedItem ?? "none"), modal \(String(describing: model.modal)), fields \(fields.map { "\($0.placeholderString ?? "-")=\($0.stringValue)" })")

        // Over a task's window: Cancel (Escape) goes back to it.
        guard let task = require("a task under the sheet", model.addTask(status: .todo, title: "Under the sheet")) else { return }
        await endUndoGroup(model)
        model.open(.task(task.id))
        await ui.until(2) { ui.window.attachedSheet != nil }
        await ui.settle(0.5)
        model.beginNewFile()
        await ui.until(2) { model.modal == .newFile && ui.sheetIsTyping }
        await sheetKey(ui, "\u{1b}", code: 53)
        await check("Escape in New File… over a task goes back to the task", model.modal == .task(task.id), "\(String(describing: model.modal))")
        // New Task…'s title is an AppKit field (T-772): Escape in it goes back too.
        model.beginTask(.todo)
        await ui.until(2) { model.modal == .newTask(.todo) && ui.sheetIsTyping }
        await sheetKey(ui, "\u{1b}", code: 53)
        await check("Escape in New Task… over a task goes back to the task", model.modal == .task(task.id), "\(String(describing: model.modal))")
        // Its title takes the keyboard as the sheet shows, unless a click put it in another field first (T-772).
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let other = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 40))
        window.contentView?.addSubview(other)
        window.makeFirstResponder(other)
        window.contentView?.addSubview(FirstField(frame: NSRect(x: 0, y: 60, width: 300, height: 24)))
        await ui.settle(0.2)
        let late = FirstField(frame: NSRect(x: 0, y: 90, width: 300, height: 24))
        let empty = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
        empty.isReleasedWhenClosed = false
        empty.contentView?.addSubview(late)
        await ui.settle(0.2)
        await check("New Task…'s title takes the keyboard as it shows, never from a field typed in first", window.firstResponder === other
                    && (empty.firstResponder as? NSText)?.delegate as? FirstField === late,
                    "\(String(describing: window.firstResponder)) \(String(describing: empty.firstResponder))")
    }

    private static func textFields(_ view: NSView?) -> [NSTextField] {
        guard let view else { return [] }
        return ((view as? NSTextField).map { [$0] } ?? []) + view.subviews.flatMap(textFields)
    }

    /// Escape in a form over a modal goes back to what's under it; in the center's reminder editor it ends the edit.
    static func escapeInForms(_ model: AppModel, _ ui: Driver) async {
        guard let task = require("a task to remind", model.addTask(status: .todo, title: "Remind me of this")) else { return }
        await endUndoGroup(model)
        model.open(.task(task.id))
        await ui.until(2) { ui.window.attachedSheet != nil }
        await ui.settle(0.5)
        model.beginReminder(about: .task(task.id))
        await ui.until(2) { model.modal == .newReminder && ui.sheetIsTyping }
        await sheetKey(ui, "\u{1b}", code: 53)
        await check("Escape in Remind Me… over a task goes back to the task", model.modal == .task(task.id), "\(String(describing: model.modal))")
    }
}
